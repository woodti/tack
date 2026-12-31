import Foundation

public enum SummaryGenerator {
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let shortDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd"
        return f
    }()

    public static func generate(
        kind: SummaryKind,
        cycle: Cycle,
        data: WorkspaceData,
        rangeStart: Date,
        rangeEnd: Date,
        redactTerms: [String] = []
    ) -> String {
        let objectives = data.objectives.filter { $0.cycleId == cycle.id }
        let objIds = Set(objectives.map(\.id))
        let krs = data.keyResults.filter { objIds.contains($0.objectiveId) }
        let krById = Dictionary(uniqueKeysWithValues: krs.map { ($0.id, $0) })
        let krIds = Set(krs.map(\.id))
        let initiatives = data.initiatives.filter { krIds.contains($0.keyResultId) }
        let initByKR = Dictionary(grouping: initiatives, by: \.keyResultId)
        let entityIds = objIds.union(krIds).union([cycle.id])

        let inRangeCheckIns = data.checkIns.filter {
            krIds.contains($0.keyResultId) && $0.createdAt >= rangeStart && $0.createdAt <= rangeEnd
        }
        let inRangeRevisions = data.revisions.filter {
            entityIds.contains($0.entityId) && $0.createdAt >= rangeStart && $0.createdAt <= rangeEnd && $0.action != .created
        }
        let stats = ProgressCalculator.cycleStats(cycleId: cycle.id, data: data)

        let raw: String
        switch kind {
        case .weekly:
            raw = buildWeekly(
                cycle: cycle,
                stats: stats,
                krs: krs,
                krById: krById,
                initByKR: initByKR,
                checkIns: inRangeCheckIns,
                revisions: inRangeRevisions,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd
            )
        case .cycleRetro:
            raw = buildCycleRetro(
                cycle: cycle,
                stats: stats,
                objectives: objectives,
                krs: krs,
                initByKR: initByKR,
                revisions: data.revisions.filter { entityIds.contains($0.entityId) && $0.action != .created }
            )
        case .executive:
            raw = buildExecutive(
                cycle: cycle,
                stats: stats,
                objectives: objectives,
                krs: krs,
                initByKR: initByKR,
                revisions: inRangeRevisions,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd
            )
        }

        return applyRedaction(raw, terms: redactTerms)
    }

    private static func buildWeekly(
        cycle: Cycle,
        stats: CycleStats,
        krs: [KeyResult],
        krById: [UUID: KeyResult],
        initByKR: [UUID: [Initiative]],
        checkIns: [CheckIn],
        revisions: [RevisionEvent],
        rangeStart: Date,
        rangeEnd: Date
    ) -> String {
        var lines: [String] = []
        lines.append("# \(cycle.title) · 周度快报（\(dayFormatter.string(from: rangeStart)) 至 \(dayFormatter.string(from: rangeEnd))）")
        lines.append("")
        lines.append("> 整体进度：**\(ProgressCalculator.formattedScore(stats.progress, mode: cycle.scoringMode))** · 进行中 KR：\(stats.activeKRCount) · 已达成：\(stats.achievedKRCount) · 周期累计变更：\(stats.revisionCount) 次")
        lines.append("")

        lines.append("## 一、本期进度推进")
        if checkIns.isEmpty {
            lines.append("- 本时间段暂无打卡记录。")
        } else {
            for c in checkIns {
                guard let kr = krById[c.keyResultId] else { continue }
                let fromStr = ProgressCalculator.formattedValue(c.previousValue, kr: kr)
                let toStr = ProgressCalculator.formattedValue(c.newValue, kr: kr)
                let notePart = c.note.isEmpty ? "" : " — \(c.note)"
                lines.append("- **\(kr.title)**：`\(fromStr) → \(toStr)`（\(c.confidence.displayName) · \(shortDateFormatter.string(from: c.createdAt))）\(notePart)")
            }
        }
        lines.append("")

        lines.append("## 二、目标变动清单（Delta）")
        if revisions.isEmpty {
            lines.append("- 本期无目标变更。")
        } else {
            for rev in revisions {
                let tag = rev.reasonTag.map { "[\($0.displayName)] " } ?? ""
                let diffText = rev.diffs.map(\.summaryText).joined(separator: "；")
                let reason = rev.reasonNote.isEmpty ? "" : "（原因：\(rev.reasonNote)）"
                let detail = diffText.isEmpty ? rev.action.displayName : diffText
                lines.append("- \(tag)**\(rev.entityTitle)**：\(detail)\(reason) · \(shortDateFormatter.string(from: rev.createdAt))")
            }
        }
        lines.append("")

        lines.append("## 三、风险与阻塞")
        let risky = krs.filter { $0.status == .active && $0.confidence != .onTrack }
        if risky.isEmpty {
            lines.append("- 当前无标黄/标红风险项。")
        } else {
            for kr in risky {
                let pct = Int((ProgressCalculator.krProgress(kr, initiatives: initByKR[kr.id] ?? []) * 100).rounded())
                lines.append("- [\(kr.confidence.displayName)] **\(kr.title)**（当前 \(pct)%）")
            }
        }
        lines.append("")

        lines.append("## 四、下周聚焦动作")
        let openActions = krs
            .filter { $0.status == .active }
            .flatMap { kr in
                (initByKR[kr.id] ?? []).filter { !$0.isDone }.prefix(2).map { (kr.title, $0.title) }
            }
        if openActions.isEmpty {
            lines.append("- 暂无待办关键动作，可在右侧检查器为 KR 补充。")
        } else {
            for (krTitle, action) in openActions.prefix(8) {
                lines.append("- [ ] \(action)（关联：\(krTitle)）")
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func buildCycleRetro(
        cycle: Cycle,
        stats: CycleStats,
        objectives: [Objective],
        krs: [KeyResult],
        initByKR: [UUID: [Initiative]],
        revisions: [RevisionEvent]
    ) -> String {
        var lines: [String] = []
        lines.append("# \(cycle.title) · 周期复盘")
        lines.append("")
        lines.append("- 周期区间：\(dayFormatter.string(from: cycle.startDate)) 至 \(dayFormatter.string(from: cycle.endDate))")
        lines.append("- 综合达成：**\(Int((stats.progress * 100).rounded()))%**（Google 分制：**\(String(format: "%.2f", stats.progress))**）")
        lines.append("- 分布：已达成 \(stats.achievedKRCount) · 进行中 \(stats.activeKRCount) · 已放弃 \(stats.droppedKRCount) · 累计调整 \(stats.revisionCount) 次")
        lines.append("")

        let allInitiatives = initByKR.values.flatMap { $0 }
        lines.append("## 一、逐目标拆解")
        for (idx, obj) in objectives.enumerated() {
            let objScore = ProgressCalculator.objectiveProgress(obj, keyResults: krs, initiatives: allInitiatives)
            lines.append("### O\(idx + 1). \(obj.title)（\(ProgressCalculator.formattedScore(objScore, mode: cycle.scoringMode)) · \(obj.status.displayName)）")
            let objKRs = krs.filter { $0.objectiveId == obj.id }
            for kr in objKRs {
                let p = ProgressCalculator.krProgress(kr, initiatives: initByKR[kr.id] ?? [])
                let revCount = revisions.filter { $0.entityId == kr.id }.count
                let revSuffix = revCount > 0 ? " · 变更 \(revCount) 次" : ""
                lines.append("- **\(kr.title)**：\(ProgressCalculator.formattedValue(kr.currentValue, kr: kr)) / \(ProgressCalculator.formattedValue(kr.targetValue, kr: kr))（\(ProgressCalculator.formattedScore(p, mode: cycle.scoringMode)) · \(kr.status.displayName)\(revSuffix)）")
            }
            lines.append("")
        }

        lines.append("## 二、亮点成果")
        let highlights = krs.filter {
            $0.status == .achieved || ProgressCalculator.krProgress($0, initiatives: initByKR[$0.id] ?? []) >= 0.75
        }
        if highlights.isEmpty {
            lines.append("- 暂无达成度 ≥ 75% 的关键结果。")
        } else {
            for kr in highlights {
                let p = ProgressCalculator.krProgress(kr, initiatives: initByKR[kr.id] ?? [])
                lines.append("- ✅ **\(kr.title)**（\(Int((p * 100).rounded()))%）")
            }
        }
        lines.append("")

        lines.append("## 三、变更与放弃复盘")
        if revisions.isEmpty {
            lines.append("- 本周期目标稳定，无中途变更记录。")
        } else {
            for rev in revisions {
                let tag = rev.reasonTag.map { "[\($0.displayName)] " } ?? ""
                let reason = rev.reasonNote.isEmpty ? "未填写原因" : rev.reasonNote
                lines.append("- \(tag)**\(rev.entityTitle)**（\(rev.action.displayName)）：\(reason)")
            }
        }
        lines.append("")

        lines.append("## 四、建议顺延至下一周期")
        let carryCandidates = krs.filter {
            $0.status == .active && ProgressCalculator.krProgress($0, initiatives: initByKR[$0.id] ?? []) < 0.9
        }
        if carryCandidates.isEmpty {
            lines.append("- 无待顺延项。")
        } else {
            for kr in carryCandidates {
                let p = Int((ProgressCalculator.krProgress(kr, initiatives: initByKR[kr.id] ?? []) * 100).rounded())
                lines.append("- \(kr.title)（当前进度 \(p)%）")
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func buildExecutive(
        cycle: Cycle,
        stats: CycleStats,
        objectives: [Objective],
        krs: [KeyResult],
        initByKR: [UUID: [Initiative]],
        revisions: [RevisionEvent],
        rangeStart: Date,
        rangeEnd: Date
    ) -> String {
        var lines: [String] = []
        lines.append("# \(cycle.title) · 汇报简报")
        lines.append("*统计区间：\(dayFormatter.string(from: rangeStart)) — \(dayFormatter.string(from: rangeEnd))*")
        lines.append("")
        lines.append("**核心结论**：当前整体完成度 **\(ProgressCalculator.formattedScore(stats.progress, mode: cycle.scoringMode))**（正常 \(stats.onTrackCount) / 风险 \(stats.atRiskCount) / 偏离 \(stats.offTrackCount)），关键目标调整 \(revisions.count) 次。")
        lines.append("")

        let allInitiatives = initByKR.values.flatMap { $0 }
        lines.append("## 核心产出")
        for obj in objectives where obj.status != .dropped {
            let p = ProgressCalculator.objectiveProgress(obj, keyResults: krs, initiatives: allInitiatives)
            lines.append("- **\(obj.title)**（\(Int((p * 100).rounded()))%）")
            let topKRs = krs.filter { $0.objectiveId == obj.id && $0.status != .dropped }
            for kr in topKRs {
                lines.append("  - \(kr.title)：\(ProgressCalculator.formattedValue(kr.currentValue, kr: kr)) / \(ProgressCalculator.formattedValue(kr.targetValue, kr: kr))（\(kr.confidence.displayName)）")
            }
        }
        lines.append("")

        lines.append("## 关键转向与取舍")
        let keyRevs = revisions.filter { $0.action == .retargeted || $0.action == .dropped || $0.action == .carriedOver }
        if keyRevs.isEmpty {
            lines.append("- 本期方向保持一致，无重大范围变更。")
        } else {
            for rev in keyRevs {
                let tag = rev.reasonTag.map { "[\($0.displayName)] " } ?? ""
                lines.append("- \(tag)\(rev.entityTitle)：\(rev.reasonNote.isEmpty ? rev.action.displayName : rev.reasonNote)")
            }
        }
        lines.append("")

        lines.append("## 下一阶段重点")
        let nextKRs = krs.filter { $0.status == .active }.sorted { a, b in
            a.confidence.priority < b.confidence.priority
        }
        for kr in nextKRs.prefix(5) {
            lines.append("- 推进 **\(kr.title)**（当前 \(ProgressCalculator.formattedValue(kr.currentValue, kr: kr))，目标 \(ProgressCalculator.formattedValue(kr.targetValue, kr: kr))）")
        }

        return lines.joined(separator: "\n")
    }

    public static func applyRedaction(_ text: String, terms: [String]) -> String {
        var result = text
        for rawTerm in terms {
            let term = rawTerm.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            result = result.replacingOccurrences(of: term, with: "[已脱敏]", options: [.caseInsensitive])
        }
        return result
    }
}

private extension ConfidenceLevel {
    var priority: Int {
        switch self {
        case .offTrack: 0
        case .atRisk: 1
        case .onTrack: 2
        }
    }
}
