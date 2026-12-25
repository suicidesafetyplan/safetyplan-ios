import Foundation
import Testing
@testable import SafetyPlan

struct SetupTests {
    let sandbox: Sandbox
    let app: AppModel

    init() throws {
        sandbox = try Sandbox()
        app = Self.launch(sandbox)
    }

    /// The app as it is after a new launch.
    private static func launch(_ sandbox: Sandbox) -> AppModel {
        let settings = AppSettings(defaults: sandbox.defaults)
        let crisis = CrisisModel(settings: settings, library: CrisisLibrary(folder: sandbox.url.appending(path: "Crisis")),
                                 phone: { ("US", "America/New_York") }, fetch: { throw URLError(.notConnectedToInternet) })
        let importer = LegacyImporter(defaults: LegacyDefaults(sandbox.defaults), databaseURL: sandbox.database,
                                      recordFolder: sandbox.plan, workFolder: sandbox.temporary)
        let app = AppModel(settings: settings, plan: sandbox.store(load: false), drafts: DraftStore(folder: sandbox.plan), crisis: crisis, importer: importer)
        app.start()
        return app
    }

    private func flow(_ app: AppModel) -> SetupFlow {
        let flow = SetupFlow(model: app)
        flow.begin()
        return flow
    }

    private func saved(_ section: PlanSection) -> [String] { sandbox.store().items(in: section).map(\.text) }

    @Test func goesThroughSevenStepsInOrder() {
        let flow = flow(app)
        #expect(flow.step == 0 && flow.part == nil && app.settings.setup == .notStarted)
        var parts: [PlanPart] = []
        flow.next()
        while let part = flow.part {
            parts.append(part)
            #expect(app.settings.setup == .inProgress(step: flow.step))
            #expect(flow.examples.isEmpty == (part == .section(.contacts) || part == .other))
            flow.next()
        }
        #expect(parts == PlanPart.allCases && flow.step == 8 && app.settings.setup == .finished && app.showsSetup)
        flow.back()
        #expect(flow.step == 7 && app.settings.setup == .inProgress(step: 7))
        flow.next()
        flow.finish()
        #expect(!app.showsSetup && app.router.tab == .plan)
        #expect(!Self.launch(sandbox).showsSetup)
    }

    @Test func savesHoweverAStepIsLeft() {
        let flow = flow(app)
        flow.next()
        #expect(!flow.canAdd)
        flow.add("Not sleeping")
        #expect(saved(.warningSigns) == ["Not sleeping"] && !flow.examples.contains("Not sleeping"))
        flow.text = " Arguing "
        flow.next()
        #expect(saved(.warningSigns) == ["Not sleeping", "Arguing"] && flow.text.isEmpty)
        flow.text = "Tea"
        flow.back()
        #expect(saved(.coping) == ["Tea"] && flow.items.count == 2)
        flow.remove(flow.items[0].id)
        #expect(saved(.warningSigns) == ["Arguing"])
        flow.text = "Late"
        flow.leave()
        #expect(saved(.warningSigns) == ["Arguing", "Late"] && !app.showsSetup && app.settings.setup == .inProgress(step: 1))
    }

    @Test func contactsAndNotes() {
        app.settings.setup = .inProgress(step: 4)
        let flow = flow(app)
        #expect(flow.part == .section(.contacts))
        flow.phone = "555 0100"
        flow.commit()
        flow.text = "Sam"
        flow.phone = "555 0101"
        flow.next()
        #expect(sandbox.store().items(in: .contacts).map(\.displayName) == ["555 0100", "Sam"])
        flow.next(); flow.next()
        #expect(flow.part == .other && !flow.canAdd)
        flow.text = "First line\nSecond"
        flow.next()
        #expect(sandbox.store().plan.other == "First line\nSecond")
        flow.back()
        #expect(flow.text == "First line\nSecond")
        flow.text = ""
        flow.next()
        #expect(sandbox.store().plan.other.isEmpty)
    }

    @Test func returnAddsTheEntryAndKeepsTheRest() {
        let flow = flow(app)
        flow.next()
        #expect(flow.split("One", "Tw") && saved(.warningSigns) == ["One"] && flow.text == "Tw")
        #expect(flow.split("Two", "") && saved(.warningSigns) == ["One", "Two"] && flow.text.isEmpty)
        #expect(!flow.split("", "") && flow.items.count == 2)
    }

    /// The app is closed in the middle of a word. The word is in the plan at the next launch, once.
    @Test func halfTypedTextOutlivesTheApp() async throws {
        let flow = flow(app)
        flow.next(); flow.next()
        flow.text = "Play gui"
        try await Task.sleep(for: .milliseconds(700))
        #expect(saved(.coping).isEmpty)
        for _ in 0..<2 {
            let next = Self.launch(sandbox)
            #expect(next.plan.items(in: .coping).map(\.text) == ["Play gui"] && !next.showsSetup)
            #expect(next.settings.setup == .inProgress(step: 2) && next.drafts[.setup(.coping)] == nil)
        }
    }

