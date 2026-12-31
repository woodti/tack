import SwiftUI
import TackCore

struct QuickCheckInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: TackStore
    let initialKRId: UUID?

    @State private var selectedKRId: UUID?
    @State private var valueText: String = ""
    @State private var confidence: ConfidenceLevel = .onTrack
    @State private var note: String = ""

    private var activeKRs: [KeyResult] {
        store.workspace.keyResults.filter { $0.status == .active }
    }

    private var selectedKR: KeyResult? {
        activeKRs.first { $0.id == selectedKRId }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("快速打卡", systemImage: "checkmark.circle.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.tint)
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if activeKRs.isEmpty {
                ContentUnavailableView("没有进行中的关键结果", systemImage: "tray", description: Text("先在周期中新建 KR 再进行打卡。"))
            } else {
                Picker("关键结果", selection: $selectedKRId) {
                    ForEach(activeKRs) { kr in
                        Text(kr.title).tag(UUID?.some(kr.id))
                    }
                }
                .onChange(of: selectedKRId) { _, _ in syncFromSelected() }

                if let kr = selectedKR {
                    HStack(spacing: 12) {
                        if kr.metricType == .boolean {
                            Toggle("已达成此关键结果", isOn: Binding(
                                get: { (Double(valueText) ?? 0) >= 1 },
                                set: { valueText = $0 ? "1" : "0" }
                            ))
                        } else {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("最新数值（当前 \(ProgressCalculator.formattedValue(kr.currentValue, kr: kr)) / 目标 \(ProgressCalculator.formattedValue(kr.targetValue, kr: kr))）")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack {
                                    TextField("数值", text: $valueText)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 110)
                                    Text(kr.unit)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("信心灯")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("信心灯", selection: $confidence) {
                            ForEach(ConfidenceLevel.allCases) { level in
                                Text(level.displayName).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("一句话进展 / 阻塞（可选）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("例如：已完成公证脚本联调，下周上线", text: $note)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { submit() }
                    }
                }

                HStack {
                    Spacer()
                    Button("记录打卡") {
                        submit()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedKR == nil)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear {
            selectedKRId = initialKRId ?? activeKRs.first?.id
            syncFromSelected()
        }
    }

    private func syncFromSelected() {
        guard let kr = selectedKR else { return }
        valueText = ProgressCalculator.formatNumber(kr.currentValue)
        confidence = kr.confidence
        note = ""
    }

    private func submit() {
        guard let kr = selectedKR else { return }
        let newValue = Double(valueText) ?? kr.currentValue
        store.recordCheckIn(krId: kr.id, newValue: newValue, confidence: confidence, note: note)
        dismiss()
    }
}
