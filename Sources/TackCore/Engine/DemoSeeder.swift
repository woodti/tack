import Foundation

public enum DemoSeeder {
    /// Populates realistic fictional Chinese demo data only when the database is empty.
    public static func seedIfEmpty(store: SQLiteStore, now: Date = Date()) throws {
        let existing = try store.loadWorkspace()
        guard existing.cycles.isEmpty else { return }

        let cal = Calendar.current
        let qStart = cal.date(byAdding: .day, value: -55, to: now) ?? now
        let qEnd = cal.date(byAdding: .day, value: 35, to: now) ?? now
        let d = { (daysAgo: Int) -> Date in
            cal.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        }

        let cycle = Cycle(
            title: "2026 Q4",
            startDate: qStart,
            endDate: qEnd,
            status: .active,
            scoringMode: .percentage
        )
        try store.createCycle(cycle)

        // Objective 1
        let o1 = Objective(
            cycleId: cycle.id,
            title: "打造口碑过硬的原生效率产品 v1.0",
            notes: "聚焦高频刚需场景，做到启动快、零打扰、开箱即用",
            weight: 1.0,
            status: .active,
            sortOrder: 0,
            createdAt: d(50),
            updatedAt: d(2)
        )
        try store.createObjective(o1, recordRevision: false)

        let kr1 = KeyResult(
            objectiveId: o1.id,
            title: "完成核心功能开发并正式公开发布",
            metricType: .milestone,
            startValue: 0,
            targetValue: 100,
            currentValue: 67,
            unit: "%",
            weight: 1.2,
            confidence: .onTrack,
            status: .active,
            sortOrder: 0,
            createdAt: d(50),
            updatedAt: d(2)
        )
        try store.createKeyResult(kr1, recordRevision: false)
        try store.addInitiative(Initiative(keyResultId: kr1.id, title: "完成本地 SQLite 存储与迁移机制", isDone: true, sortOrder: 0))
        try store.addInitiative(Initiative(keyResultId: kr1.id, title: "完成 Liquid Glass 主界面与检查器", isDone: true, sortOrder: 1))
        try store.addInitiative(Initiative(keyResultId: kr1.id, title: "接入 Sparkle 自动更新并完成公证", isDone: false, sortOrder: 2))

        let kr2 = KeyResult(
            objectiveId: o1.id,
            title: "累计自然下载用户达到 600 人",
            metricType: .number,
            startValue: 0,
            targetValue: 600,
            currentValue: 410,
            unit: "人",
            weight: 1.0,
            confidence: .onTrack,
            status: .active,
            sortOrder: 1,
            createdAt: d(50),
            updatedAt: d(1)
        )
        try store.createKeyResult(kr2, recordRevision: false)

        let kr3 = KeyResult(
            objectiveId: o1.id,
            title: "接入企业 SSO 登录体系",
            metricType: .boolean,
            startValue: 0,
            targetValue: 1,
            currentValue: 0,
            unit: "",
            weight: 0.8,
            confidence: .offTrack,
            status: .active,
            sortOrder: 2,
            createdAt: d(48),
            updatedAt: d(14)
        )
        try store.createKeyResult(kr3, recordRevision: false)

        // Objective 2
        let o2 = Objective(
            cycleId: cycle.id,
            title: "沉淀可复用的内容与复盘节奏",
            notes: "把零散实践变成结构化经验，降低重复沟通成本",
            weight: 0.8,
            status: .active,
            sortOrder: 1,
            createdAt: d(45),
            updatedAt: d(3)
        )
        try store.createObjective(o2, recordRevision: false)

        let kr4 = KeyResult(
            objectiveId: o2.id,
            title: "输出高质量深度技术复盘文章",
            metricType: .number,
            startValue: 0,
            targetValue: 8,
            currentValue: 5,
            unit: "篇",
            weight: 1.0,
            confidence: .atRisk,
            status: .active,
            sortOrder: 0,
            createdAt: d(45),
            updatedAt: d(4)
        )
        try store.createKeyResult(kr4, recordRevision: false)

        let kr5 = KeyResult(
            objectiveId: o2.id,
            title: "核心页面平均首屏加载耗时降至 150ms",
            metricType: .number,
            startValue: 420,
            targetValue: 150,
            currentValue: 195,
            unit: "ms",
            weight: 1.0,
            confidence: .onTrack,
            status: .active,
            sortOrder: 1,
            createdAt: d(40),
            updatedAt: d(3)
        )
        try store.createKeyResult(kr5, recordRevision: false)

        // Historical check-ins
        try store.recordCheckIn(krId: kr2.id, newValue: 260, confidence: .onTrack, note: "社区帖带来首波自然体验用户", at: d(12))
        try store.recordCheckIn(krId: kr2.id, newValue: 410, confidence: .onTrack, note: "上线 Homebrew Cask 后新增稳定", at: d(2))
        try store.recordCheckIn(krId: kr4.id, newValue: 5, confidence: .atRisk, note: "上周集中修 bug，写作排期顺延", at: d(4))
        try store.recordCheckIn(krId: kr5.id, newValue: 195, confidence: .onTrack, note: "派生统计加入缓存后明显提速", at: d(3))

        // Revisions simulating frequent OKR changes
        var kr2Revised = kr2
        kr2Revised.currentValue = 410
        kr2Revised.targetValue = 600
        try store.reviseKeyResult(
            kr2Revised,
            reasonTag: .targetCalibrated,
            reasonNote: "上线节奏顺延两周，将目标从 1000 校准为更现实的 600",
            at: d(18)
        )

        var kr4Revised = kr4
        kr4Revised.currentValue = 5
        kr4Revised.targetValue = 6
        try store.reviseKeyResult(
            kr4Revised,
            reasonTag: .scopeNarrowed,
            reasonNote: "宁缺毋滥，从 8 篇短文收窄为 6 篇深度实践复盘",
            at: d(10)
        )

        var kr3Dropped = kr3
        kr3Dropped.status = .dropped
        try store.reviseKeyResult(
            kr3Dropped,
            reasonTag: .businessPivot,
            reasonNote: "当前定位为纯本地个人工具，暂不做重型企业账号系统",
            at: d(8)
        )
    }
}
