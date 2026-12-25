import Foundation
import Testing
@testable import SafetyPlan

struct AppModelTests {
    let sandbox: Sandbox

    init() throws {
        sandbox = try Sandbox()
        try FileManager.default.createDirectory(at: sandbox.documents, withIntermediateDirectories: true)
    }

    private func launch(_ reader: FakeReader = FakeReader(nil), oldSettings: URL? = nil) -> AppModel {
        let settings = AppSettings(defaults: sandbox.defaults)
        let crisis = CrisisModel(settings: settings, library: CrisisLibrary(folder: sandbox.url.appending(path: "Crisis"), builtIn: CrisisCases.file),
                                 phone: { ("GB", "Europe/London") }, fetch: { throw URLError(.notConnectedToInternet) })
        let importer = LegacyImporter(defaults: LegacyDefaults(sandbox.defaults, file: oldSettings), databaseURL: sandbox.database, reader: reader,
                                      recordFolder: sandbox.plan, workFolder: sandbox.temporary)
        return AppModel(settings: settings, plan: sandbox.store(load: false), drafts: DraftStore(folder: sandbox.plan), crisis: crisis, importer: importer)
    }

    @Test func offersSetupToANewPerson() {
        let app = launch()
        #expect(!app.isReady)
        app.start()
        #expect(app.isReady && app.offersSetup && !app.oldPlanIsIncomplete)
        app.closeSetup(.skipped)
        #expect(!app.offersSetup)
        let next = launch()
        next.start()
        #expect(!next.offersSetup && next.settings.setup == .skipped)
    }

    @Test func remembersTheSetupStep() {
        launch().closeSetup(.inProgress(step: 4))
        #expect(launch().settings.setup == .inProgress(step: 4))
        launch().settings.setupRowRemoved = true
        #expect(launch().settings.setupRowRemoved)
    }

    /// Someone updating never sees setup: not with a plan, not with an empty one, not after a failure.
    @Test(arguments: [LegacyImportTests.sample, LegacyDatabaseContents(), nil]) func neverOffersSetupAfterAnUpdate(_ contents: LegacyDatabaseContents?) throws {
        sandbox.defaults.set(true, forKey: "didMigrateUserDefaultsToRealm")
        try Data("db".utf8).write(to: sandbox.database)
        let app = launch(FakeReader(contents))
        app.start()
        #expect(app.isReady && !app.offersSetup)
        #expect(app.oldPlanIsIncomplete == (contents == nil))
        let next = launch(FakeReader(contents))
        next.start()
        #expect(!next.offersSetup)
    }

    @Test func launchingTwiceImportsOnce() throws {
        sandbox.defaults.set(true, forKey: "didMigrateUserDefaultsToRealm")
        try Data("db".utf8).write(to: sandbox.database)
        let reader = FakeReader(LegacyImportTests.sample)
        let app = launch(reader)
        app.start()
        app.start()
        app.becameActive()
        launch(reader).start()
        #expect(reader.reads == 1)
        #expect(sandbox.store().plan.words == LegacyImportTests.sampleWords)
    }

    @Test func tryAgain() throws {
        sandbox.defaults.set(true, forKey: "didMigrateUserDefaultsToRealm")
        try Data("db".utf8).write(to: sandbox.database)
        let reader = FakeReader(nil)
        let app = launch(reader)
        app.start()
        #expect(app.oldPlanIsIncomplete)
        reader.contents = LegacyImportTests.sample
        app.retryOldPlan()
        #expect(!app.oldPlanIsIncomplete && app.plan.plan.words == LegacyImportTests.sampleWords)
    }

    @Test func waitsForTheFirstUnlock() throws {
        sandbox.store().add("One", to: .coping)
        let file = sandbox.plan.appending(path: "plan.json").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        let app = launch()
        app.start()
        #expect(!app.isReady && !app.offersSetup)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        app.becameActive()
        #expect(app.isReady && app.plan.items(in: .coping).count == 1 && !app.offersSetup)
    }

