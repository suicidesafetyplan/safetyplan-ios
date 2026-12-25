import Foundation
import Testing
@testable import SafetyPlan

nonisolated struct PlanIndex: Decodable, Sendable {
    struct Item: Decodable, Sendable { var section: PlanSection; var text: String; var phone: String? }

    struct File: Decodable, Sendable, CustomTestStringConvertible {
        var file: String
        var valid: Bool
        var note: String
        var reason: String?
        var items: [Item]?
        var other: String?
        var testDescription: String { file }
    }

    struct Merge: Decodable, Sendable, CustomTestStringConvertible {
        var note: String
        var existing, incoming, items: [[String]]?
        var existingOther, incomingOther, other: String?
        var testDescription: String { note }
    }

    var files: [File]
    var merge: [Merge]

    static let shared = try! Fixtures.decode(PlanIndex.self, "plans/index.json")
}

struct PlanFileTests {
    @Test(arguments: PlanIndex.shared.files) func readsTheSharedFiles(_ test: PlanIndex.File) throws {
        let data = try Fixtures.data("plans/" + test.file)
        guard test.valid else {
            let problem = #expect(throws: PlanFileProblem.self) { try PlanFile.decode(data) }
            #expect(problem.map { "\($0)" } == test.reason)
            return
        }
        let plan = try PlanFile.decode(data)
        let expected = try #require(test.items).map { Words($0.section, $0.text, $0.phone) }
        #expect(plan.words == expected)
        // Swift calls two spellings of an accent equal. The bytes must be the same.
        #expect(plan.items.map { Array($0.text.utf8) } == expected.map { Array($0.text.utf8) })
        #expect(plan.other == test.other)
        #expect(Set(plan.items.map(\.id)).count == plan.items.count)
        #expect(plan.items.allSatisfy { UUID(uuidString: $0.id)?.uuidString == $0.id })
    }

    /// Everything a plan holds comes back from a saved file.
    @Test(arguments: PlanIndex.shared.files.filter(\.valid)) func survivesSaving(_ test: PlanIndex.File) throws {
        let plan = try PlanFile.decode(Fixtures.data("plans/" + test.file))
        let again = try PlanFile.decode(PlanFile.encode(plan))
        #expect(again.hasSameContent(as: plan))
        #expect(again.other.utf8.elementsEqual(plan.other.utf8))
    }

    @Test func keepsIds() throws {
        let plan = try PlanFile.decode(Fixtures.data("plans/full.safetyplan"))
        #expect(plan.items.map(\.id) == (1...8).map { "00000000-0000-4000-8000-00000000000\($0)" })
    }

    /// The names in the file are a contract with the Android app.
    @Test func writesTheAgreedShape() throws {
        let plan = Plan(items: [PlanItem(id: "A1D7E8C4-52C9-4C1E-8B0E-7F2D9B3C6E10", section: .contacts, text: "Sam", phone: "555 010 0123"),
                                PlanItem(id: "6F0C2B1E-3B7A-4F0B-9C55-0E4F6B7A1D21", section: .warningSigns, text: "Not sleeping")],
                        other: "Free text", updated: Date(timeIntervalSince1970: 1_798_131_600))
        let json = try #require(JSONSerialization.jsonObject(with: PlanFile.encode(plan)) as? NSDictionary)
        #expect(json == [
            "format": "safetyplan", "version": 1, "updated": "2026-12-24T17:00:00Z", "other": "Free text",
            "items": [["id": "A1D7E8C4-52C9-4C1E-8B0E-7F2D9B3C6E10", "section": "contacts", "text": "Sam", "phone": "555 010 0123"],
                      ["id": "6F0C2B1E-3B7A-4F0B-9C55-0E4F6B7A1D21", "section": "warningSigns", "text": "Not sleeping"]],
        ] as NSDictionary)
        #expect(PlanSection.allCases.map(\.rawValue) == ["warningSigns", "coping", "reasonsToLive", "contacts", "places", "environment"])
    }

    @Test(arguments: PlanIndex.shared.merge) func merges(_ test: PlanIndex.Merge) throws {
        func plan(_ rows: [[String]]?, _ other: String?) throws -> Plan {
            Plan(items: try (rows ?? []).map { row in
                PlanItem(section: try #require(PlanSection(rawValue: row[0])), text: row[1], phone: row.count > 2 ? row[2] : nil)
            }, other: other ?? "")
        }
        let existing = try plan(test.existing, test.existingOther)
        let result = PlanMerge.add(try plan(test.incoming, test.incomingOther), to: existing)
        #expect(result.plan.words == (try plan(test.items, nil)).words)
        #expect(result.plan.other == test.other ?? "")
        #expect(result.added.count == result.plan.items.count - existing.items.count)
    }

    @Test func mergeGivesClashingIdsANewOne() {
        let old = PlanItem(section: .coping, text: "One"), new = PlanItem(id: old.id, section: .coping, text: "Two")
        let result = PlanMerge.add(Plan(items: [new]), to: Plan(items: [old]))
        #expect(result.plan.words == [Words(.coping, "One"), Words(.coping, "Two")])
        #expect(Set(result.plan.items.map(\.id)).count == 2)
    }

    // MARK: Export and import

    @Test func exportsAndImports() throws {
        let plan = try PlanFile.decode(Fixtures.data("plans/languages-and-emoji.safetyplan"))
        let url = try PlanTransfer.export(plan)
        #expect(url.lastPathComponent == "My Safety Plan.safetyplan")
        #expect(try PlanTransfer.read(url).hasSameContent(as: plan))
        PlanTransfer.cleanUp()
        #expect(throws: PlanFileProblem.unreadable) { try PlanTransfer.read(url) }
    }

    @Test func refusesHugeFiles() throws {
        let sandbox = try Sandbox()
        func read(_ data: Data) throws -> Plan {
            let url = sandbox.url.appending(path: UUID().uuidString + ".safetyplan")
            try data.write(to: url)
            return try PlanTransfer.read(url)
        }
        #expect(throws: PlanFileProblem.tooBig) { try read(Data(count: 1_000_001)) }
        let items = (0...2_000).map { PlanItem(section: .coping, text: "\($0)") }
        #expect(throws: PlanFileProblem.tooBig) { try read(PlanFile.encode(Plan(items: items, other: ""))) }
        #expect(try read(PlanFile.encode(Plan(items: items.dropLast(), other: ""))).items.count == 2_000)
    }
}
