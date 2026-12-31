#!/bin/bash
# 上传已公证的 ULMO DMG 与签名后的 appcast.xml 到 Cloudflare R2 (dl.woodui.com/tack/)
#
#   VERSION=0.1.0 ./scripts/publish-update.sh
#
# 前置条件：
#   1. dist/Tack-<version>-arm64.dmg 已生成并通过公证（stapler validate）
#   2. docs/CHANGELOG.md 中存在 `## <version>` 小节
#   3. 钥匙串中有 com.woodui.tack 的 EdDSA 更新签名私钥（或通过 SIGN_KEY_FILE 指定）
#   4. 已登录 `cf` CLI
set -euo pipefail
cd "$(dirname "$0")/.."

: "${VERSION:?请传入 VERSION，例如 VERSION=0.1.0}"
R2_PREFIX="${R2_PREFIX:-tack}"
R2_BUCKET="${R2_BUCKET:-woodui-downloads}"
FEED_OUT="${FEED_OUT:-dist/appcast.xml}"
DMG="dist/Tack-$VERSION-arm64.dmg"
URL="https://dl.woodui.com/$R2_PREFIX/$(basename "$DMG")"
FEED_URL="https://dl.woodui.com/$R2_PREFIX/appcast.xml"
SIGN_UPDATE="$(find .build/artifacts -path '*/bin/sign_update' | head -1)"

[[ -f "$DMG" ]] || { echo "找不到 $DMG，请先执行 VERSION=$VERSION NOTARIZE=1 ./scripts/build-dmg.sh" >&2; exit 1; }
[[ -x "$SIGN_UPDATE" ]] || { echo "找不到 Sparkle sign_update 工具，请先执行 swift package resolve" >&2; exit 1; }

NOTES="$(awk -v v="$VERSION" '/^## /{on=($2==v);next} on' docs/CHANGELOG.md | sed '/^$/d')"
[[ -n "$NOTES" ]] || { echo "docs/CHANGELOG.md 缺少 ## $VERSION 更新说明" >&2; exit 1; }
xcrun stapler validate -q "$DMG"

if [[ -n "${SIGN_KEY_FILE:-}" ]]; then
    KEY=(--ed-key-file "$SIGN_KEY_FILE")
else
    KEY=(--account com.woodui.tack)
fi
SIGNATURE="$("$SIGN_UPDATE" "${KEY[@]}" -p "$DMG")"

cf r2 objects put "$R2_PREFIX/$(basename "$DMG")" --bucket-name "$R2_BUCKET" \
    --content-type application/x-apple-diskimage --file "$DMG" >/dev/null

# 回拉校验 SHA-256，确认线上文件与本地签过名的完全一致
[[ "$(curl -fsSL "$URL" | shasum -a 256 | cut -d' ' -f1)" == "$(shasum -a 256 "$DMG" | cut -d' ' -f1)" ]] \
    || { echo "线上 R2 文件校验与本地 $DMG 不一致" >&2; exit 1; }

mkdir -p "$(dirname "$FEED_OUT")"
VERSION="$VERSION" URL="$URL" SIGNATURE="$SIGNATURE" NOTES="$NOTES" SIZE="$(stat -f %z "$DMG")" python3 - "$FEED_OUT" <<'PY'
import os, sys
from email.utils import formatdate
from xml.sax.saxutils import escape, quoteattr

e = os.environ
open(sys.argv[1], "w", encoding="utf-8").write(f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>塔克目标</title>
    <link>https://woodui.com/tack/</link>
    <item>
      <title>{e['VERSION']}</title>
      <pubDate>{formatdate()}</pubDate>
      <sparkle:version>{e['VERSION']}</sparkle:version>
      <sparkle:shortVersionString>{e['VERSION']}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown">{escape(e['NOTES'])}</description>
      <enclosure url={quoteattr(e['URL'])} length="{e['SIZE']}" type="application/x-apple-diskimage" sparkle:edSignature={quoteattr(e['SIGNATURE'])}/>
    </item>
  </channel>
</rss>
""")
PY

cf r2 objects put "$R2_PREFIX/appcast.xml" --bucket-name "$R2_BUCKET" \
    --content-type application/xml --file "$FEED_OUT" >/dev/null

echo "已上传 R2 DMG：$URL"
echo "已上传 R2 Appcast：$FEED_URL"