    /// Before the first unlock UserDefaults looks empty. Someone with only old settings must not be taken for a new
    /// person, then or after the unlock, even if UserDefaults stays empty.
    @Test func lockedOldSettingsAreNotANewPerson() throws {
        let file = sandbox.url.appending(path: "old.plist")
        try PropertyListSerialization.data(fromPropertyList: ["warningsign3": "Not sleeping", "other": "Notes"], format: .binary, options: 0).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let app = launch(oldSettings: file)
        app.start()
        #expect(!app.isReady && !app.offersSetup)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        app.start()
        #expect(app.isReady && !app.offersSetup && !app.oldPlanIsIncomplete)
        #expect(app.plan.plan.words == [Words(.warningSigns, "Not sleeping")] && app.plan.plan.other == "Notes")
    }

    /// Old settings that can't be read at all: say so and try again, never setup.
    @Test func unreadableOldSettings() throws {
        let file = sandbox.url.appending(path: "old.plist")
        try Data().write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
        let app = launch(oldSettings: file)
        app.becameActive()
        #expect(app.isReady && !app.offersSetup && app.oldPlanIsIncomplete)
    }

    /// The country and the setup step are read again after the unlock, and reading writes nothing.
    @Test func readsSettingsAgainAfterTheUnlock() throws {
        let app = launch()
        sandbox.defaults.set("ES", forKey: "sp2.country")
        sandbox.defaults.set("skipped", forKey: "sp2.setup")
        app.start()
        #expect(app.crisis.help.country == "ES" && !app.offersSetup)
        #expect(sandbox.defaults.string(forKey: "sp2.country") == "ES" && sandbox.defaults.object(forKey: "sp2.setupRowRemoved") == nil)
    }

    /// A plan that can't be opened never keeps anyone from the numbers.
    @Test func crisisWithoutThePlan() throws {
        sandbox.store().add("One", to: .coping)
        let file = sandbox.plan.appending(path: "plan.json").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: file)
        let app = launch()
        app.start()
        #expect(!app.cannotOpenPlan)
        app.becameActive()
        #expect(app.cannotOpenPlan && !app.isReady)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        app.becameActive()
        #expect(!app.cannotOpenPlan && app.isReady && app.plan.plan.items.count == 1)
    }

    @Test func testStorageIsSeparate() {
        let name = UUID().uuidString, other = UUID().uuidString
        defer {
            for name in [name, other] {
                try? FileManager.default.removeItem(at: .applicationSupportDirectory.appending(path: "TestStores/\(name)"))
                UserDefaults().removePersistentDomain(forName: "sp-test-\(name)")
            }
        }
        let app = AppModel.usingTestStorage(name)
        app.start()
        app.plan.add("Test", to: .coping)
        app.crisis.choose("ES")
        #expect(app.plan.folder.url.path.contains("TestStores/\(name)"))
        let again = AppModel.usingTestStorage(name), clean = AppModel.usingTestStorage(other)
        again.start()
        clean.start()
        #expect(again.plan.plan.items.count == 1 && again.crisis.help.country == "ES" && !again.offersSetup)
        #expect(clean.plan.plan.isEmpty && clean.settings.country == nil && clean.offersSetup)
    }

    @Test func links() throws {
        let router = AppRouter()
        router.open(try #require(URL(string: "safetyplan://crisis")))
        #expect(router.tab == .crisis)
        router.open(try #require(URL(string: "safetyplan://nowhere")))
        router.open(try #require(URL(string: "https://example.org/plan")))
        #expect(router.tab == .crisis && router.openedFile == nil)
        router.open(URL(filePath: "/x.safetyplan"))
        #expect(router.openedFile != nil)
    }

    /// The new app must never write the old app's keys.
    @Test func settingsStayAwayFromTheOldKeys() {
        let settings = AppSettings(defaults: sandbox.defaults)
        settings.country = "GB"
        settings.askedCountries = ["ES"]
        settings.lastLinesCheck = Date()
        settings.setup = .finished
        settings.setupRowRemoved = true
        #expect(!LegacyDefaults(sandbox.defaults).hasTraces)
    }
}
