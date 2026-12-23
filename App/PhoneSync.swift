#if os(iOS)
import Foundation
import WatchConnectivity

/// Responde quando o Watch pede as contas.
final class PhoneSync: NSObject, WCSessionDelegate {
    static let shared = PhoneSync()

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        let data = message["request"] as? String == "accounts" ? try? JSONEncoder().encode(WatchPayload.current) : nil
        replyHandler(data.map { ["accounts": $0] as [String: Any] } ?? [:])
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
#endif
