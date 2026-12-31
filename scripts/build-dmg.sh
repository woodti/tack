#!/bin/bash
# 打包 dist/Tack-<version>-arm64.dmg（ULMO 格式）
# 可选公证：
#   NOTARIZE=1 NOTARY_PROFILE=notary VERSION=0.1.0 ./scripts/build-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
./scripts/build-app.sh release

notarize_artifact() {
    local target="$1"
    local auth=()
    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        auth=(--keychain-profile "$NOTARY_PROFILE")
    else
        auth=(
            --key "${ASC_KEY_PATH:?Set NOTARY_PROFILE or ASC_KEY_PATH}"
            --key-id "${ASC_KEY_ID:?Set ASC_KEY_ID}"
            --issuer "${ASC_ISSUER_ID:?Set ASC_ISSUER_ID}"
        )
    fi
    echo "提交公证：$target"
    local out
    out="$(xcrun notarytool submit "$target" "${auth[@]}" --wait 2>&1)" || {
        echo "$out" >&2
        exit 1
    }
    echo "$out"
    if ! echo "$out" | grep -q "status: Accepted"; then
        local sub_id
        sub_id="$(echo "$out" | awk '/id:/{print $2; exit}')"
        [[ -n "$sub_id" ]] && xcrun notarytool log "$sub_id" "${auth[@]}" >&2 || true
        exit 1
    fi
}

APP="$PWD/dist/Tack.app"
if [[ "${NOTARIZE:-0}" == "1" ]]; then
    APP_ZIP="$PWD/dist/Tack-$VERSION-notarize.zip"
    rm -f "$APP_ZIP"
    ditto -c -k --keepParent "$APP" "$APP_ZIP"
    notarize_artifact "$APP_ZIP"
    rm -f "$APP_ZIP"
    xcrun stapler staple -q "$APP"
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Tack.app"
ln -s /Applications "$STAGE/Applications"

DMG="$PWD/dist/Tack-$VERSION-arm64.dmg"
rm -f "$DMG"
hdiutil create -quiet -volname "塔克目标 $VERSION" -srcfolder "$STAGE" -format ULMO -ov "$DMG"

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 'Developer ID Application:' | sed -E 's/.*"([^"]+)".*/\1/' || true)"
fi
if [[ -n "$SIGN_IDENTITY" && "$SIGN_IDENTITY" != "-" ]]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi

if [[ "${NOTARIZE:-0}" == "1" ]]; then
    notarize_artifact "$DMG"
    xcrun stapler staple -q "$DMG"
    xcrun stapler validate "$DMG"
fi

SHA="$(shasum -a 256 "$DMG" | awk '{print $1}')"
echo "$SHA  $(basename "$DMG")" > "$DMG.sha256"
echo "已生成：$DMG"
echo "SHA-256: $SHA"
