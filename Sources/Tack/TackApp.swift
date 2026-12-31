import SwiftUI

@main
struct TackApp: App {
    @State private var store = TackStore()
    @State private var updater = AppUpdater()

    var body: some Scene {
        WindowGroup("塔克目标") {
            MainView(store: store, updater: updater)
        }
        .defaultSize(width: 1120, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: updater)
            }
            CommandMenu("目标") {
                Button("新建目标…") {
                    store.showNewObjective = true
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("新建关键结果…") {
                    store.openNewKR()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Divider()

                Button("快速打卡…") {
                    store.openQuickCheckIn()
                }
                .keyboardShortcut("u", modifiers: .command)

                Button("生成总结") {
                    store.selection = .summaries
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("命令面板…") {
                    store.showCommandPalette = true
                }
                .keyboardShortcut("k", modifiers: .command)

                Button(store.showInspector ? "隐藏检查器" : "显示检查器") {
                    store.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView(store: store, updater: updater)
        }
    }
}
