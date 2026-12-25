import Foundation

/// The files behind a plan, in `Application Support/SafetyPlan/`:
/// - `plan.json`, the plan
/// - `plan.backup.json`, the plan as it was before the last save
/// - `replaced-….json`, plans that were replaced by an import and can be brought back
/// - `damaged-….json`, files that could not be read, kept untouched
nonisolated struct PlanFolder: Sendable {
    enum Loaded: Sendable, Equatable {
        /// There has never been a plan here.
        case nothing
        case plan(Plan)
        /// The plan file was damaged or gone, and the backup was used.
        case backup(Plan)
        /// Damaged files, and nothing readable.
        case lost
        /// There are files, but they can't be opened right now. Nothing may be written.
        case notNow
    }

    let url: URL
    var file = SafeFile()

    static let standardURL = URL.applicationSupportDirectory.appending(path: "SafetyPlan")

    var planURL: URL { url.appending(path: "plan.json") }
    var backupURL: URL { url.appending(path: "plan.backup.json") }

    func load() -> Loaded {
        var damaged = !files(starting: "damaged-").isEmpty
        switch read(planURL) {
        case .plan(let plan): return .plan(plan)
        case .notNow: return .notNow
        case .missing: break
        case .damaged:
            guard setAside(planURL) else { return .notNow }
            damaged = true
        }
        switch read(backupURL) {
        case .plan(let plan):
            // If this fails the backup is still there, and the next launch does the same again.
            if let data = try? PlanFile.encode(plan) { try? file.write(data, planURL) }
            return .backup(plan)
        case .notNow: return .notNow
        case .missing: return damaged ? .lost : .nothing
        case .damaged: return setAside(backupURL) ? .lost : .notNow
        }
    }

    /// Saves the plan and keeps the one it replaces as the backup.
    func save(_ plan: Plan) throws {
        let data = try PlanFile.encode(plan)
        switch read(planURL) {
        case .plan:
            // Without a backup the save still goes ahead: the new words matter more.
            if case .data(let old) = SafeFile.read(planURL), old != data { backUp(old) }
        case .damaged: guard setAside(planURL) else { throw CocoaError(.fileWriteUnknown) }
        case .notNow: throw CocoaError(.fileReadNoPermission)
        case .missing: break
        }
        try file.write(data, planURL)
    }

    /// Makes the backup the same as the plan. If it can't, the plan itself is still there.
    func backUpNow() {
        if case .data(let data) = SafeFile.read(planURL), (try? PlanFile.decode(data)) != nil { backUp(data) }
    }

    /// A damaged backup is kept, and never written over.
    private func backUp(_ data: Data) {
        if case .damaged = read(backupURL), !setAside(backupURL) { return }
        try? file.write(data, backupURL)
    }

    private enum Read { case plan(Plan), missing, damaged, notNow }

    private func read(_ url: URL) -> Read {
        switch SafeFile.read(url) {
        case .missing: .missing
        case .unreadable: .notNow
        case .data(let data): (try? PlanFile.decode(data)).map(Read.plan) ?? .damaged
        }
    }

    private func setAside(_ damaged: URL) -> Bool {
        (try? SafeFile.move(damaged, to: url.appending(path: "damaged-\(stamp()).json"))) != nil
    }

    // MARK: Replaced plans

    struct Replaced: Sendable, Equatable, Identifiable {
        var url: URL
        var plan: Plan
        /// When it was replaced.
        var date: Date

        var id: URL { url }
    }

    /// Keeps a plan that is about to be replaced.
    @discardableResult
    func keepReplaced(_ plan: Plan) throws -> URL {
        let copy = url.appending(path: "replaced-\(stamp()).json")
        try file.write(PlanFile.encode(plan), copy)
        return copy
    }

    /// The plans that were replaced, newest first.
    func replaced() -> [Replaced] {
        files(starting: "replaced-").reversed().compactMap { name in
            let file = url.appending(path: name)
            guard case .plan(let plan) = read(file) else { return nil }
            let microseconds = name.split(separator: "-").dropFirst().first.flatMap { Double($0) }
            return Replaced(url: file, plan: plan, date: microseconds.map { Date(timeIntervalSince1970: $0 / 1_000_000) } ?? plan.updated ?? .now)
        }
    }

    private func files(starting prefix: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter { $0.hasPrefix(prefix) }.sorted()
    }

    /// Sorts by time, and never repeats.
    private func stamp() -> String {
        // Two plans can be put away in the same millisecond.
        let microseconds = Int((Date().timeIntervalSince1970 * 1_000_000).rounded())
        return "\(microseconds)-\(UUID().uuidString.prefix(4))"
    }
}