    /// A plan file is opened during the step for notes. Its notes and the typed ones are both kept, whatever comes next.
    @Test(arguments: [true, false]) func importedNotesSurviveTheNotesStep(goesOn: Bool) {
        app.settings.setup = .inProgress(step: 7)
        let flow = flow(app)
        flow.text = "Mine"
        flow.commit()
        app.plan.add(Plan(items: [], other: "Theirs"))
        if goesOn { flow.text += "!" }
        flow.next()
        let other = sandbox.store().plan.other
        #expect(other.contains("Theirs") && other.contains(goesOn ? "Mine!" : "Mine"))
        #expect(other.components(separatedBy: "Mine").count == 2, "Once")
    }

    /// Half-typed notes from a closed app don't replace notes that came into the plan meanwhile.
    @Test func halfTypedNotesJoinNewOnes() {
        app.settings.setup = .inProgress(step: 7)
        let flow = flow(app)
        flow.text = "Mine"
        flow.keepDraft()
        app.plan.add(Plan(items: [], other: "Theirs"))
        let other = Self.launch(sandbox).plan.plan.other
        #expect(other.contains("Mine") && other.contains("Theirs"))
    }

    @Test func getHelpKeepsTheStepAndTheText() {
        let flow = flow(app)
        flow.next(); flow.next(); flow.next()
        flow.text = "My sis"
        app.open(URL(string: "safetyplan://crisis")!)
        #expect(app.showsSetup && app.router.showsHelpInSetup && flow.step == 3 && flow.text == "My sis")
        // Asking for the plan closes setup, with its words in the plan.
        app.open(URL(string: "safetyplan://plan")!)
        #expect(!app.showsSetup && !app.router.showsHelpInSetup && app.settings.setup == .inProgress(step: 3))
        flow.commit()
        #expect(saved(.reasonsToLive) == ["My sis"])
    }

    @Test func skippingAndComingBack() {
        flow(app).leave()
        #expect(app.settings.setup == .skipped && !app.showsSetup)
        app.router.showsHelpInSetup = true
        app.router.opensSetup = true
        #expect(app.showsSetup && !app.router.showsHelpInSetup)
        let again = flow(app)
        #expect(again.step == 1 && app.settings.setup == .inProgress(step: 1))
        again.back()
        #expect(again.step == 0)
        again.leave()
        #expect(app.settings.setup == .inProgress(step: 1) && !app.showsSetup)
    }

    @Test func saysWhenItCouldNotSave() throws {
        let flow = flow(app)
        flow.next()
        flow.add("Saved")
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: sandbox.plan.path)
        flow.text = "Not saved"
        flow.next()
        #expect(flow.couldNotSave && app.plan.items(in: .warningSigns).map(\.text) == ["Saved", "Not saved"])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sandbox.plan.path)
        flow.retrySave()
        #expect(!flow.couldNotSave && saved(.warningSigns) == ["Saved", "Not saved"])
    }

    /// The storage is full, and then the app is closed. The words are in the plan at the next launch, once.
    @Test(arguments: [2, 7]) func wordsThatCouldNotBeSavedOutliveTheApp(step: Int) throws {
        app.settings.setup = .inProgress(step: step)
        let flow = flow(app)
        flow.text = "Not saved"
        flow.keepDraft()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: sandbox.plan.path)
        flow.next()
        flow.keepDraft()
        #expect(flow.couldNotSave)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: sandbox.plan.path)
        for _ in 0..<2 {
            let next = Self.launch(sandbox)
            #expect(next.plan.plan.items.map(\.text) + [next.plan.plan.other] == (step == 2 ? ["Not saved", ""] : ["Not saved"]))
            #expect(next.drafts[.setup(.coping)] == nil && next.drafts[.setupOther] == nil)
        }
    }

    /// Notes made shorter, and the app is closed before Next: the short ones count.
    @Test func shorterNotesOutliveTheApp() {
        app.plan.setOther("Key is with Jordan")
        app.settings.setup = .inProgress(step: 7)
        let flow = flow(app)
        flow.text = "Key"
        flow.keepDraft()
        #expect(Self.launch(sandbox).plan.plan.other == "Key")
    }

    @Test func summaryNamesTheNumbers() {
        #expect(app.crisis.help.summary.filter { !"\u{2068}\u{2069}".contains($0) } == "911, 988, and Crisis Text Line")
        #expect(app.crisis.help(for: "KP").summary.isEmpty && app.crisis.help(for: "TR").summary == "112")
    }

    // MARK: Links

    @Test func linksOpenTheirTabOverEverything() {
        app.closeSetup(.skipped)
        app.router.planSheet = .share
        app.router.crisisSheet = .country
        app.open(URL(string: "safetyplan://crisis")!)
        #expect(app.router.tab == .crisis && app.router.planSheet == nil && app.router.crisisSheet == nil && !app.showsSetup)
        app.open(URL(string: "safetyplan://plan")!)
        #expect(app.router.tab == .plan)
        app.open(URL(string: "safetyplan://other")!)
        #expect(app.router.tab == .plan)
    }
}
