import Foundation

public enum ScoringMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case percentage
    case googleScale

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .percentage: "百分比 (%)"
        case .googleScale: "Google (0.0–1.0)"
        }
    }
}

public enum CycleStatus: String, Codable, Sendable, CaseIterable, Identifiable {
    case active
    case completed
    case archived

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .active: "进行中"
        case .completed: "已结束"
        case .archived: "已归档"
        }
    }
}

public enum ObjectiveStatus: String, Codable, Sendable, CaseIterable, Identifiable {
    case active
    case achieved
    case paused
    case dropped

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .active: "进行中"
        case .achieved: "已达成"
        case .paused: "已暂停"
        case .dropped: "已放弃"
        }
    }
}

public enum KRMetricType: String, Codable, Sendable, CaseIterable, Identifiable {
    case percentage
    case number
    case boolean
    case milestone

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .percentage: "百分比"
        case .number: "数值"
        case .boolean: "是否达成"
        case .milestone: "里程碑"
        }
    }
}

public enum ConfidenceLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case onTrack
    case atRisk
    case offTrack

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .onTrack: "正常"
        case .atRisk: "有风险"
        case .offTrack: "偏离"
        }
    }
    public var shortLabel: String {
        switch self {
        case .onTrack: "绿"
        case .atRisk: "黄"
        case .offTrack: "红"
        }
    }
}

public enum RevisionEntityType: String, Codable, Sendable, CaseIterable {
    case cycle
    case objective
    case kr
}

public enum RevisionAction: String, Codable, Sendable, CaseIterable, Identifiable {
    case created
    case edited
    case retargeted
    case statusChanged
    case carriedOver
    case dropped

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .created: "创建"
        case .edited: "调整内容"
        case .retargeted: "调整目标"
        case .statusChanged: "变更状态"
        case .carriedOver: "顺延结转"
        case .dropped: "放弃目标"
        }
    }
}

public enum RevisionReasonTag: String, Codable, Sendable, CaseIterable, Identifiable {
    case businessPivot
    case scopeNarrowed
    case targetCalibrated
    case urgentInsert
    case blocked
    case other

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .businessPivot: "业务转向"
        case .scopeNarrowed: "范围收窄"
        case .targetCalibrated: "指标校准"
        case .urgentInsert: "临时插队"
        case .blocked: "前置阻塞"
        case .other: "其他"
        }
    }
}

public enum SummaryKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case weekly
    case cycleRetro
    case executive

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .weekly: "周度快报"
        case .cycleRetro: "周期复盘"
        case .executive: "汇报简报"
        }
    }
    public var subtitle: String {
        switch self {
        case .weekly: "本周推进、目标变动与风险聚焦"
        case .cycleRetro: "预期与实际对比、变更反思与结转建议"
        case .executive: "精炼产出、关键转向决策与下步重点"
        }
    }
}

public struct FieldDiff: Codable, Sendable, Hashable {
    public var field: String
    public var before: String
    public var after: String

    public init(field: String, before: String, after: String) {
        self.field = field
        self.before = before
        self.after = after
    }

    public var summaryText: String {
        "\(field)：\(before.isEmpty ? "（空）" : before) → \(after.isEmpty ? "（空）" : after)"
    }
}

public struct Cycle: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var title: String
    public var startDate: Date
    public var endDate: Date
    public var status: CycleStatus
    public var scoringMode: ScoringMode
    public var metadata: [String: JSONValue]

    public init(
        id: UUID = UUID(),
        title: String,
        startDate: Date,
        endDate: Date,
        status: CycleStatus = .active,
        scoringMode: ScoringMode = .percentage,
        metadata: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.status = status
        self.scoringMode = scoringMode
        self.metadata = metadata
    }
}

public struct Objective: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var cycleId: UUID
    public var title: String
    public var notes: String
    public var weight: Double
    public var status: ObjectiveStatus
    public var sortOrder: Int
    public var carriedFromId: UUID?
    public var createdAt: Date
    public var updatedAt: Date
    public var metadata: [String: JSONValue]

    public init(
        id: UUID = UUID(),
        cycleId: UUID,
        title: String,
        notes: String = "",
        weight: Double = 1.0,
        status: ObjectiveStatus = .active,
        sortOrder: Int = 0,
        carriedFromId: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        metadata: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.cycleId = cycleId
        self.title = title
        self.notes = notes
        self.weight = weight
        self.status = status
        self.sortOrder = sortOrder
        self.carriedFromId = carriedFromId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.metadata = metadata
    }
}

