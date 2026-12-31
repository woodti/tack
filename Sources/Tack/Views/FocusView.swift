import SwiftUI
import TackCore

struct FocusView: View {
    @Bindable var store: TackStore

    var body: some View {
        let now = Date()
        let activeKRs = store.workspace.keyResults.filter { $0.status == .active }
        let attentionKRs = activeKRs.filter { $0.confidence != .onTrack }
        let staleKRs = activeKRs.filter { kr in
            guard let last = store.checkIns(for: kr.id).first else { return true }
            return now.timeIntervalSince(last.createdAt) > 7 * 86_400
        }
        let openInitiatives = store.workspace.initiatives.filter { !$0.isDone }

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                sectionCard(title: "需要关注的风险项", subtitle: "信心灯为「有风险」或「偏离」的活跃 KR", isEmpty: attentionKRs.isEmpty, emptyText: "太棒了，当前没有风险或偏离项。") {
                    ForEach(attentionKRs) { kr in
                        focusKRRow(kr, hint: kr.confidence.displayName)
                    }
                }

                sectionCard(title: "超过 7 天未打卡", subtitle: "及时打卡，周末生成周报零压力", isEmpty: staleKRs.isEmpty, emptyText: "所有活跃 KR 近 7 天都已打卡。") {
                    ForEach(staleKRs) { kr in
                        let hint: String = {
                            if let last = store.checkIns(for: kr.id).first {
                                let days = max(1, Int(now.timeIntervalSince(last.createdAt) / 86_400))
                                return "\(days) 天前"
                            }
                            return "尚未打卡"
                        }()
                        focusKRRow(kr, hint: hint)
                    }
                }

                sectionCard(title: "待办关键动作", subtitle: "直接勾选即可推进里程碑型 KR 进度", isEmpty: openInitiatives.isEmpty, emptyText: "暂无未完成的关键动作。") {
                    ForEach(openInitiatives) { item in
                        let parentTitle = store.keyResult(id: item.keyResultId)?.title ?? ""
                        HStack(spacing: 10) {
                            Button {
                                store.toggleInitiative(id: item.id)
                            } label: {
                                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.isDone ? Color.green : Color.secondary)
                            }
                            .buttonStyle(.plain)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.body)
                                if !parentTitle.isEmpty {
                                    Text(parentTitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle("本周聚焦")
        .navigationSubtitle("优先处理风险、待打卡与关键动作")
    }

    private func sectionCard<Content: View>(
        title: String,
        subtitle: String,
        isEmpty: Bool,
        emptyText: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider()
            if isEmpty {
                Text(emptyText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                content()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func focusKRRow(_ kr: KeyResult, hint: String) -> some View {
        let progress = ProgressCalculator.krProgress(kr, initiatives: store.initiatives(for: kr.id))
        return HStack(spacing: 10) {
            ConfidenceDot(level: kr.confidence, size: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(kr.title)
                    .font(.body)
                Text("\(ProgressCalculator.formattedValue(kr.currentValue, kr: kr)) / \(ProgressCalculator.formattedValue(kr.targetValue, kr: kr)) · \(hint)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(Int((progress * 100).rounded()))%")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Button("打卡") {
                store.openQuickCheckIn(krId: kr.id)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            store.inspectorSelection = .keyResult(kr.id)
            store.showInspector = true
        }
    }
}
