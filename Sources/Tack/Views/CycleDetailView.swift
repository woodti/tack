import SwiftUI
import TackCore

struct CycleDetailView: View {
    @Bindable var store: TackStore
    let cycle: Cycle

    var body: some View {
        let stats = store.stats(for: cycle.id)
        let objectives = store.objectives(in: cycle.id)

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerCard(stats: stats)
                filterBar(stats: stats)

                if objectives.isEmpty {
                    ContentUnavailableView {
                        Label("当前周期还没有目标", systemImage: "target")
                    } description: {
                        Text("点击右上角「新建目标」添加 Objective，再拆解 2–4 个关键结果。")
                    } actions: {
                        Button("新建目标") {
                            store.showNewObjective = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 48)
                } else {
                    ForEach(Array(objectives.enumerated()), id: \.element.id) { index, obj in
                        objectiveSection(index: index + 1, objective: obj)
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle(cycle.title)
        .navigationSubtitle("\(TackFormatters.fullDate.string(from: cycle.startDate)) – \(TackFormatters.fullDate.string(from: cycle.endDate))")
    }

    private func headerCard(stats: CycleStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("周期整体达成")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(ProgressCalculator.formattedScore(stats.progress, mode: cycle.scoringMode))
                        .font(.system(size: 32, weight: .semibold, design: .rounded).monospacedDigit())
                }

                Spacer()

                HStack(spacing: 16) {
                    metricPill(label: "进行中", value: "\(stats.activeKRCount)", tint: .primary)
                    metricPill(label: "已达成", value: "\(stats.achievedKRCount)", tint: .green)
                    metricPill(label: "风险/偏离", value: "\(stats.atRiskCount + stats.offTrackCount)", tint: (stats.atRiskCount + stats.offTrackCount) > 0 ? .orange : .secondary)
                    metricPill(label: "累计变更", value: "\(stats.revisionCount)", tint: stats.revisionCount > 0 ? .blue : .secondary)
                }
            }

            CompactProgressBar(
                progress: stats.progress,
                tint: stats.offTrackCount > 0 ? .orange : .accentColor,
                height: 8
            )
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func metricPill(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func filterBar(stats: CycleStats) -> some View {
        HStack(spacing: 8) {
            Picker("筛选", selection: $store.confidenceFilter) {
                Text("全部").tag(ConfidenceLevel?.none)
                Text("正常").tag(ConfidenceLevel?.some(.onTrack))
                Text("有风险").tag(ConfidenceLevel?.some(.atRisk))
                Text("偏离").tag(ConfidenceLevel?.some(.offTrack))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 260)

            Spacer()

            if stats.droppedKRCount > 0 {
                Toggle("显示已放弃 (\(stats.droppedKRCount))", isOn: $store.showDropped)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("分制", selection: Binding(
                get: { cycle.scoringMode },
                set: { store.updateCycleScoringMode(cycleId: cycle.id, mode: $0) }
            )) {
                ForEach(ScoringMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .frame(width: 125)
        }
    }

    private func objectiveSection(index: Int, objective: Objective) -> some View {
        let allKRs = store.workspace.keyResults.filter { $0.objectiveId == objective.id }
        let visibleKRs = store.keyResults(in: objective.id)
        let objProgress = ProgressCalculator.objectiveProgress(objective, keyResults: allKRs, initiatives: store.workspace.initiatives)
        let isSelected = store.inspectorSelection == .objective(objective.id)
        let revCount = store.nonCreateRevisionCount(for: objective.id)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("O\(index)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(objective.status == .dropped ? Color.secondary : Color.accentColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(objective.title)
                            .font(.headline)
                            .strikethrough(objective.status == .dropped)
                            .foregroundStyle(objective.status == .dropped ? .secondary : .primary)
                            .lineLimit(2)

                        if revCount > 0 {
                            TagCapsule(text: "↻ \(revCount)次变更", tint: .blue)
                        }
                        if objective.status != .active {
                            TagCapsule(text: objective.status.displayName, tint: objective.status.color)
                        }
                    }
                    if !objective.notes.isEmpty {
                        Text(objective.notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 12)

                Text(ProgressCalculator.formattedScore(objProgress, mode: cycle.scoringMode))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.primary)

                Button {
                    store.openNewKR(objectiveId: objective.id)
                } label: {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("为此目标添加关键结果")
            }
            .contentShape(Rectangle())
            .onTapGesture {
                store.inspectorSelection = .objective(objective.id)
                store.showInspector = true
            }

            if visibleKRs.isEmpty {
                Text("当前筛选下暂无关键结果")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 36)
                    .padding(.vertical, 4)
            } else {
                Divider()
                VStack(spacing: 2) {
                    ForEach(visibleKRs) { kr in
                        krRow(kr)
                    }
                }
            }
        }
        .padding(14)
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.06), lineWidth: isSelected ? 1.5 : 1)
        )
    }

    private func krRow(_ kr: KeyResult) -> some View {
        let items = store.initiatives(for: kr.id)
        let progress = ProgressCalculator.krProgress(kr, initiatives: items)
        let revCount = store.nonCreateRevisionCount(for: kr.id)
        let lastCheckIn = store.checkIns(for: kr.id).first
        let isSelected = store.inspectorSelection == .keyResult(kr.id)

        return HStack(spacing: 12) {
            ConfidenceDot(level: kr.status == .dropped ? .onTrack : kr.confidence, size: 8)
                .opacity(kr.status == .dropped ? 0.25 : 1)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(kr.title)
                        .font(.body)
                        .strikethrough(kr.status == .dropped)
                        .foregroundStyle(kr.status == .dropped ? .secondary : .primary)
                        .lineLimit(2)

                    if revCount > 0 {
                        TagCapsule(text: "↻ \(revCount)", tint: .orange)
                    }
                    if kr.carriedFromId != nil {
                        TagCapsule(text: "顺延", tint: .teal)
                    }
                    if kr.status != .active {
                        TagCapsule(text: kr.status.displayName, tint: kr.status.color)
                    }
                }

                HStack(spacing: 10) {
                    Text("\(ProgressCalculator.formattedValue(kr.currentValue, kr: kr)) / \(ProgressCalculator.formattedValue(kr.targetValue, kr: kr))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let last = lastCheckIn {
                        Text("上次打卡 \(TackFormatters.shortDate.string(from: last.createdAt))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    } else if kr.metricType == .milestone && !items.isEmpty {
                        Text("\(items.filter(\.isDone).count)/\(items.count) 里程碑")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                CompactProgressBar(
                    progress: progress,
                    tint: kr.status == .dropped ? .secondary : kr.confidence.color,
                    height: 6
                )
                .frame(width: 90)

                Text(ProgressCalculator.formattedScore(progress, mode: cycle.scoringMode))
                    .font(.callout.weight(.medium).monospacedDigit())
                    .frame(width: 48, alignment: .trailing)
                    .foregroundStyle(kr.status == .dropped ? .secondary : .primary)

                Button {
                    store.openQuickCheckIn(krId: kr.id)
                } label: {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(kr.status == .dropped)
                .help("打卡更新进度")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            isSelected ? Color.accentColor.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            store.inspectorSelection = .keyResult(kr.id)
            store.showInspector = true
        }
    }
}
