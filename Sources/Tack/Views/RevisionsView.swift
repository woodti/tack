import SwiftUI
import TackCore

struct RevisionsView: View {
    @Bindable var store: TackStore
    @State private var selectedTag: RevisionReasonTag? = nil
    @State private var showCreated: Bool = false

    var body: some View {
        let filtered = store.workspace.revisions.filter { event in
            if !showCreated && event.action == .created { return false }
            if let selectedTag, event.reasonTag != selectedTag { return false }
            return true
        }

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Picker("原因", selection: $selectedTag) {
                        Text("全部原因").tag(RevisionReasonTag?.none)
                        ForEach(RevisionReasonTag.allCases) { tag in
                            Text(tag.displayName).tag(RevisionReasonTag?.some(tag))
                        }
                    }
                    .frame(maxWidth: 160)

                    Toggle("包含新建记录", isOn: $showCreated)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("共 \(filtered.count) 条记录")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if filtered.isEmpty {
                    ContentUnavailableView {
                        Label("暂无符合条件的变更记录", systemImage: "clock.arrow.circlepath")
                    } description: {
                        Text("在右侧检查器修改目标标题、目标值或状态时，会自动在此留下完整轨迹。")
                    }
                    .padding(.vertical, 48)
                } else {
                    VStack(spacing: 10) {
                        ForEach(filtered) { event in
                            revisionCard(event)
                        }
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle("变更台账")
        .navigationSubtitle("每次目标调整都有据可查")
    }

    private func revisionCard(_ event: RevisionEvent) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: event.action.symbolName)
                .font(.title3)
                .foregroundStyle(event.action.color)
                .frame(width: 24)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    TagCapsule(text: event.action.displayName, tint: event.action.color)
                    if let tag = event.reasonTag {
                        TagCapsule(text: tag.displayName, tint: .secondary)
                    }
                    Text(event.entityTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text(TackFormatters.dateTime.string(from: event.createdAt))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if !event.diffs.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(event.diffs.enumerated()), id: \.offset) { _, diff in
                            Text(diff.summaryText)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.primary.opacity(0.88))
                        }
                    }
                }

                if !event.reasonNote.isEmpty {
                    Text(event.reasonNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            switch event.entityType {
            case .kr:
                if store.keyResult(id: event.entityId) != nil {
                    store.inspectorSelection = .keyResult(event.entityId)
                    store.showInspector = true
                }
            case .objective:
                if store.objective(id: event.entityId) != nil {
                    store.inspectorSelection = .objective(event.entityId)
                    store.showInspector = true
                }
            case .cycle:
                break
            }
        }
    }
}
