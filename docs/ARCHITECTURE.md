# 架构与规格说明

## 产品决策

- **定位**：一个为「目标常变的人」打造的原生本地 OKR 管理工具——改目标留痕不丢上下文，复盘总结一键出稿。
- **开源策略**：MIT License 开源，源码托管于 `https://github.com/woodti/tack`。
- **分发方式**：
  - 安装包（ULMO 格式 DMG，已签名并公证）：`https://dl.woodui.com/tack/Tack-<version>-arm64.dmg`（Cloudflare R2）
  - 自动更新源（Sparkle 2 Appcast）：`https://dl.woodui.com/tack/appcast.xml`
  - Homebrew Cask：`brew install --cask woodti/tap/tack`
  - GitHub Release：`https://github.com/woodti/tack/releases`
- **收费方式**：完全免费。
- **数据合规**：100% 本地 SQLite WAL 存储（`~/Library/Application Support/Tack/tack.sqlite`），无强制云端同步、无遥测上报，导出总结支持敏感词脱敏。

## 目录分层

- `Sources/TackCore`：纯 Swift 6 核心库，零 UI 依赖，包含模型、SQLite 存储、进度计算、变更 Diff 与确定性总结引擎。
- `Sources/Tack`：SwiftUI + AppKit 界面层，遵循 macOS 26 Liquid Glass HIG，集成 Sparkle 2 自动更新。
- `Sources/TackCLI`：复用 `TackCore` 的命令行工具 `tack`。
- `Tests/TackCoreTests`：核心存储、计算、变更留痕、总结生成与导入导出单元测试。

## 数据模型（schemaVersion = 1）

基于系统内置 `libsqlite3`，开启 `PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON; PRAGMA busy_timeout = 5000;`：

- `schema_meta`：记录 `schema_version`（当前为 `1`），支持未来前向迁移。
- `cycles`：周期（季度、双月、月度或自定义日期），含默认评分模式（`percentage` / `googleScale`）与扩展字段 `metadata_json`。
- `objectives`：目标 O，支持权重、状态（`active` / `achieved` / `paused` / `dropped`）与顺延来源 `carried_from_id`。
- `key_results`：关键结果 KR，支持 4 种度量类型（`percentage` / `number` / `boolean` / `milestone`）、递增与递减目标值、信心灯（`onTrack` / `atRisk` / `offTrack`）与顺延来源。
- `initiatives`：与 KR 绑定的关键动作清单，里程碑型 KR 会根据勾选比例自动更新进度。
- `check_ins`：进度打卡记录（旧值、新值、信心灯、备注、时间）。
- `revision_events`：活 OKR 变更台账（动作、原因标签、原因说明、字段前后 Diff 快照）。
- `summaries`：归档的总结文档（`weekly` / `cycleRetro` / `executive`）。

## 自动更新与发布规范

- 使用 Sparkle `2.11.1` + EdDSA 公钥验签。
- 非沙盒应用构建时移除 `Sparkle.framework` 内两处 `XPCServices`，并对 `Sparkle`、`Autoupdate`、`Updater` 执行 `lipo -thin arm64`。
- DMG 使用 `ULMO`（LZFSE）压缩格式，支持 Hardened Runtime 签名与 Apple 公证 staple。
- `scripts/publish-update.sh` 通过 `cf` CLI 上传 DMG 与 `appcast.xml` 到 Cloudflare R2 `woodui-downloads` 存储桶（`https://dl.woodui.com/tack/`），并回拉校验 SHA-256。
