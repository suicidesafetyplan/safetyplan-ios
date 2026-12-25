import Foundation

extension AppModel {
    /// The app's model. A debug build launched with `-spStore <name>` keeps everything in a folder and settings
    /// of its own instead, so a test starts clean and touches nothing else. Release builds don't have the option.
    static func atLaunch() -> AppModel {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let option = arguments.firstIndex(of: "-spStore"), arguments.indices.contains(option + 1) {
            let name = arguments[option + 1].filter { $0.isLetter || $0.isNumber || $0 == "-" }
            if !name.isEmpty {
                let model = usingTestStorage(name)
                // `-spOpen crisis` starts on that tab, `-spPage coping` on that page of the Guide.
                model.router.guidePath = Guide.current.articles.filter { $0.id == UserDefaults.standard.string(forKey: "spPage") }
                if let tab = UserDefaults.standard.string(forKey: "spOpen").flatMap(AppRouter.Tab.init) { model.router.tab = tab }
                // `-spEdit contacts` opens that editor, writing.
                let edited = UserDefaults.standard.string(forKey: "spEdit")
                model.router.planSheet = PlanPart.allCases.first { $0.name == edited }.map { .edit($0, isWriting: true) }
                // `-spOpen setup -sp2.setup 4` opens step 4.
                model.router.opensSetup = UserDefaults.standard.string(forKey: "spOpen") == "setup"
                return model
            }
        }
        #endif
        return AppModel()
    }

    #if DEBUG
    /// Files are in `Application Support/TestStores/<name>/`. An old database can be put in `Documents/` there,
    /// and old settings in the UserDefaults suite `sp-test-<name>`.
    static func usingTestStorage(_ name: String) -> AppModel {
        let folder = URL.applicationSupportDirectory.appending(path: "TestStores/\(name)")
        let defaults = UserDefaults(suiteName: "sp-test-\(name)")!
        let plan = folder.appending(path: "SafetyPlan"), settings = AppSettings(defaults: defaults)
        return AppModel(
            settings: settings, plan: PlanStore(folder: PlanFolder(url: plan)), drafts: DraftStore(folder: plan),
            crisis: CrisisModel(settings: settings, library: CrisisLibrary(folder: folder.appending(path: "Crisis"))),
            importer: LegacyImporter(defaults: LegacyDefaults(defaults, file: LegacyDefaults.file(of: "sp-test-\(name)")), databaseURL: folder.appending(path: "Documents/default.realm"),
                                     recordFolder: plan))
    }
    #endif
}
