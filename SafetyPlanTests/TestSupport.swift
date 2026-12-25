import Foundation
import Testing
@testable import SafetyPlan

/// `shared/fixtures/`, which the Android tests read too.
nonisolated enum Fixtures {
    private final class Marker {}

    static let folder = Bundle(for: Marker.self).resourceURL!.appending(path: "fixtures")

    static func data(_ path: String) throws -> Data { try Data(contentsOf: folder.appending(path: path)) }

    static func decode<T: Decodable>(_ type: T.Type, _ path: String) throws -> T {
        try JSONDecoder().decode(T.self, from: data(path))
    }
}

/// A folder and settings of its own for each test, removed afterwards.
final class Sandbox {
    let url = URL.temporaryDirectory.appending(path: "Test-\(UUID().uuidString)")
    let defaults: UserDefaults
    private let suite = "Test-\(UUID().uuidString)"

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        try? FileManager.default.removeItem(at: url)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    var plan: URL { url.appending(path: "Plan") }
    var documents: URL { url.appending(path: "Documents") }
    var database: URL { documents.appending(path: "default.realm") }
    var temporary: URL { url.appending(path: "tmp") }

    /// A store as it is after a new launch.
    func store(_ file: SafeFile = SafeFile(), load: Bool = true) -> PlanStore {
        let store = PlanStore(folder: PlanFolder(url: plan, file: file))
        if load { store.load() }
        return store
    }

    func files(in folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
}

/// A disk that can be full. Writes nothing, or half a temporary file first, as when the app is killed.
nonisolated final class FakeDisk: @unchecked Sendable {
    private let lock = NSLock()
    private var _isFull = false
    /// Counts writes. The disk fills up when it reaches zero.
    private var _writesLeft: Int?

    var isFull: Bool {
        get { lock.withLock { _isFull } }
        set { lock.withLock { _isFull = newValue } }
    }

    func fail(after writes: Int?) { lock.withLock { _writesLeft = writes } }

    var file: SafeFile {
        SafeFile { data, url in
            let fails = self.lock.withLock {
                if let left = self._writesLeft {
                    self._writesLeft = max(0, left - 1)
                    if left == 0 { return true }
                }
                return self._isFull
            }
            if fails {
                let half = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).half")
                try? data.prefix(data.count / 2).write(to: half)
                throw CocoaError(.fileWriteOutOfSpace)
            }
            try SafeFile.writeToDisk(data, to: url)
        }
    }
}

nonisolated struct Words: Hashable, CustomStringConvertible {
    var section: PlanSection
    var text: String
    var phone: String?

    init(_ section: PlanSection, _ text: String, _ phone: String? = nil) { (self.section, self.text, self.phone) = (section, text, phone) }

    var description: String { "\(section.rawValue): \(text)\(phone.map { " | " + $0 } ?? "")" }
}

extension Plan {
    nonisolated var words: [Words] { items.map { Words($0.section, $0.text, $0.phone) } }
}
