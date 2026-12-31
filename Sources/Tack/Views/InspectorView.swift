import SwiftUI
import TackCore

struct InspectorView: View {
    @Bindable var store: TackStore

    var body: some View {
        Group {
            switch store.inspectorSelection {
            case .none:
                ContentUnavailableView("选择目标或关键结果", systemImage: "sidebar.right", description: Text("点击任意 O / KR 查看详情、记录变更原因与历史时间线。"))
            case .objective(let id):
                if let obj = store.objective(id: id) {
                    ObjectiveInspector(store: store, objective: obj)
                        .id(obj.id)
                } else {
                    Text("条目已删除").foregroundStyle(.secondary)
                }
            case .keyResult(let id):
                if let kr = store.keyResult(id: id) {
                    KeyResultInspector(store: store, keyResult: kr)
                        .id(kr.id)
                } else {
                    Text("条目已删除").foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ObjectiveInspector: View {
    @Bindable var store: TackStore
    let objective: Objective

    @State private var title: String
    @State private var notes: String
    @State private var weight: Double
    @State private var status: ObjectiveStatus
    @State private var reasonTag: RevisionReasonTag = .targetCalibrated
    @State private var reasonNote: String = ""

    init(store: TackStore, objective: Objective) {
        self.store = store
        self.objective = objective
        _title = State(initialValue: objective.title)
        _notes = State(initialValue: objective.notes)
        _weight = State(initialValue: objective.weight)
        _status = State(initialValue: objective.status)
    }

    private var hasChanges: Bool {
        title != objective.title || notes != objective.notes || abs(weight - objective.weight) > 0.001 || status != objective.status
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("目标详情 (Objective)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("标题").font(.caption).foregroundStyle(.secondary)
                    TextField("目标标题", text: $title, axis: .vertical)
                        .textFieldStyle(.roundedBorder)

                    Text("说明").font(.caption).foregroundStyle(.secondary)
                    TextField("补充背景或原则", text: $notes, axis: .vertical)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Picker("状态", selection: $status) {
                            ForEach(ObjectiveStatus.allCases) { st in
                                Text(st.displayName).tag(st)
                            }
                        }
                        Stepper("权重 \(ProgressCalculator.formatNumber(weight))", value: $weight, in: 0.2...5.0, step: 0.2)
                            .font(.caption)
                    }
                }

                if hasChanges {
                    revisionBanner
                }

                HStack {
                    Button("新增 KR") {
                        store.openNewKR(objectiveId: objective.id)
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("删除目标", role: .destructive) {
                        store.deleteObjective(id: objective.id)
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.red)
                }

                Divider()
                timelineSection(events: store.revisions(for: objective.id))
            }
            .padding(14)
        }
    }

    private var revisionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("记录变更原因", systemImage: "clock.arrow.circlepath")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)

            Picker("标签", selection: $reasonTag) {
                ForEach(RevisionReasonTag.allCases) { tag in
                    Text(tag.displayName).tag(tag)
                }
            }
            .labelsHidden()

            TextField("一句话说明为何调整（可选）", text: $reasonNote)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("取消") {
                    title = objective.title
                    notes = objective.notes
                    weight = objective.weight
                    status = objective.status
                    reasonNote = ""
                }
                .controlSize(.small)
                Spacer()
                Button("保存并留痕") {
                    var updated = objective
                    updated.title = title
                    updated.notes = notes
                    updated.weight = weight
                    updated.status = status
                    store.reviseObjective(updated, reasonTag: reasonTag, reasonNote: reasonNote)
                    reasonNote = ""
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.25), lineWidth: 1)
        )
    }
}

private struct KeyResultInspector: View {
    @Bindable var store: TackStore
    let keyResult: KeyResult

    @State private var title: String
    @State private var targetValue: String
    @State private var startValue: String
    @State private var unit: String
    @State private var status: ObjectiveStatus
    @State private var reasonTag: RevisionReasonTag = .targetCalibrated
    @State private var reasonNote: String = ""
    @State private var newInitiativeTitle: String = ""
    @State private var showCarryOverPopover = false
    @FocusState private var isTitleFocused: Bool

