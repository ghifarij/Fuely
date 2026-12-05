import FuelyCore
import SwiftUI
import UserNotifications

@main
struct FuelyApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        LaunchSignpost.begin()
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        #if DEBUG
        // UI performance tests and simulator checks: sample data, no HealthKit (PerfDemo).
        if let demo = PerfDemo.current {
            _model = State(initialValue: demo.makeModel())
            return
        }
        #endif
        let model = AppModel.live()
        _model = State(initialValue: model)
        // At launch, also when a watch message wakes the app in the background (AW4).
        PhoneWatchConnector.shared.start(model: model)
    }

    var body: some Scene {
        WindowGroup {
            mainView
        }
        // Best effort only (R5): iOS decides whether this ever runs.
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run()
        }
    }

    /// The normal app: Today with Week and Settings.
    private var mainView: some View {
        RootView()
            .environment(model)
            .onOpenURL { model.handle($0) }
            // Covers launch (the scene becomes active) and every return to the foreground.
            // The refresh also reschedules the reminders (R5); the weekly recap check follows it (WR7).
            .onChange(of: scenePhase, initial: true) { _, phase in
                switch phase {
                case .active:
                    model.sceneDidBecomeActive()
                    model.reload()
                    Task { await model.refreshOnOpen() }
                case .background:
                    model.sceneDidEnterBackground()
                    BackgroundRefresh.schedule()
                default:
                    break
                }
            }
    }
}
