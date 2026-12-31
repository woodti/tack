import AppKit
import Foundation
import Observation
import TackCore
import UniformTypeIdentifiers

enum SidebarSelection: Hashable, Identifiable {
    case focus
    case cycle(UUID)
    case revisions
    case summaries

    var id: String {
        switch self {
        case .focus: "focus"
        case .cycle(let uuid): "cycle:\(uuid.uuidString)"
        case .revisions: "revisions"
        case .summaries: "summaries"
        }
    }
}

enum InspectorSelection: Equatable {
    case none
    case objective(UUID)
    case keyResult(UUID)
}

@MainActor @Observable
final class TackStore {
    let store: SQLiteStore
    private(set) var workspace: WorkspaceData = WorkspaceData()
    private(set) var cycleStatsCache: [UUID: CycleStats] = [:]

    var selection: SidebarSelection? = nil
    var inspectorSelection: InspectorSelection = .none
    var showInspector: Bool = true
    var showDropped: Bool = false
    var confidenceFilter: ConfidenceLevel? = nil
    var defaultScoringMode: ScoringMode = .percentage {
        didSet {
            UserDefaults.standard.set(defaultScoringMode.rawValue, forKey: "tack.defaultScoringMode")
        }
    }

    // Sheet states
    var showQuickCheckIn: Bool = false
    var quickCheckInKRId: UUID? = nil
    var showCommandPalette: Bool = false
    var showNewCycle: Bool = false
    var showNewObjective: Bool = false
    var showNewKR: Bool = false
    var newKRObjectiveId: UUID? = nil

    // Lightweight toast/error feedback
    var errorMessage: String? = nil
    var statusMessage: String? = nil

    init(store: SQLiteStore? = nil) {
        if let saved = UserDefaults.standard.string(forKey: "tack.defaultScoringMode"),
           let mode = ScoringMode(rawValue: saved) {
            self.defaultScoringMode = mode
        }
        do {
            let db = try store ?? SQLiteStore(url: SQLiteStore.defaultDatabaseURL)
            self.store = db
            try DemoSeeder.seedIfEmpty(store: db)
            reload()
            if let active = activeCycle {
                selection = .cycle(active.id)
                if let firstKR = firstKR(in: active.id) {
                    inspectorSelection = .keyResult(firstKR.id)
                }
            } else {
                selection = .focus
            }
        } catch {
            fatalError("无法初始化 Tack 数据库：\(error.localizedDescription)")
        }
    }

