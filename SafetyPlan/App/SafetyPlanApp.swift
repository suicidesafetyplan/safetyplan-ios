import SwiftUI

@main
struct SafetyPlanApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    /// Unit tests run inside the app. They must not open or import anything on the phone.
    private let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init() {
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task {
                    // Files made to share in an earlier run hold the plan.
                    guard !isTesting else { return }
                    PlanTransfer.cleanUp()
                    PlanPDF.cleanUp()
                }
                .onOpenURL { model.open($0) }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                    if !isTesting { model.start() }
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard !isTesting else { return }
                    if phase == .active { model.becameActive() } else { model.start() }
                }
        }
    }
}