    init(store: TackStore, keyResult: KeyResult) {
        self.store = store
        self.keyResult = keyResult
        _title = State(initialValue: keyResult.title)
        _targetValue = State(initialValue: ProgressCalculator.formatNumber(keyResult.targetValue))
        _startValue = State(initialValue: ProgressCalculator.formatNumber(keyResult.startValue))
        _unit = State(initialValue: keyResult.unit)
        _status = State(initialValue: keyResult.status)
    }

    private var parsedTarget: Double { Double(targetValue) ?? keyResult.targetValue }
    private var parsedStart: Double { Double(startValue) ?? keyResult.startValue }

    private var hasChanges: Bool {
        title != keyResult.title ||
        abs(parsedTarget - keyResult.targetValue) > 0.001 ||
        abs(parsedStart - keyResult.startValue) > 0.001 ||
        unit != keyResult.unit ||
        status != keyResult.status
    }

    var body: some View {
        let items = store.initiatives(for: keyResult.id)
        let progress = ProgressCalculator.krProgress(keyResult, initiatives: items)
        let checkIns = store.checkIns(for: keyResult.id)
        let revisions = store.revisions(for: keyResult.id)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("关键结果 (KR)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    TagCapsule(text: keyResult.confidence.displayName, tint: keyResult.confidence.color)
                }

                // Current Progress Summary
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.title.weight(.semibold).monospacedDigit())
                        Spacer()
                        Text("\(ProgressCalculator.formattedValue(keyResult.currentValue, kr: keyResult)) / \(ProgressCalculator.formattedValue(keyResult.targetValue, kr: keyResult))")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    CompactProgressBar(progress: progress, tint: keyResult.confidence.color, height: 7)
                    HStack {
                        Button("快速打卡") {
                            store.openQuickCheckIn(krId: keyResult.id)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Spacer()

                        Button("顺延…") {
                            showCarryOverPopover = true
                        }
                        .controlSize(.small)
                        .popover(isPresented: $showCarryOverPopover) {
                            carryOverPicker
                        }
                    }
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                // Editable Fields (Living OKR)
                VStack(alignment: .leading, spacing: 8) {
                    Text("标题").font(.caption).foregroundStyle(.secondary)
                    TextField("KR 标题", text: $title, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .focused($isTitleFocused)

                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("起始").font(.caption2).foregroundStyle(.secondary)
                            TextField("0", text: $startValue)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("目标").font(.caption2).foregroundStyle(.secondary)
                            TextField("100", text: $targetValue)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("单位").font(.caption2).foregroundStyle(.secondary)
                            TextField("%", text: $unit)
                                .textFieldStyle(.roundedBorder)
                        }
                        .frame(width: 56)
                    }

                    Picker("状态", selection: $status) {
                        ForEach(ObjectiveStatus.allCases) { st in
                            Text(st.displayName).tag(st)
                        }
                    }
                }

                if hasChanges {
                    revisionBanner
                }

                Divider()