    func reload() {
        do {
            let loaded = try store.loadWorkspace()
            workspace = loaded
            var cache: [UUID: CycleStats] = [:]
            for cycle in loaded.cycles {
                cache[cycle.id] = ProgressCalculator.cycleStats(cycleId: cycle.id, data: loaded)
            }
            cycleStatsCache = cache
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Derived Lookups

    var activeCycle: Cycle? {
        if case .cycle(let id) = selection, let c = workspace.cycles.first(where: { $0.id == id }) {
            return c
        }
        return workspace.cycles.first(where: { $0.status == .active }) ?? workspace.cycles.first
    }

    var totalRevisionCount: Int {
        workspace.revisions.filter { $0.action != .created }.count
    }

    func stats(for cycleId: UUID) -> CycleStats {
        cycleStatsCache[cycleId] ?? CycleStats(
            progress: 0, googleScore: 0, objectiveCount: 0, activeKRCount: 0,
            achievedKRCount: 0, droppedKRCount: 0, onTrackCount: 0, atRiskCount: 0,
            offTrackCount: 0, revisionCount: 0, checkInCount: 0
        )
    }

    func objectives(in cycleId: UUID) -> [Objective] {
        workspace.objectives
            .filter { $0.cycleId == cycleId && (showDropped || $0.status != .dropped) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    func keyResults(in objectiveId: UUID) -> [KeyResult] {
        workspace.keyResults
            .filter { $0.objectiveId == objectiveId }
            .filter { showDropped || $0.status != .dropped }
            .filter { confidenceFilter == nil || $0.confidence == confidenceFilter }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    func allKeyResults(in cycleId: UUID) -> [KeyResult] {
        let objIds = Set(workspace.objectives.filter { $0.cycleId == cycleId }.map(\.id))
        return workspace.keyResults.filter { objIds.contains($0.objectiveId) }
    }

    func initiatives(for krId: UUID) -> [Initiative] {
        workspace.initiatives.filter { $0.keyResultId == krId }.sorted { $0.sortOrder < $1.sortOrder }
    }

    func checkIns(for krId: UUID) -> [CheckIn] {
        workspace.checkIns.filter { $0.keyResultId == krId }.sorted { $0.createdAt > $1.createdAt }
    }

    func revisions(for entityId: UUID) -> [RevisionEvent] {
        workspace.revisions.filter { $0.entityId == entityId }.sorted { $0.createdAt > $1.createdAt }
    }

    func nonCreateRevisionCount(for entityId: UUID) -> Int {
        workspace.revisions.filter { $0.entityId == entityId && $0.action != .created }.count
    }

    func objective(id: UUID) -> Objective? {
        workspace.objectives.first { $0.id == id }
    }

    func keyResult(id: UUID) -> KeyResult? {
        workspace.keyResults.first { $0.id == id }
    }

    func cycle(id: UUID) -> Cycle? {
        workspace.cycles.first { $0.id == id }
    }

    func firstKR(in cycleId: UUID) -> KeyResult? {
        let objs = objectives(in: cycleId)
        for o in objs {
            if let kr = keyResults(in: o.id).first {
                return kr
            }
        }
        return nil
    }

    // MARK: - Mutations

    func perform(_ op: () throws -> Void, toast: String? = nil) {
        do {
            try op()
            reload()
            if let toast {
                statusMessage = toast
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2.2))
                    if self.statusMessage == toast {
                        self.statusMessage = nil
                    }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createCycle(title: String, startDate: Date, endDate: Date, scoringMode: ScoringMode) {
        let cycle = Cycle(title: title, startDate: startDate, endDate: endDate, status: .active, scoringMode: scoringMode)
        perform({ try store.createCycle(cycle) }, toast: "已创建周期「\(title)」")
        selection = .cycle(cycle.id)
    }

    func updateCycleScoringMode(cycleId: UUID, mode: ScoringMode) {
        guard var c = cycle(id: cycleId) else { return }
        c.scoringMode = mode
        perform({ try store.updateCycle(c) })
    }

    func createObjective(cycleId: UUID, title: String, notes: String, weight: Double) {
        let nextOrder = (workspace.objectives.filter { $0.cycleId == cycleId }.map(\.sortOrder).max() ?? -1) + 1
        let obj = Objective(cycleId: cycleId, title: title, notes: notes, weight: weight, sortOrder: nextOrder)
        perform({ try store.createObjective(obj) }, toast: "已新建目标")
        inspectorSelection = .objective(obj.id)
        showInspector = true
    }

    func reviseObjective(_ updated: Objective, reasonTag: RevisionReasonTag?, reasonNote: String) {
        perform({ _ = try store.reviseObjective(updated, reasonTag: reasonTag, reasonNote: reasonNote) }, toast: "已保存目标变更并留痕")
    }

    func deleteObjective(id: UUID) {
        perform({ try store.deleteObjective(id: id) }, toast: "已删除目标")
        if inspectorSelection == .objective(id) { inspectorSelection = .none }
    }

    func createKeyResult(
        objectiveId: UUID,
        title: String,
        metricType: KRMetricType,
        startValue: Double,
        targetValue: Double,
        currentValue: Double,
        unit: String,
        weight: Double
    ) {
        let nextOrder = (workspace.keyResults.filter { $0.objectiveId == objectiveId }.map(\.sortOrder).max() ?? -1) + 1
        let kr = KeyResult(
            objectiveId: objectiveId,
            title: title,
            metricType: metricType,
            startValue: startValue,
            targetValue: targetValue,
            currentValue: currentValue,
            unit: unit,
            weight: weight,
            sortOrder: nextOrder
        )
        perform({ try store.createKeyResult(kr) }, toast: "已新建关键结果")
        inspectorSelection = .keyResult(kr.id)
        showInspector = true
    }

    func reviseKeyResult(_ updated: KeyResult, reasonTag: RevisionReasonTag?, reasonNote: String) {
        perform({ _ = try store.reviseKeyResult(updated, reasonTag: reasonTag, reasonNote: reasonNote) }, toast: "已保存变更并记入台账")
    }

    func carryOverKeyResult(krId: UUID, targetObjectiveId: UUID, reasonNote: String) {
        var clonedId: UUID?
        perform({
            let cloned = try store.carryOverKeyResult(krId: krId, targetObjectiveId: targetObjectiveId, reasonNote: reasonNote)
            clonedId = cloned.id
        }, toast: "已顺延至目标周期")
        if let clonedId {
            inspectorSelection = .keyResult(clonedId)
        }
    }

    func deleteKeyResult(id: UUID) {
        perform({ try store.deleteKeyResult(id: id) }, toast: "已删除关键结果")
        if inspectorSelection == .keyResult(id) { inspectorSelection = .none }
    }

    func addInitiative(krId: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let nextOrder = (workspace.initiatives.filter { $0.keyResultId == krId }.map(\.sortOrder).max() ?? -1) + 1
        perform({ try store.addInitiative(Initiative(keyResultId: krId, title: trimmed, sortOrder: nextOrder)) })
    }

    func toggleInitiative(id: UUID) {
        perform({ try store.toggleInitiative(id: id) })
    }

    func deleteInitiative(id: UUID) {
        perform({ try store.deleteInitiative(id: id) })
    }

    func recordCheckIn(krId: UUID, newValue: Double, confidence: ConfidenceLevel, note: String) {
        perform({ _ = try store.recordCheckIn(krId: krId, newValue: newValue, confidence: confidence, note: note) }, toast: "已完成打卡")
    }

    func saveSummary(_ doc: SummaryDoc) {
        perform({ try store.saveSummary(doc) }, toast: "已归档总结")
    }

    func deleteSummary(id: UUID) {
        perform({ try store.deleteSummary(id: id) }, toast: "已删除总结归档")
    }

    func openQuickCheckIn(krId: UUID? = nil) {
        quickCheckInKRId = krId
        showQuickCheckIn = true
    }

    func openNewKR(objectiveId: UUID? = nil) {
        newKRObjectiveId = objectiveId ?? activeCycle.flatMap { objectives(in: $0.id).first?.id }
        showNewKR = true
    }

    // MARK: - Import / Export Panels

    func exportJSONWithPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Tack-Backup.json"
        if panel.runModal() == .OK, let url = panel.url {
            perform({
                let data = try store.exportJSONData()
                try data.write(to: url, options: .atomic)
            }, toast: "已导出 JSON 备份")
        }
    }

    func exportCSVWithPanel() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Tack-OKR.csv"
        if panel.runModal() == .OK, let url = panel.url {
            perform({
                let csv = try store.exportCSV(cycleId: activeCycle?.id)
                try csv.write(to: url, atomically: true, encoding: .utf8)
            }, toast: "已导出 CSV")
        }
    }

    func importJSONWithPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            perform({
                let data = try Data(contentsOf: url)
                try store.importJSONData(data, replaceExisting: false)
            }, toast: "已导入 JSON 备份")
        }
    }

    func exportMarkdownWithPanel(title: String, content: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "\(title).md"
        if panel.runModal() == .OK, let url = panel.url {
            perform({
                try content.write(to: url, atomically: true, encoding: .utf8)
            }, toast: "已导出 Markdown")
        }
    }

    func revealDatabaseInFinder() {
        if let url = store.databaseURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
}
