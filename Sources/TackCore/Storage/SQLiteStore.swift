import Foundation
import SQLite3

public enum TackStoreError: LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case executeFailed(String)
    case notFound(String)
    case invalidData(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let m): "无法打开数据库：\(m)"
        case .prepareFailed(let m): "SQL 预处理失败：\(m)"
        case .executeFailed(let m): "SQL 执行失败：\(m)"
        case .notFound(let m): "未找到记录：\(m)"
        case .invalidData(let m): "数据格式无效：\(m)"
        }
    }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class SQLiteStore: @unchecked Sendable {
    public static let currentSchemaVersion = 1

    public let databaseURL: URL?
    private let lock = NSLock()
    private var db: OpaquePointer?

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public static var defaultDatabaseURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("Tack", isDirectory: true).appendingPathComponent("tack.sqlite")
    }

    public init(url: URL) throws {
        self.databaseURL = url
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var handle: OpaquePointer?
        if sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            if let handle { sqlite3_close(handle) }
            throw TackStoreError.openFailed(msg)
        }
        self.db = handle
        try bootstrap()
    }

    public init(inMemory: Bool = true) throws {
        precondition(inMemory, "Use init(url:) for file-backed storage")
        self.databaseURL = nil
        var handle: OpaquePointer?
        if sqlite3_open_v2(":memory:", &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            if let handle { sqlite3_close(handle) }
            throw TackStoreError.openFailed(msg)
        }
        self.db = handle
        try bootstrap()
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public func schemaVersion() throws -> Int {
        try lock.withLock {
            try querySingleInt("SELECT CAST(value AS INTEGER) FROM schema_meta WHERE key = 'schema_version';") ?? 0
        }
    }

    private func bootstrap() throws {
        try lock.withLock {
            try exec("PRAGMA journal_mode = WAL;")
            try exec("PRAGMA foreign_keys = ON;")
            try exec("PRAGMA busy_timeout = 5000;")
            try exec("""
                CREATE TABLE IF NOT EXISTS schema_meta (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS cycles (
                    id TEXT PRIMARY KEY,
                    title TEXT NOT NULL,
                    start_date REAL NOT NULL,
                    end_date REAL NOT NULL,
                    status TEXT NOT NULL,
                    scoring_mode TEXT NOT NULL,
                    metadata_json TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS objectives (
                    id TEXT PRIMARY KEY,
                    cycle_id TEXT NOT NULL REFERENCES cycles(id) ON DELETE CASCADE,
                    title TEXT NOT NULL,
                    notes TEXT NOT NULL,
                    weight REAL NOT NULL,
                    status TEXT NOT NULL,
                    sort_order INTEGER NOT NULL,
                    carried_from_id TEXT,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    metadata_json TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS key_results (
                    id TEXT PRIMARY KEY,
                    objective_id TEXT NOT NULL REFERENCES objectives(id) ON DELETE CASCADE,
                    title TEXT NOT NULL,
                    metric_type TEXT NOT NULL,
                    start_value REAL NOT NULL,
                    target_value REAL NOT NULL,
                    current_value REAL NOT NULL,
                    unit TEXT NOT NULL,
                    weight REAL NOT NULL,
                    confidence TEXT NOT NULL,
                    status TEXT NOT NULL,
                    carried_from_id TEXT,
                    sort_order INTEGER NOT NULL,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    metadata_json TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS initiatives (
                    id TEXT PRIMARY KEY,
                    key_result_id TEXT NOT NULL REFERENCES key_results(id) ON DELETE CASCADE,
                    title TEXT NOT NULL,
                    is_done INTEGER NOT NULL,
                    due_date REAL,
                    sort_order INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS check_ins (
                    id TEXT PRIMARY KEY,
                    key_result_id TEXT NOT NULL REFERENCES key_results(id) ON DELETE CASCADE,
                    previous_value REAL NOT NULL,
                    new_value REAL NOT NULL,
                    confidence TEXT NOT NULL,
                    note TEXT NOT NULL,
                    created_at REAL NOT NULL
                );
                CREATE TABLE IF NOT EXISTS revision_events (
                    id TEXT PRIMARY KEY,
                    entity_type TEXT NOT NULL,
                    entity_id TEXT NOT NULL,
                    entity_title TEXT NOT NULL,
                    action TEXT NOT NULL,
                    reason_tag TEXT,
                    reason_note TEXT NOT NULL,
                    diffs_json TEXT NOT NULL,
                    created_at REAL NOT NULL
                );
                CREATE TABLE IF NOT EXISTS summaries (
                    id TEXT PRIMARY KEY,
                    cycle_id TEXT NOT NULL REFERENCES cycles(id) ON DELETE CASCADE,
                    title TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    range_start REAL NOT NULL,
                    range_end REAL NOT NULL,
                    content_markdown TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_objectives_cycle ON objectives(cycle_id);
                CREATE INDEX IF NOT EXISTS idx_krs_objective ON key_results(objective_id);
                CREATE INDEX IF NOT EXISTS idx_initiatives_kr ON initiatives(key_result_id);
                CREATE INDEX IF NOT EXISTS idx_checkins_kr ON check_ins(key_result_id);
                CREATE INDEX IF NOT EXISTS idx_revisions_entity ON revision_events(entity_id);
                CREATE INDEX IF NOT EXISTS idx_revisions_created ON revision_events(created_at);
                """)
            try withStatement("INSERT OR IGNORE INTO schema_meta(key, value) VALUES('schema_version', ?);") { stmt in
                bindText(stmt, 1, String(Self.currentSchemaVersion))
                try stepDone(stmt)
            }
        }
    }

    // MARK: - Low-level helpers

    private func exec(_ sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? lastErrorMessage()
            sqlite3_free(errMsg)
            throw TackStoreError.executeFailed(msg)
        }
    }

    private func lastErrorMessage() -> String {
        guard let db else { return "database closed" }
        return String(cString: sqlite3_errmsg(db))
    }

    private func inTransaction<T>(_ body: () throws -> T) throws -> T {
        try exec("BEGIN IMMEDIATE;")
        do {
            let result = try body()
            try exec("COMMIT;")
            return result
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    private func withStatement<T>(_ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw TackStoreError.prepareFailed("\(lastErrorMessage()) [\(sql)]")
        }
        defer { sqlite3_finalize(stmt) }
        return try body(stmt)
    }

    private func stepDone(_ stmt: OpaquePointer) throws {
        let rc = sqlite3_step(stmt)
        if rc != SQLITE_DONE {
            throw TackStoreError.executeFailed(lastErrorMessage())
        }
    }

    private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bindOptionalDouble(_ stmt: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value {
            sqlite3_bind_double(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func readText(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: ptr)
    }

    private func readOptionalText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return readText(stmt, index)
    }

    private func readUUID(_ stmt: OpaquePointer, _ index: Int32) -> UUID {
        UUID(uuidString: readText(stmt, index)) ?? UUID()
    }

    private func readOptionalUUID(_ stmt: OpaquePointer, _ index: Int32) -> UUID? {
        guard let raw = readOptionalText(stmt, index) else { return nil }
        return UUID(uuidString: raw)
    }

    private func readOptionalDate(_ stmt: OpaquePointer, _ index: Int32) -> Date? {
        if sqlite3_column_type(stmt, index) == SQLITE_NULL { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(stmt, index))
    }

    private func encodeJSON<T: Encodable>(_ value: T) -> String {
        (try? String(data: encoder.encode(value), encoding: .utf8)) ?? "{}"
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from raw: String, fallback: T) -> T {
        guard let data = raw.data(using: .utf8),
              let decoded = try? decoder.decode(T.self, from: data) else {
            return fallback
        }
        return decoded
    }

    private func querySingleInt(_ sql: String) throws -> Int? {
        try withStatement(sql) { stmt in
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return Int(sqlite3_column_int64(stmt, 0))
        }
    }

    // MARK: - Workspace Load

    public func loadWorkspace() throws -> WorkspaceData {
        try lock.withLock {
            try WorkspaceData(
                cycles: fetchCycles(),
                objectives: fetchObjectives(),
                keyResults: fetchKeyResults(),
                initiatives: fetchInitiatives(),
                checkIns: fetchCheckIns(),
                revisions: fetchRevisions(),
                summaries: fetchSummaries()
            )
        }
    }

    private func fetchCycles() throws -> [Cycle] {
        try withStatement("""
            SELECT id, title, start_date, end_date, status, scoring_mode, metadata_json
            FROM cycles ORDER BY start_date DESC, title ASC;
            """) { stmt in
            var result: [Cycle] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(Cycle(
                    id: readUUID(stmt, 0),
                    title: readText(stmt, 1),
                    startDate: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
                    endDate: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3)),
                    status: CycleStatus(rawValue: readText(stmt, 4)) ?? .active,
                    scoringMode: ScoringMode(rawValue: readText(stmt, 5)) ?? .percentage,
                    metadata: decodeJSON([String: JSONValue].self, from: readText(stmt, 6), fallback: [:])
                ))
            }
            return result
        }
    }

    private func fetchObjectives() throws -> [Objective] {
        try withStatement("""
            SELECT id, cycle_id, title, notes, weight, status, sort_order, carried_from_id, created_at, updated_at, metadata_json
            FROM objectives ORDER BY sort_order ASC, created_at ASC;
            """) { stmt in
            var result: [Objective] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(Objective(
                    id: readUUID(stmt, 0),
                    cycleId: readUUID(stmt, 1),
                    title: readText(stmt, 2),
                    notes: readText(stmt, 3),
                    weight: sqlite3_column_double(stmt, 4),
                    status: ObjectiveStatus(rawValue: readText(stmt, 5)) ?? .active,
                    sortOrder: Int(sqlite3_column_int64(stmt, 6)),
                    carriedFromId: readOptionalUUID(stmt, 7),
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 9)),
                    metadata: decodeJSON([String: JSONValue].self, from: readText(stmt, 10), fallback: [:])
                ))
            }
            return result
        }
    }

    private func fetchObjective(id: UUID) throws -> Objective? {
        try withStatement("""
            SELECT id, cycle_id, title, notes, weight, status, sort_order, carried_from_id, created_at, updated_at, metadata_json
            FROM objectives WHERE id = ?;
            """) { stmt in
            bindText(stmt, 1, id.uuidString)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return Objective(
                id: readUUID(stmt, 0),
                cycleId: readUUID(stmt, 1),
                title: readText(stmt, 2),
                notes: readText(stmt, 3),
                weight: sqlite3_column_double(stmt, 4),
                status: ObjectiveStatus(rawValue: readText(stmt, 5)) ?? .active,
                sortOrder: Int(sqlite3_column_int64(stmt, 6)),
                carriedFromId: readOptionalUUID(stmt, 7),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8)),
                updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 9)),
                metadata: decodeJSON([String: JSONValue].self, from: readText(stmt, 10), fallback: [:])
            )
        }
    }

    private func fetchKeyResults() throws -> [KeyResult] {
        try withStatement("""
            SELECT id, objective_id, title, metric_type, start_value, target_value, current_value, unit, weight,
                   confidence, status, carried_from_id, sort_order, created_at, updated_at, metadata_json
            FROM key_results ORDER BY sort_order ASC, created_at ASC;
            """) { stmt in
            var result: [KeyResult] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(readKeyResultRow(stmt))
            }
            return result
        }
    }

    private func fetchKeyResult(id: UUID) throws -> KeyResult? {
        try withStatement("""
            SELECT id, objective_id, title, metric_type, start_value, target_value, current_value, unit, weight,
                   confidence, status, carried_from_id, sort_order, created_at, updated_at, metadata_json
            FROM key_results WHERE id = ?;
            """) { stmt in
            bindText(stmt, 1, id.uuidString)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            return readKeyResultRow(stmt)
        }
    }

    private func readKeyResultRow(_ stmt: OpaquePointer) -> KeyResult {
        KeyResult(
            id: readUUID(stmt, 0),
            objectiveId: readUUID(stmt, 1),
            title: readText(stmt, 2),
            metricType: KRMetricType(rawValue: readText(stmt, 3)) ?? .percentage,
            startValue: sqlite3_column_double(stmt, 4),
            targetValue: sqlite3_column_double(stmt, 5),
            currentValue: sqlite3_column_double(stmt, 6),
            unit: readText(stmt, 7),
            weight: sqlite3_column_double(stmt, 8),
            confidence: ConfidenceLevel(rawValue: readText(stmt, 9)) ?? .onTrack,
            status: ObjectiveStatus(rawValue: readText(stmt, 10)) ?? .active,
            carriedFromId: readOptionalUUID(stmt, 11),
            sortOrder: Int(sqlite3_column_int64(stmt, 12)),
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 13)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 14)),
            metadata: decodeJSON([String: JSONValue].self, from: readText(stmt, 15), fallback: [:])
        )
    }

    private func fetchInitiatives() throws -> [Initiative] {
        try withStatement("""
            SELECT id, key_result_id, title, is_done, due_date, sort_order
            FROM initiatives ORDER BY sort_order ASC, id ASC;
            """) { stmt in
            var result: [Initiative] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(Initiative(
                    id: readUUID(stmt, 0),
                    keyResultId: readUUID(stmt, 1),
                    title: readText(stmt, 2),
                    isDone: sqlite3_column_int(stmt, 3) != 0,
                    dueDate: readOptionalDate(stmt, 4),
                    sortOrder: Int(sqlite3_column_int64(stmt, 5))
                ))
            }
            return result
        }
    }

    private func fetchInitiatives(keyResultId: UUID) throws -> [Initiative] {
        try withStatement("""
            SELECT id, key_result_id, title, is_done, due_date, sort_order
            FROM initiatives WHERE key_result_id = ? ORDER BY sort_order ASC, id ASC;
            """) { stmt in
            bindText(stmt, 1, keyResultId.uuidString)
            var result: [Initiative] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(Initiative(
                    id: readUUID(stmt, 0),
                    keyResultId: readUUID(stmt, 1),
                    title: readText(stmt, 2),
                    isDone: sqlite3_column_int(stmt, 3) != 0,
                    dueDate: readOptionalDate(stmt, 4),
                    sortOrder: Int(sqlite3_column_int64(stmt, 5))
                ))
            }
            return result
        }
    }

    private func fetchCheckIns() throws -> [CheckIn] {
        try withStatement("""
            SELECT id, key_result_id, previous_value, new_value, confidence, note, created_at
            FROM check_ins ORDER BY created_at DESC;
            """) { stmt in
            var result: [CheckIn] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(CheckIn(
                    id: readUUID(stmt, 0),
                    keyResultId: readUUID(stmt, 1),
                    previousValue: sqlite3_column_double(stmt, 2),
                    newValue: sqlite3_column_double(stmt, 3),
                    confidence: ConfidenceLevel(rawValue: readText(stmt, 4)) ?? .onTrack,
                    note: readText(stmt, 5),
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6))
                ))
            }
            return result
        }
    }

    private func fetchRevisions() throws -> [RevisionEvent] {
        try withStatement("""
            SELECT id, entity_type, entity_id, entity_title, action, reason_tag, reason_note, diffs_json, created_at
            FROM revision_events ORDER BY created_at DESC;
            """) { stmt in
            var result: [RevisionEvent] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(RevisionEvent(
                    id: readUUID(stmt, 0),
                    entityType: RevisionEntityType(rawValue: readText(stmt, 1)) ?? .kr,
                    entityId: readUUID(stmt, 2),
                    entityTitle: readText(stmt, 3),
                    action: RevisionAction(rawValue: readText(stmt, 4)) ?? .edited,
                    reasonTag: readOptionalText(stmt, 5).flatMap(RevisionReasonTag.init(rawValue:)),
                    reasonNote: readText(stmt, 6),
                    diffs: decodeJSON([FieldDiff].self, from: readText(stmt, 7), fallback: []),
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8))
                ))
            }
            return result
        }
    }

    private func fetchSummaries() throws -> [SummaryDoc] {
        try withStatement("""
            SELECT id, cycle_id, title, kind, range_start, range_end, content_markdown, created_at, updated_at
            FROM summaries ORDER BY updated_at DESC;
            """) { stmt in
            var result: [SummaryDoc] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(SummaryDoc(
                    id: readUUID(stmt, 0),
                    cycleId: readUUID(stmt, 1),
                    title: readText(stmt, 2),
                    kind: SummaryKind(rawValue: readText(stmt, 3)) ?? .weekly,
                    rangeStart: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4)),
                    rangeEnd: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5)),
                    contentMarkdown: readText(stmt, 6),
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7)),
                    updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8))
                ))
            }
            return result
        }
    }

    // MARK: - Internal insert helpers

    private func insertRevision(_ event: RevisionEvent) throws {
        try withStatement("""
            INSERT INTO revision_events(id, entity_type, entity_id, entity_title, action, reason_tag, reason_note, diffs_json, created_at)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?);
            """) { stmt in
            bindText(stmt, 1, event.id.uuidString)
            bindText(stmt, 2, event.entityType.rawValue)
            bindText(stmt, 3, event.entityId.uuidString)
            bindText(stmt, 4, event.entityTitle)
            bindText(stmt, 5, event.action.rawValue)
            bindOptionalText(stmt, 6, event.reasonTag?.rawValue)
            bindText(stmt, 7, event.reasonNote)
            bindText(stmt, 8, encodeJSON(event.diffs))
            sqlite3_bind_double(stmt, 9, event.createdAt.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    private func insertCycleRow(_ c: Cycle) throws {
        try withStatement("""
            INSERT INTO cycles(id, title, start_date, end_date, status, scoring_mode, metadata_json)
            VALUES(?, ?, ?, ?, ?, ?, ?);
            """) { stmt in
            bindText(stmt, 1, c.id.uuidString)
            bindText(stmt, 2, c.title)
            sqlite3_bind_double(stmt, 3, c.startDate.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 4, c.endDate.timeIntervalSince1970)
            bindText(stmt, 5, c.status.rawValue)
            bindText(stmt, 6, c.scoringMode.rawValue)
            bindText(stmt, 7, encodeJSON(c.metadata))
            try stepDone(stmt)
        }
    }

    private func insertObjectiveRow(_ o: Objective) throws {
        try withStatement("""
            INSERT INTO objectives(id, cycle_id, title, notes, weight, status, sort_order, carried_from_id, created_at, updated_at, metadata_json)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """) { stmt in
            bindText(stmt, 1, o.id.uuidString)
            bindText(stmt, 2, o.cycleId.uuidString)
            bindText(stmt, 3, o.title)
            bindText(stmt, 4, o.notes)
            sqlite3_bind_double(stmt, 5, o.weight)
            bindText(stmt, 6, o.status.rawValue)
            sqlite3_bind_int64(stmt, 7, Int64(o.sortOrder))
            bindOptionalText(stmt, 8, o.carriedFromId?.uuidString)
            sqlite3_bind_double(stmt, 9, o.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 10, o.updatedAt.timeIntervalSince1970)
            bindText(stmt, 11, encodeJSON(o.metadata))
            try stepDone(stmt)
        }
    }

    private func insertKeyResultRow(_ kr: KeyResult) throws {
        try withStatement("""
            INSERT INTO key_results(id, objective_id, title, metric_type, start_value, target_value, current_value, unit,
                                    weight, confidence, status, carried_from_id, sort_order, created_at, updated_at, metadata_json)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """) { stmt in
            bindText(stmt, 1, kr.id.uuidString)
            bindText(stmt, 2, kr.objectiveId.uuidString)
            bindText(stmt, 3, kr.title)
            bindText(stmt, 4, kr.metricType.rawValue)
            sqlite3_bind_double(stmt, 5, kr.startValue)
            sqlite3_bind_double(stmt, 6, kr.targetValue)
            sqlite3_bind_double(stmt, 7, kr.currentValue)
            bindText(stmt, 8, kr.unit)
            sqlite3_bind_double(stmt, 9, kr.weight)
            bindText(stmt, 10, kr.confidence.rawValue)
            bindText(stmt, 11, kr.status.rawValue)
            bindOptionalText(stmt, 12, kr.carriedFromId?.uuidString)
            sqlite3_bind_int64(stmt, 13, Int64(kr.sortOrder))
            sqlite3_bind_double(stmt, 14, kr.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 15, kr.updatedAt.timeIntervalSince1970)
            bindText(stmt, 16, encodeJSON(kr.metadata))
            try stepDone(stmt)
        }
    }

    private func insertInitiativeRow(_ item: Initiative) throws {
        try withStatement("""
            INSERT INTO initiatives(id, key_result_id, title, is_done, due_date, sort_order)
            VALUES(?, ?, ?, ?, ?, ?);
            """) { stmt in
            bindText(stmt, 1, item.id.uuidString)
            bindText(stmt, 2, item.keyResultId.uuidString)
            bindText(stmt, 3, item.title)
            sqlite3_bind_int(stmt, 4, item.isDone ? 1 : 0)
            bindOptionalDouble(stmt, 5, item.dueDate?.timeIntervalSince1970)
            sqlite3_bind_int64(stmt, 6, Int64(item.sortOrder))
            try stepDone(stmt)
        }
    }

    private func insertCheckInRow(_ c: CheckIn) throws {
        try withStatement("""
            INSERT INTO check_ins(id, key_result_id, previous_value, new_value, confidence, note, created_at)
            VALUES(?, ?, ?, ?, ?, ?, ?);
            """) { stmt in
            bindText(stmt, 1, c.id.uuidString)
            bindText(stmt, 2, c.keyResultId.uuidString)
            sqlite3_bind_double(stmt, 3, c.previousValue)
            sqlite3_bind_double(stmt, 4, c.newValue)
            bindText(stmt, 5, c.confidence.rawValue)
            bindText(stmt, 6, c.note)
            sqlite3_bind_double(stmt, 7, c.createdAt.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    private func insertSummaryRow(_ s: SummaryDoc) throws {
        try withStatement("""
            INSERT OR REPLACE INTO summaries(id, cycle_id, title, kind, range_start, range_end, content_markdown, created_at, updated_at)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?);
            """) { stmt in
            bindText(stmt, 1, s.id.uuidString)
            bindText(stmt, 2, s.cycleId.uuidString)
            bindText(stmt, 3, s.title)
            bindText(stmt, 4, s.kind.rawValue)
            sqlite3_bind_double(stmt, 5, s.rangeStart.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 6, s.rangeEnd.timeIntervalSince1970)
            bindText(stmt, 7, s.contentMarkdown)
            sqlite3_bind_double(stmt, 8, s.createdAt.timeIntervalSince1970)
            sqlite3_bind_double(stmt, 9, s.updatedAt.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    // MARK: - Cycles

    public func createCycle(_ cycle: Cycle) throws {
        try lock.withLock {
            try inTransaction {
                try insertCycleRow(cycle)
            }
        }
    }

    public func updateCycle(_ cycle: Cycle) throws {
        try lock.withLock {
            try withStatement("""
                UPDATE cycles SET title = ?, start_date = ?, end_date = ?, status = ?, scoring_mode = ?, metadata_json = ?
                WHERE id = ?;
                """) { stmt in
                bindText(stmt, 1, cycle.title)
                sqlite3_bind_double(stmt, 2, cycle.startDate.timeIntervalSince1970)
                sqlite3_bind_double(stmt, 3, cycle.endDate.timeIntervalSince1970)
                bindText(stmt, 4, cycle.status.rawValue)
                bindText(stmt, 5, cycle.scoringMode.rawValue)
                bindText(stmt, 6, encodeJSON(cycle.metadata))
                bindText(stmt, 7, cycle.id.uuidString)
                try stepDone(stmt)
            }
        }
    }

    public func deleteCycle(id: UUID) throws {
        try lock.withLock {
            try withStatement("DELETE FROM cycles WHERE id = ?;") { stmt in
                bindText(stmt, 1, id.uuidString)
                try stepDone(stmt)
            }
        }
    }

    // MARK: - Objectives

    public func createObjective(_ objective: Objective, recordRevision: Bool = true) throws {
        try lock.withLock {
            try inTransaction {
                try insertObjectiveRow(objective)
                if recordRevision {
                    try insertRevision(RevisionEvent(
                        entityType: .objective,
                        entityId: objective.id,
                        entityTitle: objective.title,
                        action: objective.carriedFromId != nil ? .carriedOver : .created,
                        reasonTag: nil,
                        reasonNote: objective.carriedFromId != nil ? "从历史周期顺延" : "新建目标",
                        diffs: [],
                        createdAt: objective.createdAt
                    ))
                }
            }
        }
    }

    @discardableResult
    public func reviseObjective(
        _ updated: Objective,
        reasonTag: RevisionReasonTag?,
        reasonNote: String,
        at date: Date = Date()
    ) throws -> RevisionEvent? {
        try lock.withLock {
            try inTransaction {
                guard let old = try fetchObjective(id: updated.id) else {
                    throw TackStoreError.notFound("Objective \(updated.id)")
                }
                var diffs: [FieldDiff] = []
                if old.title != updated.title {
                    diffs.append(FieldDiff(field: "标题", before: old.title, after: updated.title))
                }
                if old.notes != updated.notes {
                    diffs.append(FieldDiff(field: "说明", before: old.notes, after: updated.notes))
                }
                if abs(old.weight - updated.weight) > 0.0001 {
                    diffs.append(FieldDiff(field: "权重", before: formatNum(old.weight), after: formatNum(updated.weight)))
                }
                if old.status != updated.status {
                    diffs.append(FieldDiff(field: "状态", before: old.status.displayName, after: updated.status.displayName))
                }

                let saved = Objective(
                    id: updated.id,
                    cycleId: updated.cycleId,
                    title: updated.title,
                    notes: updated.notes,
                    weight: updated.weight,
                    status: updated.status,
                    sortOrder: updated.sortOrder,
                    carriedFromId: updated.carriedFromId,
                    createdAt: old.createdAt,
                    updatedAt: date,
                    metadata: updated.metadata
                )

                try withStatement("""
                    UPDATE objectives
                    SET title = ?, notes = ?, weight = ?, status = ?, sort_order = ?, updated_at = ?, metadata_json = ?
                    WHERE id = ?;
                    """) { stmt in
                    bindText(stmt, 1, saved.title)
                    bindText(stmt, 2, saved.notes)
                    sqlite3_bind_double(stmt, 3, saved.weight)
                    bindText(stmt, 4, saved.status.rawValue)
                    sqlite3_bind_int64(stmt, 5, Int64(saved.sortOrder))
                    sqlite3_bind_double(stmt, 6, saved.updatedAt.timeIntervalSince1970)
                    bindText(stmt, 7, encodeJSON(saved.metadata))
                    bindText(stmt, 8, saved.id.uuidString)
                    try stepDone(stmt)
                }

                guard !diffs.isEmpty || !reasonNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || reasonTag != nil else {
                    return nil
                }

                let action: RevisionAction
                if old.status != saved.status && saved.status == .dropped {
                    action = .dropped
                } else if old.status != saved.status {
                    action = .statusChanged
                } else {
                    action = .edited
                }

                let event = RevisionEvent(
                    entityType: .objective,
                    entityId: saved.id,
                    entityTitle: saved.title,
                    action: action,
                    reasonTag: reasonTag,
                    reasonNote: reasonNote.trimmingCharacters(in: .whitespacesAndNewlines),
                    diffs: diffs,
                    createdAt: date
                )
                try insertRevision(event)
                return event
            }
        }
    }

    public func deleteObjective(id: UUID) throws {
        try lock.withLock {
            try withStatement("DELETE FROM objectives WHERE id = ?;") { stmt in
                bindText(stmt, 1, id.uuidString)
                try stepDone(stmt)
            }
        }
    }

    // MARK: - Key Results

    public func createKeyResult(_ kr: KeyResult, recordRevision: Bool = true) throws {
        try lock.withLock {
            try inTransaction {
                try insertKeyResultRow(kr)
                if recordRevision {
                    try insertRevision(RevisionEvent(
                        entityType: .kr,
                        entityId: kr.id,
                        entityTitle: kr.title,
                        action: kr.carriedFromId != nil ? .carriedOver : .created,
                        reasonTag: nil,
                        reasonNote: kr.carriedFromId != nil ? "从历史周期顺延" : "新建关键结果",
                        diffs: [],
                        createdAt: kr.createdAt
                    ))
                }
            }
        }
    }

    @discardableResult
    public func reviseKeyResult(
        _ updated: KeyResult,
        reasonTag: RevisionReasonTag?,
        reasonNote: String,
        at date: Date = Date()
    ) throws -> RevisionEvent? {
        try lock.withLock {
            try inTransaction {
                guard let old = try fetchKeyResult(id: updated.id) else {
                    throw TackStoreError.notFound("KeyResult \(updated.id)")
                }
                var diffs: [FieldDiff] = []
                if old.title != updated.title {
                    diffs.append(FieldDiff(field: "标题", before: old.title, after: updated.title))
                }
                if old.metricType != updated.metricType {
                    diffs.append(FieldDiff(field: "度量类型", before: old.metricType.displayName, after: updated.metricType.displayName))
                }
                if abs(old.startValue - updated.startValue) > 0.0001 {
                    diffs.append(FieldDiff(field: "起始值", before: formatNum(old.startValue) + old.unit, after: formatNum(updated.startValue) + updated.unit))
                }
                if abs(old.targetValue - updated.targetValue) > 0.0001 {
                    diffs.append(FieldDiff(field: "目标值", before: formatNum(old.targetValue) + old.unit, after: formatNum(updated.targetValue) + updated.unit))
                }
                if old.unit != updated.unit {
                    diffs.append(FieldDiff(field: "单位", before: old.unit, after: updated.unit))
                }
                if abs(old.weight - updated.weight) > 0.0001 {
                    diffs.append(FieldDiff(field: "权重", before: formatNum(old.weight), after: formatNum(updated.weight)))
                }
                if old.status != updated.status {
                    diffs.append(FieldDiff(field: "状态", before: old.status.displayName, after: updated.status.displayName))
                }

                let saved = KeyResult(
                    id: updated.id,
                    objectiveId: updated.objectiveId,
                    title: updated.title,
                    metricType: updated.metricType,
                    startValue: updated.startValue,
                    targetValue: updated.targetValue,
                    currentValue: old.currentValue,
                    unit: updated.unit,
                    weight: updated.weight,
                    confidence: old.confidence,
                    status: updated.status,
                    carriedFromId: updated.carriedFromId,
                    sortOrder: updated.sortOrder,
                    createdAt: old.createdAt,
                    updatedAt: date,
                    metadata: updated.metadata
                )

                try withStatement("""
                    UPDATE key_results
                    SET objective_id = ?, title = ?, metric_type = ?, start_value = ?, target_value = ?, current_value = ?,
                        unit = ?, weight = ?, confidence = ?, status = ?, sort_order = ?, updated_at = ?, metadata_json = ?
                    WHERE id = ?;
                    """) { stmt in
                    bindText(stmt, 1, saved.objectiveId.uuidString)
                    bindText(stmt, 2, saved.title)
                    bindText(stmt, 3, saved.metricType.rawValue)
                    sqlite3_bind_double(stmt, 4, saved.startValue)
                    sqlite3_bind_double(stmt, 5, saved.targetValue)
                    sqlite3_bind_double(stmt, 6, saved.currentValue)
                    bindText(stmt, 7, saved.unit)
                    sqlite3_bind_double(stmt, 8, saved.weight)
                    bindText(stmt, 9, saved.confidence.rawValue)
                    bindText(stmt, 10, saved.status.rawValue)
                    sqlite3_bind_int64(stmt, 11, Int64(saved.sortOrder))
                    sqlite3_bind_double(stmt, 12, saved.updatedAt.timeIntervalSince1970)
                    bindText(stmt, 13, encodeJSON(saved.metadata))
                    bindText(stmt, 14, saved.id.uuidString)
                    try stepDone(stmt)
                }

                let trimmedNote = reasonNote.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !diffs.isEmpty || !trimmedNote.isEmpty || reasonTag != nil else {
                    return nil
                }

                let action: RevisionAction
                if old.status != saved.status && saved.status == .dropped {
                    action = .dropped
                } else if old.status != saved.status {
                    action = .statusChanged
                } else if abs(old.targetValue - saved.targetValue) > 0.0001 || abs(old.startValue - saved.startValue) > 0.0001 {
                    action = .retargeted
                } else {
                    action = .edited
                }

                let event = RevisionEvent(
                    entityType: .kr,
                    entityId: saved.id,
                    entityTitle: saved.title,
                    action: action,
                    reasonTag: reasonTag,
                    reasonNote: trimmedNote,
                    diffs: diffs,
                    createdAt: date
                )
                try insertRevision(event)
                return event
            }
        }
    }

    @discardableResult
    public func carryOverKeyResult(
        krId: UUID,
        targetObjectiveId: UUID,
        reasonNote: String = "顺延至下一周期",
        at date: Date = Date()
    ) throws -> KeyResult {
        try lock.withLock {
            try inTransaction {
                guard let old = try fetchKeyResult(id: krId) else {
                    throw TackStoreError.notFound("KeyResult \(krId)")
                }
                let cloned = KeyResult(
                    id: UUID(),
                    objectiveId: targetObjectiveId,
                    title: old.title,
                    metricType: old.metricType,
                    startValue: old.startValue,
                    targetValue: old.targetValue,
                    currentValue: old.currentValue,
                    unit: old.unit,
                    weight: old.weight,
                    confidence: old.confidence,
                    status: .active,
                    carriedFromId: old.id,
                    sortOrder: old.sortOrder,
                    createdAt: date,
                    updatedAt: date,
                    metadata: old.metadata
                )
                try insertKeyResultRow(cloned)
                try insertRevision(RevisionEvent(
                    entityType: .kr,
                    entityId: old.id,
                    entityTitle: old.title,
                    action: .carriedOver,
                    reasonTag: .targetCalibrated,
                    reasonNote: reasonNote,
                    diffs: [FieldDiff(field: "流向", before: "当前周期", after: "已顺延新条目")],
                    createdAt: date
                ))
                try insertRevision(RevisionEvent(
                    entityType: .kr,
                    entityId: cloned.id,
                    entityTitle: cloned.title,
                    action: .carriedOver,
                    reasonTag: .targetCalibrated,
                    reasonNote: "由历史 KR 顺延创建",
                    diffs: [],
                    createdAt: date
                ))
                return cloned
            }
        }
    }

    public func deleteKeyResult(id: UUID) throws {
        try lock.withLock {
            try withStatement("DELETE FROM key_results WHERE id = ?;") { stmt in
                bindText(stmt, 1, id.uuidString)
                try stepDone(stmt)
            }
        }
    }

    // MARK: - Initiatives

    public func addInitiative(_ initiative: Initiative) throws {
        try lock.withLock {
            try inTransaction {
                try insertInitiativeRow(initiative)
                try syncMilestoneValueLocked(keyResultId: initiative.keyResultId)
            }
        }
    }

    public func toggleInitiative(id: UUID) throws {
        try lock.withLock {
            try inTransaction {
                var krId: UUID?
                var currentDone = false
                try withStatement("SELECT key_result_id, is_done FROM initiatives WHERE id = ?;") { stmt in
                    bindText(stmt, 1, id.uuidString)
                    guard sqlite3_step(stmt) == SQLITE_ROW else { return }
                    krId = readUUID(stmt, 0)
                    currentDone = sqlite3_column_int(stmt, 1) != 0
                }
                guard let krId else { throw TackStoreError.notFound("Initiative \(id)") }
                try withStatement("UPDATE initiatives SET is_done = ? WHERE id = ?;") { stmt in
                    sqlite3_bind_int(stmt, 1, currentDone ? 0 : 1)
                    bindText(stmt, 2, id.uuidString)
                    try stepDone(stmt)
                }
                try syncMilestoneValueLocked(keyResultId: krId)
            }
        }
    }

    public func deleteInitiative(id: UUID) throws {
        try lock.withLock {
            try inTransaction {
                var krId: UUID?
                try withStatement("SELECT key_result_id FROM initiatives WHERE id = ?;") { stmt in
                    bindText(stmt, 1, id.uuidString)
                    if sqlite3_step(stmt) == SQLITE_ROW {
                        krId = readUUID(stmt, 0)
                    }
                }
                try withStatement("DELETE FROM initiatives WHERE id = ?;") { stmt in
                    bindText(stmt, 1, id.uuidString)
                    try stepDone(stmt)
                }
                if let krId {
                    try syncMilestoneValueLocked(keyResultId: krId)
                }
            }
        }
    }

    private func syncMilestoneValueLocked(keyResultId: UUID) throws {
        guard let kr = try fetchKeyResult(id: keyResultId), kr.metricType == .milestone else { return }
        let items = try fetchInitiatives(keyResultId: keyResultId)
        guard !items.isEmpty else { return }
        let doneCount = items.filter(\.isDone).count
        let pct = ((Double(doneCount) / Double(items.count)) * 100.0).rounded()
        try withStatement("UPDATE key_results SET current_value = ?, updated_at = ? WHERE id = ?;") { stmt in
            sqlite3_bind_double(stmt, 1, pct)
            sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
            bindText(stmt, 3, keyResultId.uuidString)
            try stepDone(stmt)
        }
    }

    // MARK: - Check-ins

    @discardableResult
    public func recordCheckIn(
        krId: UUID,
        newValue: Double,
        confidence: ConfidenceLevel,
        note: String,
        at date: Date = Date()
    ) throws -> CheckIn {
        try lock.withLock {
            try inTransaction {
                guard let kr = try fetchKeyResult(id: krId) else {
                    throw TackStoreError.notFound("KeyResult \(krId)")
                }
                let checkIn = CheckIn(
                    id: UUID(),
                    keyResultId: krId,
                    previousValue: kr.currentValue,
                    newValue: newValue,
                    confidence: confidence,
                    note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                    createdAt: date
                )
                try insertCheckInRow(checkIn)
                try withStatement("""
                    UPDATE key_results SET current_value = ?, confidence = ?, updated_at = ? WHERE id = ?;
                    """) { stmt in
                    sqlite3_bind_double(stmt, 1, newValue)
                    bindText(stmt, 2, confidence.rawValue)
                    sqlite3_bind_double(stmt, 3, date.timeIntervalSince1970)
                    bindText(stmt, 4, krId.uuidString)
                    try stepDone(stmt)
                }
                return checkIn
            }
        }
    }

    // MARK: - Summaries

    public func saveSummary(_ summary: SummaryDoc) throws {
        try lock.withLock {
            try insertSummaryRow(summary)
        }
    }

    public func deleteSummary(id: UUID) throws {
        try lock.withLock {
            try withStatement("DELETE FROM summaries WHERE id = ?;") { stmt in
                bindText(stmt, 1, id.uuidString)
                try stepDone(stmt)
            }
        }
    }

    // MARK: - Import / Export

    public func exportJSONData() throws -> Data {
        let data = try loadWorkspace()
        let archive = ExportArchive(schemaVersion: Self.currentSchemaVersion, exportedAt: Date(), data: data)
        let pretty = JSONEncoder()
        pretty.outputFormatting = [.prettyPrinted, .sortedKeys]
        pretty.dateEncodingStrategy = .iso8601
        return try pretty.encode(archive)
    }

    public func importJSONData(_ raw: Data, replaceExisting: Bool = false) throws {
        let archive: ExportArchive
        do {
            archive = try decoder.decode(ExportArchive.self, from: raw)
        } catch {
            throw TackStoreError.invalidData(error.localizedDescription)
        }
        try lock.withLock {
            try inTransaction {
                if replaceExisting {
                    try exec("DELETE FROM summaries;")
                    try exec("DELETE FROM revision_events;")
                    try exec("DELETE FROM check_ins;")
                    try exec("DELETE FROM initiatives;")
                    try exec("DELETE FROM key_results;")
                    try exec("DELETE FROM objectives;")
                    try exec("DELETE FROM cycles;")
                }
                for c in archive.data.cycles {
                    try? insertCycleRow(c)
                }
                for o in archive.data.objectives {
                    try? insertObjectiveRow(o)
                }
                for kr in archive.data.keyResults {
                    try? insertKeyResultRow(kr)
                }
                for item in archive.data.initiatives {
                    try? insertInitiativeRow(item)
                }
                for ch in archive.data.checkIns {
                    try? insertCheckInRow(ch)
                }
                for rev in archive.data.revisions {
                    try? insertRevision(rev)
                }
                for s in archive.data.summaries {
                    try? insertSummaryRow(s)
                }
            }
        }
    }

    public func exportCSV(cycleId: UUID? = nil) throws -> String {
        let data = try loadWorkspace()
        let targetCycles = cycleId.map { id in data.cycles.filter { $0.id == id } } ?? data.cycles
        var lines: [String] = ["周期,目标,目标状态,关键结果,度量类型,起始值,当前值,目标值,单位,进度%,信心,KR状态"]
        let objectivesByCycle = Dictionary(grouping: data.objectives, by: \.cycleId)
        let krsByObjective = Dictionary(grouping: data.keyResults, by: \.objectiveId)
        let initByKR = Dictionary(grouping: data.initiatives, by: \.keyResultId)

        for cycle in targetCycles {
            for obj in objectivesByCycle[cycle.id] ?? [] {
                for kr in krsByObjective[obj.id] ?? [] {
                    let pct = ProgressCalculator.krProgress(kr, initiatives: initByKR[kr.id] ?? []) * 100
                    let row = [
                        cycle.title,
                        obj.title,
                        obj.status.displayName,
                        kr.title,
                        kr.metricType.displayName,
                        formatNum(kr.startValue),
                        formatNum(kr.currentValue),
                        formatNum(kr.targetValue),
                        kr.unit,
                        String(format: "%.1f", pct),
                        kr.confidence.displayName,
                        kr.status.displayName,
                    ].map(escapeCSV).joined(separator: ",")
                    lines.append(row)
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private func escapeCSV(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    private func formatNum(_ v: Double) -> String {
        if v.rounded() == v {
            return String(Int(v))
        }
        return String(format: "%.1f", v)
    }
}
