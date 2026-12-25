import Foundation
import Observation

/// Which tab is open, and links from the app icon.
@Observable
final class AppRouter {
    nonisolated enum Tab: String, CaseIterable, Sendable { case plan, guide, crisis }

    var tab = Tab.plan
    /// The open page of the Guide.
    var guidePath: [GuideArticle] = []
    /// What is open over Plan.
    var planSheet: PlanSheet?
    /// What is open over Crisis.
    var crisisSheet: CrisisSheet?
    /// Set to open setup where the person left it.
    var opensSetup = false { didSet { if opensSetup { showsHelpInSetup = false } } }
    /// Crisis is open over a step of setup.
    var showsHelpInSetup = false
    /// A plan file opened from Files, Mail or AirDrop, waiting to be read with `PlanTransfer.read`.
    var openedFile: URL?

    /// `safetyplan://plan`, `safetyplan://crisis`, or a file.
    func open(_ url: URL) {
        if url.isFileURL {
            openedFile = url
            crisisSheet = nil
            // Plan asks what to do with it. An open editor closes first and keeps its draft.
            tab = .plan
        } else if url.scheme == "safetyplan", let tab = url.host().flatMap(Tab.init) {
            // Nothing may cover what was asked for. An open editor keeps its draft.
            if tab == .crisis { planSheet = nil }
            crisisSheet = nil
            showsHelpInSetup = tab == .crisis
            self.tab = tab
        }
    }
}

/// A screen over Crisis.
nonisolated enum CrisisSheet: String, Identifiable, Sendable {
    case country, newContact

    var id: Self { self }
}

/// A screen over Plan.
nonisolated enum PlanSheet: Hashable, Identifiable, Sendable {
    /// `isWriting` puts the cursor in a new entry.
    case edit(PlanPart, isWriting: Bool = false)
    case share
    case instructions

    var id: Self { self }
}
