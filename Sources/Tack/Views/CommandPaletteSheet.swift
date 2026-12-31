import SwiftUI
import TackCore

struct CommandPaletteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: TackStore
    @State private var query: String = ""

    private struct ActionItem: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        let symbol: String
        let action: () -> Void
    }

    var body: some View {
        let items = buildItems()
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("搜索目标、KR 或输入操作…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(14)

            Divider()

            List(items) { item in
                Button {
                    dismiss()
                    item.action()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol)
                            .foregroundStyle(.tint)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.body)
                            Text(item.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 3)
            }
            .frame(height: 300)
        }
        .frame(width: 520)
    }

    private func buildItems() -> [ActionItem] {
        var all: [ActionItem] = [
            ActionItem(title: "快速打卡", subtitle: "⌘U · 更新 KR 进度与信心灯", symbol: "checkmark.circle") {
                store.openQuickCheckIn()
            },
            ActionItem(title: "新建目标 (Objective)", subtitle: "⌘N · 添加到当前周期", symbol: "plus.circle") {
                store.showNewObjective = true
            },
            ActionItem(title: "新建关键结果 (KR)", subtitle: "⇧⌘N · 拆解衡量指标", symbol: "target") {
                store.openNewKR()
            },
            ActionItem(title: "打开本周聚焦", subtitle: "风险项、待打卡与关键动作", symbol: "scope") {
                store.selection = .focus
            },
            ActionItem(title: "打开变更台账", subtitle: "回溯每一次目标调整原因", symbol: "clock.arrow.circlepath") {
                store.selection = .revisions
            },
            ActionItem(title: "生成周报 / 周期复盘", subtitle: "⇧⌘S · 一键导出 Markdown", symbol: "doc.text") {
                store.selection = .summaries
            },
        ]

        for obj in store.workspace.objectives {
            all.append(ActionItem(title: obj.title, subtitle: "目标 · \(obj.status.displayName)", symbol: "flag") {
                store.selection = .cycle(obj.cycleId)
                store.inspectorSelection = .objective(obj.id)
                store.showInspector = true
            })
        }

        for kr in store.workspace.keyResults {
            all.append(ActionItem(title: kr.title, subtitle: "KR · \(ProgressCalculator.formattedValue(kr.currentValue, kr: kr)) / \(ProgressCalculator.formattedValue(kr.targetValue, kr: kr))", symbol: "chart.bar") {
                if let obj = store.objective(id: kr.objectiveId) {
                    store.selection = .cycle(obj.cycleId)
                }
                store.inspectorSelection = .keyResult(kr.id)
                store.showInspector = true
            })
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return all }
        return all.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed) || $0.subtitle.localizedCaseInsensitiveContains(trimmed)
        }
    }
}
