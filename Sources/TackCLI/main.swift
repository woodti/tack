import Foundation
import TackCore

@main
struct TackCLI {
    static func main() {
        do {
            try run(arguments: Array(CommandLine.arguments.dropFirst()))
        } catch {
            fputs("错误：\(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func run(arguments: [String]) throws {
        var args = arguments
        var dbURL = SQLiteStore.defaultDatabaseURL

        if let dbIdx = args.firstIndex(of: "--db"), dbIdx + 1 < args.count {
            dbURL = URL(fileURLWithPath: args[dbIdx + 1])
            args.removeSubrange(dbIdx...(dbIdx + 1))
        }

        guard let command = args.first else {
            printUsage()
            return
        }
        let rest = Array(args.dropFirst())
        let store = try SQLiteStore(url: dbURL)

        switch command {
        case "list":
            try handleList(store: store, args: rest)
        case "checkin":
            try handleCheckIn(store: store, args: rest)
        case "revise":
            try handleRevise(store: store, args: rest)
        case "summary":
            try handleSummary(store: store, args: rest)
        case "export":
            try handleExport(store: store, args: rest)
        case "-h", "--help", "help":
            printUsage()
        default:
            fputs("未知命令：\(command)\n\n", stderr)
            printUsage()
            exit(2)
        }
    }

    private static func handleList(store: SQLiteStore, args: [String]) throws {
        let data = try store.loadWorkspace()
        let asJSON = args.contains("--json")
        guard let cycle = data.cycles.first(where: { $0.status == .active }) ?? data.cycles.first else {
            print("暂无周期数据。请先打开 Tack（塔克目标）应用创建周期。")
            return
        }

        if asJSON {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let out = try encoder.encode(data)
            print(String(decoding: out, as: UTF8.self))
            return
        }

        let stats = ProgressCalculator.cycleStats(cycleId: cycle.id, data: data)
        print("\(cycle.title) · 整体进度 \(ProgressCalculator.formattedScore(stats.progress, mode: cycle.scoringMode)) · 变更 \(stats.revisionCount) 次")
        let objs = data.objectives.filter { $0.cycleId == cycle.id }
        let initByKR = Dictionary(grouping: data.initiatives, by: \.keyResultId)
        for (idx, obj) in objs.enumerated() {
            let p = ProgressCalculator.objectiveProgress(obj, keyResults: data.keyResults, initiatives: data.initiatives)
            print("\nO\(idx + 1) \(obj.title) [\(ProgressCalculator.formattedScore(p, mode: cycle.scoringMode))] (\(obj.status.displayName))")
            let krs = data.keyResults.filter { $0.objectiveId == obj.id }
            for kr in krs {
                let kp = ProgressCalculator.krProgress(kr, initiatives: initByKR[kr.id] ?? [])
                let revCount = data.revisions.filter { $0.entityId == kr.id && $0.action != .created }.count
                let prefix = String(kr.id.uuidString.prefix(8)).lowercased()
                let revPart = revCount > 0 ? " ↻\(revCount)" : ""
                print("  - [\(prefix)] \(kr.title)  \(ProgressCalculator.formattedValue(kr.currentValue, kr: kr))/\(ProgressCalculator.formattedValue(kr.targetValue, kr: kr))  \(Int((kp * 100).rounded()))%  (\(kr.confidence.displayName) · \(kr.status.displayName)\(revPart))")
            }
        }
    }

    private static func handleCheckIn(store: SQLiteStore, args: [String]) throws {
        guard let prefix = args.first else {
            throw TackStoreError.invalidData("用法：tack checkin <kr-id-prefix> --value <num> [--confidence onTrack|atRisk|offTrack] [--note \"...\"]")
        }
        guard let rawVal = flagValue("--value", in: args), let value = Double(rawVal) else {
            throw TackStoreError.invalidData("请通过 --value 提供数值。")
        }
        let confidence = flagValue("--confidence", in: args).flatMap(ConfidenceLevel.init(rawValue:)) ?? .onTrack
        let note = flagValue("--note", in: args) ?? ""

        let data = try store.loadWorkspace()
        let kr = try findKR(prefix: prefix, in: data.keyResults)
        let checkIn = try store.recordCheckIn(krId: kr.id, newValue: value, confidence: confidence, note: note)
        print("已打卡：\(kr.title)  \(ProgressCalculator.formattedValue(checkIn.previousValue, kr: kr)) → \(ProgressCalculator.formattedValue(checkIn.newValue, kr: kr))（\(confidence.displayName)）")
    }

    private static func handleRevise(store: SQLiteStore, args: [String]) throws {
        guard let prefix = args.first else {
            throw TackStoreError.invalidData("用法：tack revise <kr-id-prefix> [--title \"...\"] [--target <num>] [--status active|achieved|paused|dropped] [--tag ...] [--reason \"...\"]")
        }
        let data = try store.loadWorkspace()
        var kr = try findKR(prefix: prefix, in: data.keyResults)
        if let title = flagValue("--title", in: args) { kr.title = title }
        if let rawTarget = flagValue("--target", in: args), let t = Double(rawTarget) { kr.targetValue = t }
        if let rawStatus = flagValue("--status", in: args), let st = ObjectiveStatus(rawValue: rawStatus) { kr.status = st }
        let tag = flagValue("--tag", in: args).flatMap(RevisionReasonTag.init(rawValue:))
        let reason = flagValue("--reason", in: args) ?? ""

        if let rev = try store.reviseKeyResult(kr, reasonTag: tag, reasonNote: reason) {
            let diffSummary = rev.diffs.map(\.summaryText).joined(separator: "；")
            print("已记录变更 [\(rev.action.displayName)]：\(rev.entityTitle) \(diffSummary)")
        } else {
            print("未检测到变更内容。")
        }
    }

    private static func handleSummary(store: SQLiteStore, args: [String]) throws {
        let data = try store.loadWorkspace()
        guard let cycle = data.cycles.first(where: { $0.status == .active }) ?? data.cycles.first else {
            throw TackStoreError.notFound("没有可用周期")
        }
        let kind = flagValue("--kind", in: args).flatMap(SummaryKind.init(rawValue:)) ?? .weekly
        let days = flagValue("--days", in: args).flatMap(Int.init) ?? 7
        let now = Date()
        let start = kind == .cycleRetro ? cycle.startDate : (Calendar.current.date(byAdding: .day, value: -days, to: now) ?? cycle.startDate)
        let markdown = SummaryGenerator.generate(kind: kind, cycle: cycle, data: data, rangeStart: start, rangeEnd: now)

        if let output = flagValue("--output", in: args) {
            try markdown.write(toFile: output, atomically: true, encoding: .utf8)
            print("已写入：\(output)")
        } else {
            print(markdown)
        }
    }

    private static func handleExport(store: SQLiteStore, args: [String]) throws {
        let format = flagValue("--format", in: args)?.lowercased() ?? "json"
        let outputPath = flagValue("--output", in: args)
        switch format {
        case "json":
            let data = try store.exportJSONData()
            if let outputPath {
                try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
                print("已导出 JSON：\(outputPath)")
            } else {
                print(String(decoding: data, as: UTF8.self))
            }
        case "csv":
            let csv = try store.exportCSV()
            if let outputPath {
                try csv.write(toFile: outputPath, atomically: true, encoding: .utf8)
                print("已导出 CSV：\(outputPath)")
            } else {
                print(csv)
            }
        default:
            throw TackStoreError.invalidData("不支持的格式：\(format)（可选 json 或 csv）")
        }
    }

    private static func findKR(prefix: String, in krs: [KeyResult]) throws -> KeyResult {
        let lowered = prefix.lowercased()
        let matches = krs.filter { $0.id.uuidString.lowercased().hasPrefix(lowered) }
        guard let first = matches.first else {
            throw TackStoreError.notFound("未找到 ID 前缀为 \(prefix) 的 KR")
        }
        guard matches.count == 1 else {
            throw TackStoreError.invalidData("前缀 \(prefix) 匹配到多条 KR，请提供更长前缀")
        }
        return first
    }

    private static func flagValue(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func printUsage() {
        print("""
        tack — 塔克目标（Tack）命令行工具

        用法：
          tack [--db <path>] list [--json]
          tack [--db <path>] checkin <kr-id-prefix> --value <num> [--confidence onTrack|atRisk|offTrack] [--note "..."]
          tack [--db <path>] revise <kr-id-prefix> [--title "..."] [--target <num>] [--status active|achieved|paused|dropped] [--tag businessPivot|scopeNarrowed|targetCalibrated|urgentInsert|blocked|other] [--reason "..."]
          tack [--db <path>] summary [--kind weekly|cycleRetro|executive] [--days 7] [--output <file>]
          tack [--db <path>] export --format json|csv [--output <file>]
        """)
    }
}
