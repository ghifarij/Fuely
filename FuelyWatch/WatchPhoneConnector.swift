import FuelyCore
import Foundation
import OSLog
import WatchConnectivity

/// The watch side of WatchConnectivity (DECISIONS AW4, AW6). After a drink is saved to or deleted
/// from the watch's HealthKit, nudges the iPhone with `sendMessage` when it is reachable; nothing is
/// queued otherwise (HealthKit is the durable path). Receives the iPhone's goal and default amount
/// (application context), also the last one at launch, and hands it to the model, which caches it.
///
/// WatchConnectivity calls the delegate on a background queue: the callbacks are `nonisolated`,
/// read the dictionaries there, and hop to the main actor.
final class WatchPhoneConnector: NSObject, WCSessionDelegate {
    static let shared = WatchPhoneConnector()

    private weak var model: WatchModel?
    nonisolated private static let log = Logger(subsystem: "com.afgaghifari.fuely.watchkitapp", category: "Phone")

    /// Call once at launch.
    func start(model: WatchModel) {
        guard WCSession.isSupported() else { return }
        self.model = model
        model.onWaterChange = { [weak self] message in self?.send(message) }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    private func send(_ message: WatchWaterMessage) {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(message.dictionary, replyHandler: nil) { @Sendable error in
            Self.log.notice("Nudge not delivered: \(error.localizedDescription)")
        }
    }

    private func apply(_ context: WatchContext) {
        model?.apply(context)
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        if let error { Self.log.notice("Phone session activation failed: \(error.localizedDescription)") }
        guard activationState == .activated,
              let context = WatchContextSync.received(session.receivedApplicationContext) else { return }
        Task { @MainActor in self.apply(context) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let context = WatchContextSync.received(applicationContext) else { return }
        Task { @MainActor in self.apply(context) }
    }
}
