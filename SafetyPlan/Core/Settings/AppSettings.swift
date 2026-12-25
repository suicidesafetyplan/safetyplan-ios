import Foundation
import Observation

/// Small choices that are not part of the plan and are never exported. Every key starts with "sp2.", so the
/// old app's keys are never touched.
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    @ObservationIgnored private var isReading = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reload()
    }

    /// Reads everything again, for when the phone was still locked at launch. Writes nothing.
    func reload() {
        isReading = true
        defer { isReading = false }
        country = defaults.string(forKey: Key.country)
        askedCountries = Set(defaults.stringArray(forKey: Key.askedCountries) ?? [])
        lastLinesCheck = defaults.object(forKey: Key.lastLinesCheck) as? Date
        setup = defaults.string(forKey: Key.setup).flatMap(Setup.init(stored:)) ?? .notStarted
        setupRowRemoved = defaults.bool(forKey: Key.setupRowRemoved)
    }

    private func save(_ value: Any?, _ key: String) { if !isReading { defaults.set(value, forKey: key) } }

    private enum Key {
        static let country = "sp2.country"
        static let askedCountries = "sp2.askedCountries"
        static let lastLinesCheck = "sp2.lastLinesCheck"
        static let setup = "sp2.setup"
        static let setupRowRemoved = "sp2.setupRowRemoved"
    }

    /// The country the person picked, or nil to follow the phone. Change it with `CrisisModel.choose`.
    var country: String? { didSet { save(country, Key.country) } }

    /// Countries we already asked "Are you in …?" about.
    var askedCountries: Set<String> = [] { didSet { save(askedCountries.sorted(), Key.askedCountries) } }

    var lastLinesCheck: Date? { didSet { save(lastLinesCheck, Key.lastLinesCheck) } }

    /// How far setup got.
    nonisolated enum Setup: Equatable, Sendable {
        case notStarted
        /// Left partway. `step` is 1 to 7, to come back to.
        case inProgress(step: Int)
        case skipped
        case finished

        init?(stored: String) {
            switch stored {
            case "notStarted": self = .notStarted
            case "skipped": self = .skipped
            case "finished": self = .finished
            default:
                guard let step = Int(stored), (1...7).contains(step) else { return nil }
                self = .inProgress(step: step)
            }
        }

        var stored: String {
            switch self {
            case .notStarted: "notStarted"
            case .inProgress(let step): String(step)
            case .skipped: "skipped"
            case .finished: "finished"
            }
        }
    }

    var setup = Setup.notStarted { didSet { save(setup.stored, Key.setup) } }

    /// The person closed the "Finish setting up" row. It never comes back.
    var setupRowRemoved = false { didSet { save(setupRowRemoved, Key.setupRowRemoved) } }
}
