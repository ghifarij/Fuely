import FuelyCore
import Foundation
import OSLog
import WatchConnectivity

/// The iPhone side of WatchConnectivity (DECISIONS AW4, AW6). Receives the watch's nudges (a drink
/// logged or undone there) and imports them through `AppModel`, and pushes the goal and default
/// amount to the watch with `updateApplicationContext` when the session activates, the watch app
/// gets installed, or the settings change.
///
/// WatchConnectivity calls the delegate on a background queue: the callbacks are `nonisolated`,
/// turn the dictionaries into Sendable values there, and hop to the main actor.
final class PhoneWatchConnector: NSObject, WCSessionDelegate {
    static let shared = PhoneWatchConnector()

    private weak var model: AppModel?
    nonisolated private static let log = Logger(subsystem: "com.afgaghifari.fuely", category: "Watch")

    /// Call once at launch (also a background launch for a watch message).
    func start(model: AppModel) {
        guard WCSession.isSupported() else { return }
        self.model = model
        model.watchContextDidChange = { [weak self] context in self?.push(context) }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// Sends `context` unless the watch already has it (or there is no watch app to send it to).
    private func push(_ context: WatchContext) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              WatchContextSync.needsPush(context, lastSent: session.applicationContext) else { return }
        do {
            try session.updateApplicationContext(context.dictionary)
        } catch {
            Self.log.notice("Watch context not sent: \(error.localizedDescription)")
        }
    }

    private func pushCurrentContext() {
        guard let model, model.hasLoadedSettings else { return }
        push(WatchContext(settings: model.settings))
    }

    private func receive(_ message: WatchWaterMessage) async {
        await model?.applyWatchMessage(message)
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        if let error { Self.log.notice("Watch session activation failed: \(error.localizedDescription)") }
        guard activationState == .activated else { return }
        Task { @MainActor in self.pushCurrentContext() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The user switched to another watch: activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    /// Pairing or the watch app's install state changed (e.g. the watch app was just installed).
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.pushCurrentContext() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        handle(message)
        replyHandler([:])
    }

    /// Unknown or broken payloads (another version, AW4a) are dropped.
    nonisolated private func handle(_ dictionary: [String: Any]) {
        guard let message = WatchWaterMessage(dictionary: dictionary) else {
            Self.log.notice("Ignored an unreadable watch message")
            return
        }
        Task { @MainActor in await self.receive(message) }
    }
}
