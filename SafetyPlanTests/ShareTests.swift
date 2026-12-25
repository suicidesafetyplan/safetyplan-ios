import Foundation
import PDFKit
import Testing
@testable import SafetyPlan

struct ShareTests {
    let file = CrisisLibrary(folder: URL.temporaryDirectory.appending(path: "none-\(UUID().uuidString)")).current()

    private func help(_ country: String?) -> CrisisHelp {
        CrisisResolver.resolve(chosen: country, region: nil, languages: ["en"], in: file)
    }

    private let plan = Plan(items: [
        PlanItem(section: .contacts, text: "Maya (sister)", phone: "555-0112"), PlanItem(section: .contacts, text: "", phone: "+1 555 0100 x2"),
        PlanItem(section: .contacts, text: "Only a name"), PlanItem(section: .warningSigns, text: "Not sleeping"),
        PlanItem(section: .warningSigns, text: "Two\nlines"),
    ], other: "Spare key is with Jordan.\n\nBiscuit’s food is in the closet.", updated: Date(timeIntervalSince1970: 1_798_131_600))

    // MARK: Text

    @Test func sharedText() {
        #expect(PlanDocument(plan: plan, help: help("US")).sharedText == """
        Safety Plan

        Warning Signs
        • Not sleeping
        • Two
        lines

        Contacts
        • Maya (sister): 555-0112
        • +1 555 0100 x2
        • Only a name

        Other
        Spare key is with Jordan.

        Biscuit’s food is in the closet.
        """)
    }

    /// Without the marks, Arabic text would show 0112-555.
    @Test func numberKeepsItsOrderAfterArabic() {
        let plan = Plan(items: [PlanItem(section: .contacts, text: "مايا", phone: "555-0112")])
        #expect(PlanDocument(plan: plan, help: help("US")).sharedText.contains("• مايا: \u{2068}555-0112\u{2069}"))
    }

    // MARK: PDF

    private func pdf(_ plan: Plan, _ country: String? = "US", isRightToLeft: Bool = false) throws -> PDFDocument {
        let made = PlanPDF(PlanDocument(plan: plan, help: help(country)), size: PlanPDF.paper(for: country), isRightToLeft: isRightToLeft)
        return try #require(PDFDocument(data: made.data()))
    }

    private func words(_ pdf: PDFDocument) -> String { (pdf.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    @Test func pdfHasEverySectionAndTheCrisisNumbers() throws {
        let pdf = try pdf(plan), text = words(pdf)
        #expect(pdf.pageCount == 2 && pdf.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 612, height: 792))
        var last = text.startIndex
        for part in PlanPart.allCases {
            let title = try #require(text.range(of: part.title, range: last..<text.endIndex))
            last = title.upperBound
        }
        for expected in ["Not sleeping", "Two lines", "Maya (sister)", "555-0112", "+1 555 0100 x2", "Only a name", "Spare key is with Jordan.",
                         "Nothing added", "Crisis numbers for United States", "Emergency number: 911", "988 Suicide & Crisis Lifeline"] {
            #expect(text.contains(expected), "\(expected)")
        }
        #expect(text.contains("Page 1 of 2"))
        #expect(try words(self.pdf(Plan())).contains("Page 1") == false)
    }

    /// Never another country's number: the PDF says what Crisis says.
    @Test func everyCountryGetsItsOwnNumbers() {
        for id in file.countries.map(\.id) + ["AX"] {
            let help = help(id), numbers = PlanDocument(plan: Plan(), help: help).numbers
            #expect(!numbers.isEmpty)
            let all = numbers.flatMap { [$0.title] + $0.details }.joined(separator: "\n")
            if let first = help.emergency.first { #expect(all.contains(first.display), "\(id)") }
            #expect(all.contains("findahelpline.com") || help.main != nil, "\(id)")
            if let main = help.main, main.kind != .web { #expect(all.contains(main.name) && all.contains(main.display), "\(id)") }
        }
        let unknown = PlanDocument(plan: Plan(), help: help(nil))
        #expect(unknown.numbers.map(\.title) == ["findahelpline.com"] && unknown.crisisTitle == "Crisis")
    }

    @Test func longPlanTakesSeveralPages() throws {
        var long = plan
        for number in 1...120 { long.items.append(PlanItem(section: .coping, text: "Entry \(number) " + String(repeating: "word ", count: number % 30))) }
        long.other = (1...150).map { "Note \($0)" }.joined(separator: "\n") + "\n" + String(repeating: "end ", count: 900)
        let made = PlanPDF(PlanDocument(plan: long, help: help("DE")), size: PlanPDF.paper(for: "DE"), isRightToLeft: false)
        let pdf = try #require(PDFDocument(data: made.data())), text = words(pdf)
        #expect(pdf.pageCount > 4 && pdf.pageCount == made.pages.count)
        for number in 1...120 { #expect(text.contains("Entry \(number) ")) }
        for number in 1...150 { #expect(text.contains("Note \(number) ")) }
        #expect(text.contains("Page \(pdf.pageCount) of \(pdf.pageCount)") && text.contains("Crisis numbers for Germany"))
        // Nothing runs off the paper, and no page is empty.
        for page in made.pages {
            #expect(!page.lines.isEmpty)
            for line in page.lines {
                let width = CTLineGetTypographicBounds(line.line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line.line)
                #expect(line.origin.x >= 53 && line.origin.x + width <= 595 - 53 && line.origin.y > 53 && line.origin.y < 842 - 80)
            }
        }
    }

    @Test func headingIsNeverLastOnAPage() throws {
        // Every way the page can end.
        for count in 20...60 {
            var plan = Plan()
            for number in 0..<count { plan.items.append(PlanItem(section: .warningSigns, text: "w\(number)")) }
            plan.items.append(PlanItem(section: .contacts, text: "Maya", phone: "555-0112"))
            let pdf = try pdf(plan)
            for index in 0..<pdf.pageCount {
                let lines = (pdf.page(at: index)?.string ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty && !$0.hasPrefix("Page ") }
                let last = try #require(lines.last)
                #expect(!PlanPart.allCases.map(\.title).contains(last) && last != "Maya" && !last.hasPrefix("Crisis numbers"), "\(count), page \(index + 1): \(last)")
            }
        }
    }

    @Test(arguments: ["عدم الرد على الرسائل لأيام", "散歩に行く", "산책하기", "अपने दोस्त को फ़ोन करें", "เดินเล่น", "לצאת להליכה", "🐕 Biscuit"])
    func everyScriptIsDrawn(text: String) throws {
        let made = PlanPDF(PlanDocument(plan: Plan(items: [PlanItem(section: .coping, text: text)]), help: help("EG")),
                           size: PlanPDF.paper(for: "EG"), isRightToLeft: true)
        // A missing letter would be drawn with glyph 0.
        for line in made.pages.flatMap(\.lines) {
            for run in CTLineGetGlyphRuns(line.line) as? [CTRun] ?? [] {
                var glyphs = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(run))
                CTRunGetGlyphs(run, CFRange(), &glyphs)
                #expect(!glyphs.contains(0))
            }
        }
        // Everything starts at the right.
        let page = try #require(made.pages.first)
        for line in page.lines {
            let width = CTLineGetTypographicBounds(line.line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line.line)
            #expect(abs(line.origin.x + width - (595 - 54)) < 3)
        }
    }

    @Test func writesAndRemovesTheFile() throws {
        let url = try PlanPDF(PlanDocument(plan: plan, help: help("US")), size: PlanPDF.paper(for: "US"), isRightToLeft: false).write()
        #expect(url.lastPathComponent == "My Safety Plan.pdf" && PDFDocument(url: url) != nil)
        PlanPDF.cleanUp()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

struct PlanImportTests {
    let sandbox: Sandbox
    let store: PlanStore
    let drafts: DraftStore
    let disk = FakeDisk()

    init() throws {
        sandbox = try Sandbox()
        store = sandbox.store(disk.file)
        drafts = DraftStore(folder: sandbox.plan)
    }

    private func open(_ name: String) -> PlanImport {
        let flow = PlanImport(store: store, drafts: drafts)
        flow.open(Fixtures.folder.appending(path: "plans/\(name).safetyplan"))
        return flow
    }

    private func plan(in flow: PlanImport) throws -> Plan {
        switch flow.step {
        case .confirm(let plan), .choose(let plan): return plan
        default: throw CocoaError(.featureUnsupported)
        }
    }

    @Test func badFilesChangeNothing() {
        store.add("Walk", to: .coping)
        let before = store.plan
        for (name, key) in [("bad-png", "import.badFileText"), ("bad-truncated", "import.badFileText"), ("bad-other-app", "import.badFileText"),
                            ("bad-newer-version", "import.newerFileText"), ("empty", "import.emptyFileText"), ("not-there", "import.badFileText")] {
            #expect(open(name).step == .message(title: localized("import.badFileTitle"), text: localized(key)), "\(name)")
        }
        #expect(store.plan == before)
    }

    @Test func intoAnEmptyPlan() throws {
        let flow = open("full"), plan = try plan(in: flow)
        #expect(flow.step == .confirm(plan) && store.plan.isEmpty)
        flow.take(plan)
        #expect(flow.step == .message(title: "Plan imported") && sandbox.store().plan.words == plan.words)
    }

    @Test func addSkipsWhatIsThere() throws {
        store.add("Walk", to: .coping)
        let flow = open("full"), plan = try plan(in: flow)
        #expect(flow.step == .choose(plan))
        flow.add(plan)
        #expect(flow.step == .message(title: localized("import.added", plan.items.count)))
        #expect(sandbox.store().plan.items.count == plan.items.count + 1 && store.replacedPlans.isEmpty)
        flow.add(plan)
        #expect(flow.step == .message(title: localized("import.nothingNew")))
    }

    @Test func replaceAndBringBack() throws {
        store.add("Walk", to: .coping)
        drafts[.section(.coping)] = Draft(items: [PlanItem(section: .coping, text: "Half-written")])
        let flow = open("full"), plan = try plan(in: flow)
        flow.replace(with: plan)
        #expect(flow.step == .message(title: localized("import.replaced")))
        #expect(sandbox.store().plan.words == plan.words && drafts[.section(.coping)] == nil)

        flow.askToRestore()
        #expect(flow.step == .confirmRestore(try #require(store.replacedPlans.first)))
        flow.restore(try #require(store.replacedPlans.first))
        #expect(flow.step == .message(title: localized("import.restored")))
        // The unsaved words went with the old plan.
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["Walk", "Half-written"])
        #expect(sandbox.store().replacedPlans.map(\.plan.words) == [plan.words])
    }

    @Test func asksWhichPlanAfterTwoReplacements() throws {
        store.add("My own", to: .coping)
        for text in ["Wrong file", "Another file"] { try store.replace(with: Plan(items: [PlanItem(section: .coping, text: text)])) }
        let flow = PlanImport(store: store, drafts: drafts)
        flow.askToRestore()
        #expect(flow.step == .chooseRestore(store.replacedPlans) && store.replacedPlans.count == 2)
        flow.restore(try #require(store.replacedPlans.last))
        #expect(sandbox.store().items(in: .coping).map(\.text) == ["My own"])
    }

    @Test func fullDisk() throws {
        store.add("Walk", to: .coping)
        let flow = open("full"), plan = try plan(in: flow)
        disk.isFull = true
        flow.replace(with: plan)
        #expect(flow.step == .message(title: localized("problem.saveTitle"), text: localized("problem.saveText")))
        #expect(store.plan.words == [Words(.coping, "Walk")] && sandbox.store().plan.words == [Words(.coping, "Walk")])
    }

    @Test func countsTheFreeText() {
        #expect(PlanImport.count(Plan(items: [PlanItem(section: .coping, text: "a")], other: "b")) == 2)
        #expect(PlanImport.count(Plan(items: [], other: " ")) == 0)
    }

    @Test func openedFileGoesToPlan() {
        let router = AppRouter()
        router.tab = .crisis
        router.open(URL(filePath: "/tmp/a.safetyplan"))
        #expect(router.tab == .plan && router.openedFile != nil)
    }
}
