import SwiftUI
import TackCore

struct SettingsView: View {
    @Bindable var store: TackStore
    var updater: AppUpdater

    var body: some View {
        Form {
            Section("应用更新") {
                Toggle("自动检查更新", isOn: updater.binding(\.automaticallyChecksForUpdates))
                    .disabled(!updater.isAvailable)
                Toggle("自动下载更新", isOn: updater.binding(\.automaticallyDownloadsUpdates))
                    .disabled(!updater.isAvailable)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("当前版本：\(updater.currentVersion)")
                            .font(.callout)
                        if !updater.isAvailable {
                            Text("本地开发构建未配置更新源，打包发布版本后自动启用。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("检查更新…") {
                        updater.checkForUpdates()
                    }
                    .disabled(!updater.canCheck)
                }
            }

            Section("默认偏好") {
                Picker("新周期默认分制", selection: $store.defaultScoringMode) {
                    ForEach(ScoringMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }

            Section("本地数据与备份") {
                if let url = store.store.databaseURL {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("数据库位置（SQLite WAL）")
                                .font(.callout)
                            Text(url.path)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("在访达中显示") {
                            store.revealDatabaseInFinder()
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button("导出 JSON 备份") {
                        store.exportJSONWithPanel()
                    }
                    Button("导入 JSON 备份") {
                        store.importJSONWithPanel()
                    }
                    Button("导出 CSV") {
                        store.exportCSVWithPanel()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding(.vertical, 8)
    }
}
