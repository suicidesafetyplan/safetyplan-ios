import Foundation
import Observation

/// What someone is in the middle of writing, kept apart from the plan so that a phone call or a closed app
/// loses nothing. Save and Cancel both remove the draft.
nonisolated struct Draft: Codable, Equatable, Sendable {
    /// The section's entries as they are in the editor, blank ones included.
    var items: [PlanItem] = []
    /// The free text (Other), or the field for a new entry.
    var text = ""
    var phone = ""
    /// The plan as it was when the editing began: the ids in the section, or the free text. An import can add
    /// to the plan while the draft waits, and saving the draft must not drop what came in.
    var baseIDs: [String]?
    var baseText: String?
}

@Observable
final class DraftStore {
    nonisolated enum Key: Hashable, Sendable {
        case section(PlanSection)
        case other
        /// Half-typed text in setup.
        case setup(PlanSection)
        case setupOther

        var name: String {
            switch self {
            case .section(let section): section.rawValue
            case .other: "other"
            case .setup(let section): "setup." + section.rawValue
            case .setupOther: "setup.other"
            }
        }
    }

    private var drafts: [String: Draft] = [:]
    @ObservationIgnored private let url: URL
    @ObservationIgnored private let file: SafeFile

    init(folder: URL = PlanFolder.standardURL, file: SafeFile = SafeFile()) {
        url = folder.appending(path: "drafts.json")
        self.file = file
        load()
    }

    /// Reads the drafts again, for when the phone was still locked at launch.
    func load() {
        guard case .data(let data) = SafeFile.read(url),
              let saved = try? JSONDecoder().decode([String: Draft].self, from: data) else { return }
        drafts.merge(saved) { current, _ in current }
    }

    subscript(key: Key) -> Draft? {
        get { drafts[key.name] }
        set {
            guard drafts[key.name] != newValue else { return }
            drafts[key.name] = newValue
            // Never over drafts that can't be read right now.
            if case .unreadable = SafeFile.read(url) { return }
            if let data = try? JSONEncoder().encode(drafts) { try? file.write(data, url) }
        }
    }
}
