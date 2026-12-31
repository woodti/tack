# Tack（塔克目标）

一个为「目标常变的人」打造的纯 Swift 原生 macOS 26 本地 OKR 管理工具——改目标留痕不丢上下文，复盘总结一键出稿。

![Tack Screenshot](docs/screenshot.png)

## 为什么做 Tack

- **OKR 经常变，但不丢方向**：修改 O/KR 标题、目标值、权重或放弃某项时，一键打上原因标签（业务转向 / 范围收窄 / 指标校准 / 临时插队 / 前置阻塞），完整保留前后 Diff 时间线与顺延血缘。
- **随时总结，零空白页**：基于本地打卡记录、变更台账与关键动作，随时按任意时间段一键生成「周度快报」「周期复盘」「汇报简报」三种 Markdown 模板，支持敏感词脱敏。
- **原生 macOS 26 Liquid Glass**：采用标准 `NavigationSplitView`、统一工具栏与原生检查器，毛玻璃仅用于导航与控制层，内容层保持高对比度与纯净。
- **100% 本地优先**：数据存于 `~/Library/Application Support/Tack/tack.sqlite`（SQLite WAL，含 `schemaVersion` 与 JSON/CSV 导入导出），无需注册、无遥测。
- **应用内更新**：基于 Sparkle 2（仅 arm64、移除 XPC 服务、EdDSA 验签），菜单栏「检查更新…」与设置页自动检查/自动下载开关。

## 下载与安装

- **直接下载（macOS 26+，Apple Silicon）**：[Tack-0.1.0-arm64.dmg](https://dl.woodui.com/tack/Tack-0.1.0-arm64.dmg)（ULMO 格式，已签名并公证）
- **Homebrew**：
  ```bash
  brew install --cask woodti/tap/tack
  ```
- **官网**：[https://woodui.com/tack/](https://woodui.com/tack/)

## 快捷键

| 快捷键 | 功能 |
| :--- | :--- |
| `⌘N` | 新建目标 (Objective) |
| `⇧⌘N` | 新建关键结果 (Key Result) |
| `⌘U` | 快速打卡浮窗 |
| `⌘K` | 命令面板 |
| `⇧⌘S` | 切换至总结归档 |
| `⌥⌘I` | 显示/隐藏右侧检查器 |

## 命令行工具 `tack`

安装后可直接使用内置 CLI（也可通过 `brew install` 自动链接）：

```bash
tack list                                   # 查看当前周期 OKR（加 --json 输出结构化数据）
tack checkin <kr-id> --value 80 --confidence onTrack --note "完成上线"
tack revise <kr-id> --target 60 --tag scopeNarrowed --reason "聚焦核心功能"
tack summary --kind weekly --days 7         # 生成近 7 天周度快报
tack export --format json --output backup.json
```

## 本地构建

```bash
swift build
swift test
VERSION=0.1.0 ./scripts/build-app.sh release
VERSION=0.1.0 ./scripts/build-dmg.sh
```

## 开源协议

MIT License — © 2026 Chaowu Yang.