public struct KeyResult: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var objectiveId: UUID
    public var title: String
    public var metricType: KRMetricType
    public var startValue: Double
    public var targetValue: Double
    public var currentValue: Double
    public var unit: String
    public var weight: Double
    public var confidence: ConfidenceLevel
    public var status: ObjectiveStatus
    public var carriedFromId: UUID?
    public var sortOrder: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var metadata: [String: JSONValue]

    public init(
        id: UUID = UUID(),
        objectiveId: UUID,
        title: String,
        metricType: KRMetricType = .percentage,
        startValue: Double = 0,
        targetValue: Double = 100,
        currentValue: Double = 0,
        unit: String = "%",
        weight: Double = 1.0,
        confidence: ConfidenceLevel = .onTrack,
        status: ObjectiveStatus = .active,
        carriedFromId: UUID? = nil,
        sortOrder: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        metadata: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.objectiveId = objectiveId
        self.title = title
        self.metricType = metricType
        self.startValue = startValue
        self.targetValue = targetValue
        self.currentValue = currentValue
        self.unit = unit
        self.weight = weight
        self.confidence = confidence
        self.status = status
        self.carriedFromId = carriedFromId
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.metadata = metadata
    }
}

public struct Initiative: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var keyResultId: UUID
    public var title: String
    public var isDone: Bool
    public var dueDate: Date?
    public var sortOrder: Int

    public init(
        id: UUID = UUID(),
        keyResultId: UUID,
        title: String,
        isDone: Bool = false,
        dueDate: Date? = nil,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.keyResultId = keyResultId
        self.title = title
        self.isDone = isDone
        self.dueDate = dueDate
        self.sortOrder = sortOrder
    }
}

public struct CheckIn: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var keyResultId: UUID
    public var previousValue: Double
    public var newValue: Double
    public var confidence: ConfidenceLevel
    public var note: String
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        keyResultId: UUID,
        previousValue: Double,
        newValue: Double,
        confidence: ConfidenceLevel,
        note: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.keyResultId = keyResultId
        self.previousValue = previousValue
        self.newValue = newValue
        self.confidence = confidence
        self.note = note
        self.createdAt = createdAt
    }
}

public struct RevisionEvent: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var entityType: RevisionEntityType
    public var entityId: UUID
    public var entityTitle: String
    public var action: RevisionAction
    public var reasonTag: RevisionReasonTag?
    public var reasonNote: String
    public var diffs: [FieldDiff]
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        entityType: RevisionEntityType,
        entityId: UUID,
        entityTitle: String,
        action: RevisionAction,
        reasonTag: RevisionReasonTag? = nil,
        reasonNote: String = "",
        diffs: [FieldDiff] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.entityType = entityType
        self.entityId = entityId
        self.entityTitle = entityTitle
        self.action = action
        self.reasonTag = reasonTag
        self.reasonNote = reasonNote
        self.diffs = diffs
        self.createdAt = createdAt
    }
}

public struct SummaryDoc: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var cycleId: UUID
    public var title: String
    public var kind: SummaryKind
    public var rangeStart: Date
    public var rangeEnd: Date
    public var contentMarkdown: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        cycleId: UUID,
        title: String,
        kind: SummaryKind,
        rangeStart: Date,
        rangeEnd: Date,
        contentMarkdown: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.cycleId = cycleId
        self.title = title
        self.kind = kind
        self.rangeStart = rangeStart
        self.rangeEnd = rangeEnd
        self.contentMarkdown = contentMarkdown
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct WorkspaceData: Codable, Sendable, Hashable {
    public var cycles: [Cycle]
    public var objectives: [Objective]
    public var keyResults: [KeyResult]
    public var initiatives: [Initiative]
    public var checkIns: [CheckIn]
    public var revisions: [RevisionEvent]
    public var summaries: [SummaryDoc]

    public init(
        cycles: [Cycle] = [],
        objectives: [Objective] = [],
        keyResults: [KeyResult] = [],
        initiatives: [Initiative] = [],
        checkIns: [CheckIn] = [],
        revisions: [RevisionEvent] = [],
        summaries: [SummaryDoc] = []
    ) {
        self.cycles = cycles
        self.objectives = objectives
        self.keyResults = keyResults
        self.initiatives = initiatives
        self.checkIns = checkIns
        self.revisions = revisions
        self.summaries = summaries
    }
}

public struct ExportArchive: Codable, Sendable {
    public var schemaVersion: Int
    public var exportedAt: Date
    public var data: WorkspaceData

    public init(schemaVersion: Int = 1, exportedAt: Date = Date(), data: WorkspaceData) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.data = data
    }
}
