import Foundation

public struct CycleStats: Sendable, Hashable {
    public var progress: Double
    public var googleScore: Double
    public var objectiveCount: Int
    public var activeKRCount: Int
    public var achievedKRCount: Int
    public var droppedKRCount: Int
    public var onTrackCount: Int
    public var atRiskCount: Int
    public var offTrackCount: Int
    public var revisionCount: Int
    public var checkInCount: Int

    public init(
        progress: Double = 0,
        googleScore: Double = 0,
        objectiveCount: Int = 0,
        activeKRCount: Int = 0,
        achievedKRCount: Int = 0,
        droppedKRCount: Int = 0,
        onTrackCount: Int = 0,
        atRiskCount: Int = 0,
        offTrackCount: Int = 0,
        revisionCount: Int = 0,
        checkInCount: Int = 0
    ) {
        self.progress = progress
        self.googleScore = googleScore
        self.objectiveCount = objectiveCount
        self.activeKRCount = activeKRCount
        self.achievedKRCount = achievedKRCount
        self.droppedKRCount = droppedKRCount
        self.onTrackCount = onTrackCount
        self.atRiskCount = atRiskCount
        self.offTrackCount = offTrackCount
        self.revisionCount = revisionCount
        self.checkInCount = checkInCount
    }
}

public enum ProgressCalculator {
    public static func krProgress(_ kr: KeyResult, initiatives: [Initiative] = []) -> Double {
        if kr.status == .achieved { return 1.0 }
        switch kr.metricType {
        case .boolean:
            return kr.currentValue >= 1.0 ? 1.0 : 0.0
        case .milestone:
            if !initiatives.isEmpty {
                let done = initiatives.filter(\.isDone).count
                return Double(done) / Double(initiatives.count)
            }
            return clamp01(kr.currentValue / 100.0)
        case .percentage:
            let span = kr.targetValue - kr.startValue
            if abs(span) < 0.0001 {
                return clamp01(kr.currentValue / 100.0)
            }
            return clamp01((kr.currentValue - kr.startValue) / span)
        case .number:
            let span = kr.targetValue - kr.startValue
            if abs(span) < 0.0001 {
                return kr.currentValue >= kr.targetValue ? 1.0 : 0.0
            }
            return clamp01((kr.currentValue - kr.startValue) / span)
        }
    }

    public static func objectiveProgress(
        _ objective: Objective,
        keyResults: [KeyResult],
        initiatives: [Initiative] = []
    ) -> Double {
        if objective.status == .achieved { return 1.0 }
        let active = keyResults.filter { $0.objectiveId == objective.id && $0.status != .dropped }
        guard !active.isEmpty else { return 0.0 }
        let initByKR = Dictionary(grouping: initiatives, by: \.keyResultId)
        var totalWeight = 0.0
        var weightedSum = 0.0
        for kr in active {
            let w = max(kr.weight, 0.01)
            weightedSum += krProgress(kr, initiatives: initByKR[kr.id] ?? []) * w
            totalWeight += w
        }
        return totalWeight > 0 ? clamp01(weightedSum / totalWeight) : 0.0
    }

    public static func cycleStats(cycleId: UUID, data: WorkspaceData) -> CycleStats {
        let objectives = data.objectives.filter { $0.cycleId == cycleId }
        let objIds = Set(objectives.map(\.id))
        let krs = data.keyResults.filter { objIds.contains($0.objectiveId) }
        let krIds = Set(krs.map(\.id))
        let initiatives = data.initiatives.filter { krIds.contains($0.keyResultId) }

        let activeObjs = objectives.filter { $0.status != .dropped }
        var totalWeight = 0.0
        var weightedProgress = 0.0
        for obj in activeObjs {
            let w = max(obj.weight, 0.01)
            weightedProgress += objectiveProgress(obj, keyResults: krs, initiatives: initiatives) * w
            totalWeight += w
        }
        let progress = totalWeight > 0 ? clamp01(weightedProgress / totalWeight) : 0.0

        let nonDroppedKRs = krs.filter { $0.status != .dropped }
        let entityIds = objIds.union(krIds).union([cycleId])
        let revisionCount = data.revisions.filter { entityIds.contains($0.entityId) && $0.action != .created }.count
        let checkInCount = data.checkIns.filter { krIds.contains($0.keyResultId) }.count

        return CycleStats(
            progress: progress,
            googleScore: (progress * 10.0).rounded() / 10.0,
            objectiveCount: activeObjs.count,
            activeKRCount: krs.filter { $0.status == .active }.count,
            achievedKRCount: krs.filter { $0.status == .achieved }.count,
            droppedKRCount: krs.filter { $0.status == .dropped }.count,
            onTrackCount: nonDroppedKRs.filter { $0.confidence == .onTrack }.count,
            atRiskCount: nonDroppedKRs.filter { $0.confidence == .atRisk }.count,
            offTrackCount: nonDroppedKRs.filter { $0.confidence == .offTrack }.count,
            revisionCount: revisionCount,
            checkInCount: checkInCount
        )
    }

    public static func formattedValue(_ value: Double, kr: KeyResult) -> String {
        switch kr.metricType {
        case .boolean:
            return value >= 1.0 ? "已达成" : "未达成"
        case .percentage, .milestone:
            return "\(formatNumber(value))%"
        case .number:
            return "\(formatNumber(value))\(kr.unit)"
        }
    }

    public static func formattedScore(_ progress: Double, mode: ScoringMode) -> String {
        let clamped = clamp01(progress)
        switch mode {
        case .percentage:
            return "\(Int((clamped * 100.0).rounded()))%"
        case .googleScale:
            return String(format: "%.2f", clamped)
        }
    }

    public static func formatNumber(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.001 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.1f", value)
    }

    private static func clamp01(_ value: Double) -> Double {
        min(max(value, 0.0), 1.0)
    }
}
