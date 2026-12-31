import Foundation
import Testing
@testable import TackCore

@Suite("TackCore Tests")
struct TackCoreTests {
    private func makeStore() throws -> SQLiteStore {
        try SQLiteStore(inMemory: true)
    }

    private func makeSampleCycle() -> Cycle {
        let start = Date(timeIntervalSince1970: 1_760_000_000)
        let end = start.addingTimeInterval(90 * 86_400)
        return Cycle(title: "2026 Q4", startDate: start, endDate: end, status: .active, scoringMode: .percentage)
    }

    @Test("Schema version and WAL storage initialize cleanly")
    func schemaInitialization() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("TackTests-\(UUID().uuidString)")
        let dbURL = tmpDir.appendingPathComponent("tack.sqlite")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = try SQLiteStore(url: dbURL)
        #expect(try store.schemaVersion() == 1)
        let cycle = makeSampleCycle()
        try store.createCycle(cycle)

        let reopened = try SQLiteStore(url: dbURL)
        let data = try reopened.loadWorkspace()
        #expect(data.cycles.count == 1)
        #expect(data.cycles.first?.title == "2026 Q4")
    }

    @Test("Progress calculation handles all 4 KR types and excludes dropped KRs")
    func progressCalculation() throws {
        let obj = Objective(cycleId: UUID(), title: "O1")
        let krPct = KeyResult(objectiveId: obj.id, title: "Pct", metricType: .percentage, startValue: 0, targetValue: 100, currentValue: 50, weight: 1)
        let krDec = KeyResult(objectiveId: obj.id, title: "Latency", metricType: .number, startValue: 400, targetValue: 100, currentValue: 250, unit: "ms", weight: 1)
        let krBool = KeyResult(objectiveId: obj.id, title: "Launch", metricType: .boolean, startValue: 0, targetValue: 1, currentValue: 1, weight: 1)
        let krMile = KeyResult(objectiveId: obj.id, title: "Steps", metricType: .milestone, startValue: 0, targetValue: 100, currentValue: 0, weight: 1)
        let krDropped = KeyResult(objectiveId: obj.id, title: "Dropped", metricType: .percentage, startValue: 0, targetValue: 100, currentValue: 0, weight: 5, status: .dropped)

        let initiatives = [
            Initiative(keyResultId: krMile.id, title: "A", isDone: true),
            Initiative(keyResultId: krMile.id, title: "B", isDone: false),
        ]

        #expect(abs(ProgressCalculator.krProgress(krPct) - 0.5) < 0.001)
        #expect(abs(ProgressCalculator.krProgress(krDec) - 0.5) < 0.001)
        #expect(abs(ProgressCalculator.krProgress(krBool) - 1.0) < 0.001)
        #expect(abs(ProgressCalculator.krProgress(krMile, initiatives: initiatives) - 0.5) < 0.001)

        // Average of (0.5 + 0.5 + 1.0 + 0.5) / 4 = 0.625 (dropped excluded)
        let objScore = ProgressCalculator.objectiveProgress(
            obj,
            keyResults: [krPct, krDec, krBool, krMile, krDropped],
            initiatives: initiatives
        )
        #expect(abs(objScore - 0.625) < 0.001)
    }

    @Test("Revisions record diffs for retargeting, dropping, and carry-over")
    func revisionTracking() throws {
        let store = try makeStore()
        let c1 = makeSampleCycle()
        let c2 = Cycle(title: "2027 Q1", startDate: c1.endDate, endDate: c1.endDate.addingTimeInterval(90 * 86_400))
        try store.createCycle(c1)
        try store.createCycle(c2)

        let o1 = Objective(cycleId: c1.id, title: "完成产品发布")
        let o2 = Objective(cycleId: c2.id, title: "持续增长")
        try store.createObjective(o1)
        try store.createObjective(o2)

        let kr = KeyResult(objectiveId: o1.id, title: "下载量", metricType: .number, startValue: 0, targetValue: 1000, currentValue: 300, unit: "人")
        try store.createKeyResult(kr)

        var retargeted = kr
        retargeted.targetValue = 600
        let ev1 = try store.reviseKeyResult(retargeted, reasonTag: .scopeNarrowed, reasonNote: "先做核心渠道")
        #expect(ev1?.action == .retargeted)
        #expect(ev1?.diffs.contains { $0.field == "目标值" && $0.before == "1000人" && $0.after == "600人" } == true)

        var dropped = retargeted
        dropped.status = .dropped
        let ev2 = try store.reviseKeyResult(dropped, reasonTag: .businessPivot, reasonNote: "优先级调整")
        #expect(ev2?.action == .dropped)

        let cloned = try store.carryOverKeyResult(krId: kr.id, targetObjectiveId: o2.id, reasonNote: "下季度继续")
        #expect(cloned.carriedFromId == kr.id)
        #expect(cloned.objectiveId == o2.id)
    }

    @Test("Check-in updates KR state and generates deterministic summaries with redaction")
    func checkInAndSummary() throws {
        let store = try makeStore()
        let now = Date()
        let cycle = Cycle(title: "2026 Q4", startDate: now.addingTimeInterval(-30 * 86_400), endDate: now.addingTimeInterval(30 * 86_400))
        try store.createCycle(cycle)
        let obj = Objective(cycleId: cycle.id, title: "提升ProjectAlpha交付效率")
        try store.createObjective(obj)
        let kr = KeyResult(objectiveId: obj.id, title: "自动化构建覆盖率", metricType: .percentage, startValue: 0, targetValue: 100, currentValue: 20, unit: "%")
        try store.createKeyResult(kr)

        try store.recordCheckIn(krId: kr.id, newValue: 65, confidence: .atRisk, note: "ProjectAlpha 流水线打通", at: now)
        var changed = kr
        changed.currentValue = 65
        changed.targetValue = 80
        try store.reviseKeyResult(changed, reasonTag: .targetCalibrated, reasonNote: "聚焦核心模块", at: now)

        let data = try store.loadWorkspace()
        let storedKR = data.keyResults.first { $0.id == kr.id }
        #expect(storedKR?.currentValue == 65)
        #expect(storedKR?.confidence == .atRisk)

        let weekly = SummaryGenerator.generate(
            kind: .weekly,
            cycle: cycle,
            data: data,
            rangeStart: now.addingTimeInterval(-7 * 86_400),
            rangeEnd: now.addingTimeInterval(60),
            redactTerms: ["ProjectAlpha"]
        )
        #expect(weekly.contains("20% → 65%"))
        #expect(weekly.contains("指标校准"))
        #expect(weekly.contains("[已脱敏]"))
        #expect(!weekly.contains("ProjectAlpha"))

        let retro = SummaryGenerator.generate(
            kind: .cycleRetro,
            cycle: cycle,
            data: data,
            rangeStart: cycle.startDate,
            rangeEnd: cycle.endDate
        )
        #expect(retro.contains("周期复盘"))

        let exec = SummaryGenerator.generate(
            kind: .executive,
            cycle: cycle,
            data: data,
            rangeStart: cycle.startDate,
            rangeEnd: cycle.endDate
        )
        #expect(exec.contains("汇报简报"))
    }

    @Test("JSON export/import round-trip and CSV export work reliably")
    func importExportRoundTrip() throws {
        let store = try makeStore()
        try DemoSeeder.seedIfEmpty(store: store)
        let original = try store.loadWorkspace()

        let jsonData = try store.exportJSONData()
        let csv = try store.exportCSV()
        #expect(csv.contains("2026 Q4"))
        #expect(csv.contains("累计自然下载用户达到 600 人"))

        let store2 = try makeStore()
        try store2.importJSONData(jsonData, replaceExisting: true)
        let restored = try store2.loadWorkspace()
        #expect(restored.cycles.count == original.cycles.count)
        #expect(restored.objectives.count == original.objectives.count)
        #expect(restored.keyResults.count == original.keyResults.count)
        #expect(restored.checkIns.count == original.checkIns.count)
        #expect(restored.revisions.count == original.revisions.count)
    }
}