                // Initiatives Checklist
                VStack(alignment: .leading, spacing: 8) {
                    Text("关键动作 / 里程碑 (\(items.filter(\.isDone).count)/\(items.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(items) { item in
                        HStack(spacing: 8) {
                            Button {
                                store.toggleInitiative(id: item.id)
                            } label: {
                                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.isDone ? Color.green : Color.secondary)
                            }
                            .buttonStyle(.plain)

                            Text(item.title)
                                .font(.callout)
                                .strikethrough(item.isDone)
                                .foregroundStyle(item.isDone ? .secondary : .primary)
                            Spacer()
                            Button {
                                store.deleteInitiative(id: item.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 6) {
                        TextField("添加关键动作…", text: $newInitiativeTitle)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { addInitiative() }
                        Button("添加") { addInitiative() }
                            .controlSize(.small)
                            .disabled(newInitiativeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Divider()
                timelineSection(events: revisions, checkIns: checkIns, kr: keyResult)

                Divider()
                HStack {
                    Spacer()
                    Button("删除此 KR", role: .destructive) {
                        store.deleteKeyResult(id: keyResult.id)
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }
            .padding(14)
        }
    }

    private var revisionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("记录这次调整的原因", systemImage: "clock.arrow.circlepath")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)

            Picker("原因标签", selection: $reasonTag) {
                ForEach(RevisionReasonTag.allCases) { tag in
                    Text(tag.displayName).tag(tag)
                }
            }
            .labelsHidden()

            TextField("一句话原因（可选，复盘自动引用）", text: $reasonNote)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button("还原") {
                    title = keyResult.title
                    startValue = ProgressCalculator.formatNumber(keyResult.startValue)
                    targetValue = ProgressCalculator.formatNumber(keyResult.targetValue)
                    unit = keyResult.unit
                    status = keyResult.status
                    reasonNote = ""
                }
                .controlSize(.small)
                Spacer()
                Button("保存并留痕") {
                    var updated = keyResult
                    updated.title = title
                    updated.startValue = parsedStart
                    updated.targetValue = parsedTarget
                    updated.unit = unit
                    updated.status = status
                    store.reviseKeyResult(updated, reasonTag: reasonTag, reasonNote: reasonNote)
                    reasonNote = ""
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.25), lineWidth: 1)
        )
    }

    private var carryOverPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选择目标 Objective")
                .font(.headline)
            let targets = store.workspace.objectives.filter { $0.id != keyResult.objectiveId && $0.status != .dropped }
            if targets.isEmpty {
                Text("暂无其他目标，请先创建新周期或目标。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(targets) { obj in
                    let cycleTitle = store.cycle(id: obj.cycleId)?.title ?? ""
                    Button {
                        store.carryOverKeyResult(krId: keyResult.id, targetObjectiveId: obj.id, reasonNote: "从历史目标顺延")
                        showCarryOverPopover = false
                    } label: {
                        HStack {
                            Text("[\(cycleTitle)] \(obj.title)")
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .frame(width: 260)
    }

    private func addInitiative() {
        store.addInitiative(krId: keyResult.id, title: newInitiativeTitle)
        newInitiativeTitle = ""
    }
}

private func timelineSection(events: [RevisionEvent], checkIns: [CheckIn] = [], kr: KeyResult? = nil) -> some View {
    enum Entry: Identifiable {
        case revision(RevisionEvent)
        case checkIn(CheckIn)
        var id: UUID {
            switch self {
            case .revision(let e): e.id
            case .checkIn(let c): c.id
            }
        }
        var date: Date {
            switch self {
            case .revision(let e): e.createdAt
            case .checkIn(let c): c.createdAt
            }
        }
    }

    let entries = (events.map(Entry.revision) + checkIns.map(Entry.checkIn)).sorted { $0.date > $1.date }

    return VStack(alignment: .leading, spacing: 10) {
        Text("演进与打卡时间线")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

        if entries.isEmpty {
            Text("暂无记录")
                .font(.caption)
                .foregroundStyle(.tertiary)
        } else {
            ForEach(entries) { entry in
                switch entry {
                case .revision(let ev):
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Image(systemName: ev.action.symbolName)
                                .font(.caption)
                                .foregroundStyle(ev.action.color)
                            Text(ev.action.displayName)
                                .font(.caption.weight(.medium))
                            if let tag = ev.reasonTag {
                                TagCapsule(text: tag.displayName, tint: .secondary)
                            }
                            Spacer()
                            Text(TackFormatters.shortDate.string(from: ev.createdAt))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        ForEach(Array(ev.diffs.enumerated()), id: \.offset) { _, d in
                            Text(d.summaryText)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if !ev.reasonNote.isEmpty {
                            Text(ev.reasonNote)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)

                case .checkIn(let c):
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            ConfidenceDot(level: c.confidence, size: 7)
                            Text("打卡")
                                .font(.caption.weight(.medium))
                            if let kr {
                                Text("\(ProgressCalculator.formattedValue(c.previousValue, kr: kr)) → \(ProgressCalculator.formattedValue(c.newValue, kr: kr))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(TackFormatters.shortDate.string(from: c.createdAt))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        if !c.note.isEmpty {
                            Text(c.note)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }
}
