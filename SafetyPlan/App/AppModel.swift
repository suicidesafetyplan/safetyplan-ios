import Observation
import SwiftUI

/// Everything the app holds, made once at launch. Screens take it from the environment.
@Observable
final class AppModel {
    /// The one the app uses. The shortcuts on the app icon need it before there is a screen.
    static let shared = atLaunch()

    let settings: AppSettings
    let plan: PlanStore
    let drafts: DraftStore
    let crisis: CrisisModel
    let router: AppRouter

    /// False until the plan has been opened and any old plan brought over. It takes a moment, and the tabs wait
    /// for it, so nobody sees an empty plan that isn't theirs.
    private(set) var isReady = false
    /// The app is open and the phone unlocked, and still the plan can't be read. Only Crisis is shown: a plan that
    /// can't be read can't be changed either.
    private(set) var cannotOpenPlan = false
    /// Part of the old plan could not be read (`problem.oldPlanTitle`). Tried again at every launch.
    private(set) var oldPlanIsIncomplete = false
    /// A new person, with no plan here or in the old app: show setup's first screen.
    private(set) var offersSetup = false
    /// Setup is in place of the tabs: offered, or opened again from the row on Plan.
    var showsSetup: Bool { offersSetup || router.opensSetup }

    @ObservationIgnored private let importer: LegacyImporter

    init(settings: AppSettings = AppSettings(), plan: PlanStore = PlanStore(), drafts: DraftStore = DraftStore(),
         crisis: CrisisModel? = nil, importer: LegacyImporter = LegacyImporter(), router: AppRouter = AppRouter()) {
        self.settings = settings
        self.plan = plan
        self.drafts = drafts
        self.crisis = crisis ?? CrisisModel(settings: settings)
        self.importer = importer
        self.router = router
    }

    /// Opens the plan, then imports the old one if there is one. Safe to call again.
    /// The system can start the app before the first unlock after a restart, when nothing can be read. Then this does
    /// nothing, and `becameActive` tries again.
    func start(isActive: Bool = false) {
        guard !isReady else { return }
        plan.load()
        cannotOpenPlan = isActive && plan.phase != .ready
        guard plan.phase == .ready, isActive || importer.canRead else { return }
        settings.reload()
        crisis.reload()
        drafts.load()
        importOldPlan()
        takeSetupDrafts()
        offersSetup = settings.setup == .notStarted && plan.plan.isEmpty && !plan.hadPlan
            && !oldPlanIsIncomplete && !importer.oldAppWasUsed
        isReady = true
    }

    /// "Try again" on the notice about the old plan.
    func retryOldPlan() { importOldPlan(force: true) }

    private func importOldPlan(force: Bool = false) {
        oldPlanIsIncomplete = importer.run(into: plan, force: force) == .incomplete
    }

    /// Goes from setup to the tabs, and remembers how far it got.
    func closeSetup(_ setup: AppSettings.Setup) {
        settings.setup = setup
        offersSetup = false
        router.opensSetup = false
    }

    /// From the app icon, or a file.
    func open(_ url: URL) {
        router.open(url)
        // Someone who asks for the plan in the middle of setup gets the plan. What they typed is in it.
        if showsSetup, !router.showsHelpInSetup, router.openedFile == nil, settings.setup != .notStarted { closeSetup(settings.setup) }
    }

    func becameActive() {
        start(isActive: true)
        plan.retrySave()
        crisis.refresh()
        Task { await crisis.checkForUpdate() }
    }
}
