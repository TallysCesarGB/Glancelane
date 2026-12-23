import Foundation
import WatchConnectivity
import WidgetKit

/// Pede as contas ao iPhone. Depois disso, o Watch fala direto com o GitLab.
@MainActor
final class WatchSync: NSObject, ObservableObject {
    @Published var message: String?

    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func requestAccounts() {
        guard WCSession.default.isReachable else {
            message = "Deixe o iPhone por perto e tente de novo."
            return
        }
        message = "Buscando contas…"
        WCSession.default.sendMessage(["request": "accounts"]) { reply in
            let data = reply["accounts"] as? Data
            Task { @MainActor in self.install(data) }
        } errorHandler: { error in
            let text = error.localizedDescription
            Task { @MainActor in self.message = text }
        }
    }

    private func install(_ data: Data?) {
        do {
            guard let data else { throw GitLabError.missingToken }
            let payload = try JSONDecoder().decode(WatchPayload.self, from: data)
            try payload.install()
            message = payload.items.isEmpty ? "Adicione uma conta no iPhone primeiro." : nil
            NotificationCenter.default.post(name: .deckChanged, object: nil)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            message = error.localizedDescription
        }
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState,
                             error: Error?) {}
}
