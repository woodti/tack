import SwiftUI
import TackCore

struct NewCycleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: TackStore

    @State private var title: String = "2027 Q1"
    @State private var startDate: Date = Date()
    @State private var endDate: Date = Calendar.current.date(byAdding: .day, value: 90, to: Date()) ?? Date()
    @State private var scoringMode: ScoringMode = .percentage

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("新建周期")
                .font(.title3.weight(.semibold))

            Form {
                TextField("周期名称", text: $title, prompt: Text("如 2027 Q1 或 1月冲刺"))
                DatePicker("开始日期", selection: $startDate, displayedComponents: .date)
                DatePicker("结束日期", selection: $endDate, displayedComponents: .date)
                Picker("默认分制", selection: $scoringMode) {
                    ForEach(ScoringMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("创建周期") {
                    store.createCycle(title: title.trimmingCharacters(in: .whitespacesAndNewlines), startDate: startDate, endDate: endDate, scoringMode: scoringMode)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            scoringMode = store.defaultScoringMode
        }
    }
}

struct NewObjectiveSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: TackStore
    let cycleId: UUID

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var weight: Double = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("新建目标 (Objective)")
                .font(.title3.weight(.semibold))

            Form {
                TextField("目标标题", text: $title, prompt: Text("希望达成什么有价值的结果？"))
                TextField("补充说明（可选）", text: $notes)
                Stepper("权重：\(ProgressCalculator.formatNumber(weight))", value: $weight, in: 0.2...5.0, step: 0.2)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("创建目标") {
                    store.createObjective(cycleId: cycleId, title: title.trimmingCharacters(in: .whitespacesAndNewlines), notes: notes.trimmingCharacters(in: .whitespacesAndNewlines), weight: weight)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

struct NewKRSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: TackStore
    let objectiveId: UUID

    @State private var title: String = ""
    @State private var metricType: KRMetricType = .percentage
    @State private var startValue: String = "0"
    @State private var targetValue: String = "100"
    @State private var unit: String = "%"
    @State private var weight: Double = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("新建关键结果 (KR)")
                .font(.title3.weight(.semibold))

            Form {
                TextField("KR 标题", text: $title, prompt: Text("如何量化衡量是否达成？"))
                Picker("度量类型", selection: $metricType) {
                    ForEach(KRMetricType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .onChange(of: metricType) { _, newType in
                    switch newType {
                    case .percentage, .milestone:
                        startValue = "0"; targetValue = "100"; unit = "%"
                    case .boolean:
                        startValue = "0"; targetValue = "1"; unit = ""
                    case .number:
                        startValue = "0"; targetValue = "10"; unit = ""
                    }
                }

                if metricType != .boolean {
                    TextField("起始值", text: $startValue)
                    TextField("目标值", text: $targetValue)
                    TextField("单位（如 % / 人 / 篇 / ms）", text: $unit)
                }
                Stepper("权重：\(ProgressCalculator.formatNumber(weight))", value: $weight, in: 0.2...5.0, step: 0.2)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("创建 KR") {
                    let start = Double(startValue) ?? 0
                    let target = Double(targetValue) ?? (metricType == .boolean ? 1 : 100)
                    store.createKeyResult(
                        objectiveId: objectiveId,
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        metricType: metricType,
                        startValue: start,
                        targetValue: target,
                        currentValue: start,
                        unit: unit,
                        weight: weight
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
