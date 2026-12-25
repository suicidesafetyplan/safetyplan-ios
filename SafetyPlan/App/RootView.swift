import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.isReady && model.showsSetup {
                SetupView(model: model)
            } else if model.isReady {
                MainTabs(router: model.router)
            } else if model.cannotOpenPlan {
                NavigationStack { CrisisView(isInSetup: true) }
            } else {
                Color("LaunchBackground").ignoresSafeArea()
            }
        }
        .environment(\.phoneAbility, .thisDevice)
    }
}

/// Plan, Guide, Crisis, always in that order.
struct MainTabs: View {
    @Bindable var router: AppRouter

    var body: some View {
        TabView(selection: $router.tab) {
            NavigationStack { PlanView() }
                .tabItem { Label("plan.title", image: "tab-plan") }
                .tag(AppRouter.Tab.plan)
            NavigationStack(path: $router.guidePath) { GuideView() }
                .tabItem { Label("guide.title", image: "tab-guide") }
                .tag(AppRouter.Tab.guide)
            NavigationStack { CrisisView() }
                .tabItem { Label("crisis.title", image: "tab-crisis") }
                .tag(AppRouter.Tab.crisis)
        }
    }
}
