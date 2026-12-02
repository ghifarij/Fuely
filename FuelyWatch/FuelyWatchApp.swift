import FuelyCore
import SwiftUI
import WatchKit

/// Fuely on Apple Watch (DECISIONS §12): water logging only.
@main
struct FuelyWatchApp: App {
    @State private var model: WatchModel
    /// The next `.active` is an open of the app (launch or back from the background), not a
    /// wrist raise: the app then returns to the main screen, scrolled to the top (AW2).
    @State private var opensFresh = true
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if let demo = WatchDemo.current {
            let model = WatchModel(health: demo.health, cache: WatchContextCache(defaults: nil),
                                   haptics: { WatchHaptics.play($0) },
                                   announce: { AccessibilityNotification.Announcement($0).post() })
            model.apply(demo.context)
            _model = State(initialValue: model)
            demo.start(model)
            return
        }
        #endif
        let health: (any WatchWaterHealth)? = LiveHealthKitClient.isAvailable ? LiveHealthKitClient() : nil
        let model = WatchModel(health: health, cache: WatchContextCache(defaults: .standard),
                               haptics: { WatchHaptics.play($0) },
                                   announce: { AccessibilityNotification.Announcement($0).post() })
        _model = State(initialValue: model)
        WatchPhoneConnector.shared.start(model: model)
    }

    var body: some Scene {
        WindowGroup {
            WatchHomeView()
                .environment(model)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    switch phase {
                    case .active:
                        if opensFresh {
                            opensFresh = false
                            model.appDidOpen()
                        } else {
                            model.becameActive()
                        }
                    case .inactive:
                        model.resignActive()
                    case .background:
                        opensFresh = true
                        model.resignActive()
                    @unknown default:
                        break
                    }
                }
        }
    }
}

/// Plays `WatchHaptic`s on the watch's Taptic Engine.
enum WatchHaptics {
    static func play(_ haptic: WatchHaptic) {
        let type: WKHapticType = switch haptic {
        case .step: .click
        case .edge: .retry
        case .success: .success
        case .undo: .directionDown
        case .failure: .failure
        }
        WKInterfaceDevice.current().play(type)
    }
}
