import AppKit
import SwiftUI
import TackCore

struct SummaryStudioView: View {
    @Bindable var store: TackStore
    @State private var selectedKind: SummaryKind = .weekly
    @State private var rangeDays: Int = 7
    @State private var redactInput: String = ""
    @State private var draftTitle: String = ""
    @State private var draftMarkdown: String = ""
    @State private var selectedDocId: UUID? = nil

    var body: some View {
        VStack(spacing: 0) {
            controlBar
            Divider()
            HSplitView {
                editorPane
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                archivePane
                    .frame(minWidth: 200, idealWidth: 240, maxWidth: 300, maxHeight: .infinity)
            }
        }
        .navigationTitle("总结归档")
        .navigationSubtitle("100% 本地生成周报、周期复盘与汇报简报")
        .onAppear {
            if draftMarkdown.isEmpty {
                generateDraft()
            }
        }
    }

    private var controlBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Picker("模板", selection: $selectedKind) {
                    ForEach(SummaryKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)

                Picker("时间范围", selection: $rangeDays) {
                    Text("近 7 天").tag(7)
                    Text("近 30 天").tag(30)
                    Text("整周期").tag(365)
                }
                .labelsHidden()
                .frame(width: 96)

                TextField("脱敏词（逗号分隔）", text: $redactInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)

                Spacer()

                Button("生成草稿") {
                    generateDraft()
                }
                .buttonStyle(.borderedProminent)
            }

            HStack(spacing: 10) {
                Text(selectedKind.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("复制 Markdown") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(draftMarkdown, forType: .string)
                    store.statusMessage = "已复制到剪贴板"
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.8))
                        if store.statusMessage == "已复制到剪贴板" { store.statusMessage = nil }
                    }
                }
                .controlSize(.small)

                Button("导出 .md") {
                    let name = draftTitle.isEmpty ? selectedKind.displayName : draftTitle
                    store.exportMarkdownWithPanel(title: name, content: draftMarkdown)
                }
                .controlSize(.small)

                Button("保存归档") {
                    saveCurrentDraft()
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var editorPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("总结标题", text: $draftTitle)
                .textFieldStyle(.plain)
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.top, 12)

            Divider()

            TextEditor(text: $draftMarkdown)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var archivePane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("历史归档")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(store.workspace.summaries.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(12)

            Divider()

            if store.workspace.summaries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text("尚未保存归档")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(store.workspace.summaries, selection: $selectedDocId) { doc in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(doc.title)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        HStack {
                            TagCapsule(text: doc.kind.displayName, tint: .accentColor)
                            Spacer()
                            Text(TackFormatters.shortDate.string(from: doc.updatedAt))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(doc.id)
                    .contextMenu {
                        Button("删除", role: .destructive) {
                            store.deleteSummary(id: doc.id)
                            if selectedDocId == doc.id { selectedDocId = nil }
                        }
                    }
                }
                .onChange(of: selectedDocId) { _, newId in
                    if let newId, let doc = store.workspace.summaries.first(where: { $0.id == newId }) {
                        draftTitle = doc.title
                        draftMarkdown = doc.contentMarkdown
                        selectedKind = doc.kind
                    }
                }
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func generateDraft() {
        guard let cycle = store.activeCycle else { return }
        let now = Date()
        let start = (selectedKind == .cycleRetro || rangeDays >= 365)
            ? cycle.startDate
            : (Calendar.current.date(byAdding: .day, value: -rangeDays, to: now) ?? cycle.startDate)
        let redactTerms = redactInput
            .split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

        draftTitle = "\(cycle.title) · \(selectedKind.displayName)（\(TackFormatters.shortDate.string(from: now))）"
        draftMarkdown = SummaryGenerator.generate(
            kind: selectedKind,
            cycle: cycle,
            data: store.workspace,
            rangeStart: start,
            rangeEnd: now,
            redactTerms: redactTerms
        )
        selectedDocId = nil
    }

    private func saveCurrentDraft() {
        guard let cycle = store.activeCycle, !draftMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let now = Date()
        let start = rangeDays >= 365 ? cycle.startDate : (Calendar.current.date(byAdding: .day, value: -rangeDays, to: now) ?? cycle.startDate)
        let doc = SummaryDoc(
            id: selectedDocId ?? UUID(),
            cycleId: cycle.id,
            title: draftTitle.isEmpty ? "\(cycle.title) · \(selectedKind.displayName)" : draftTitle,
            kind: selectedKind,
            rangeStart: start,
            rangeEnd: now,
            contentMarkdown: draftMarkdown,
            createdAt: now,
            updatedAt: now
        )
        store.saveSummary(doc)
        selectedDocId = doc.id
    }
}
