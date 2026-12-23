import UserNotifications
#if os(iOS)
import BackgroundTasks
import UIKit
#else
import AppKit
#endif

/// Consulta o GitLab e avisa sobre comentários e issues atribuídas. Sem servidor próprio, não há push.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    static let enabledKey = "notifications"
    static let refreshID = "\(Bundle.main.bundleIdentifier ?? "glancelane").activity"

    private let center = UNUserNotificationCenter.current()
    private var running: Task<Void, Never>?
    private var repeats = false
    #if os(macOS)
    /// Sem isto, o macOS atrasa as consultas quando a janela fica escondida.
    private var activity: NSObjectProtocol?
    #endif

    private var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    func start() {
        UserDefaults.standard.register(defaults: [Self.enabledKey: true])
        center.delegate = self
        Task {
            while true {
                await check()
                try? await Task.sleep(for: .seconds(2 * 60))
            }
        }
    }

    func setEnabled(_ enabled: Bool) async {
        // Ao religar, conta a partir de agora em vez de despejar o que passou.
        for account in Store.accounts { Store.resetActivity(account) }
        if enabled { await check(again: true) }
    }

    func isBlocked() async -> Bool { await center.notificationSettings().authorizationStatus == .denied }

    /// Quem chama durante uma consulta espera por ela, para o iOS não suspender o app no meio.
    /// `again` repete a consulta em andamento, que pode ter começado antes de uma conta nova.
    func check(again: Bool = false) async {
        if running != nil, again { repeats = true }
        let task = running ?? Task {
            repeat {
                repeats = false
                await run()
            } while repeats && !Task.isCancelled
            running = nil
        }
        running = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    /// Os dados de exemplo servem para gravar a tela, então nada real pode aparecer.
    private var isActive: Bool { isEnabled && !Store.isDemo }

    private func run() async {
        #if os(macOS)
        if isActive, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                             reason: "Avisos do GitLab")
        } else if !isActive, let running = activity {
            ProcessInfo.processInfo.endActivity(running)
            activity = nil
        }
        #endif
        guard isActive, (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        // Duas contas podem acompanhar o mesmo comentário; ele só avisa uma vez.
        var sent = Set<String>()
        for account in Store.accounts { await check(account, sent: &sent) }
    }

    private func check(_ account: Account, sent: inout Set<String>) async {
        // A conta pode sair, ou os avisos serem desligados, enquanto o GitLab responde.
        func isCurrent() -> Bool { isActive && Store.accounts.contains(account) }
        do {
            let client = try Store.client(for: account)
            let now = try await client.serverTime()
            var state = Store.activity(account) ?? ActivityState(start: now)
            let mine = Store.accounts.filter { $0.host == account.host }.map(\.username)
            let result = try? await client.activity(account: account, mine: mine, since: state.since(now: now))
            var isComplete = result?.isComplete ?? false
            for alert in result?.alerts ?? [] where state.isNew(alert) {
                guard isCurrent() else { return }
                if !sent.contains(alert.id) {
                    guard (try? await center.add(request(alert))) != nil else {
                        isComplete = false
                        continue
                    }
                    sent.insert(alert.id)
                }
                state.record(alert)
                Store.setActivity(state, account)
            }
            // Se algo falhou, o mesmo período é lido de novo e só o que faltou gera aviso.
            if isComplete { state.checked = now }
            if isCurrent() { Store.setActivity(state, account) }
        } catch {
            // Sem rede ou token inválido: a tela do app já mostra o erro.
        }
    }

    private func request(_ alert: ActivityAlert) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.subtitle = alert.subtitle
        content.body = alert.body
        content.sound = .default
        content.threadIdentifier = alert.webURL.path()
        content.userInfo = ["link": DeepLink(alert.webURL, mrKey: alert.mrKey).url.absoluteString]
        if let key = alert.mrKey { content.userInfo.merge(["mr": key, "notes": alert.notesCount]) { $1 } }
        return UNNotificationRequest(identifier: alert.id, content: content, trigger: nil)
    }

    // MARK: Segundo plano no iOS

    #if os(iOS)
    /// O sistema escolhe a hora; 15 minutos é só o mínimo.
    func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
    #endif

    // MARK: UNUserNotificationCenterDelegate

    // As versões `async` devolvem a resposta fora da thread principal, e o UIKit não aceita.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let link = (info["link"] as? String).flatMap(URL.init(string:))
        let mrKey = info["mr"] as? String
        let notes = info["notes"] as? Int ?? 0
        DispatchQueue.main.async {
            Self.open(link, mrKey: mrKey, notes: notes)
            completionHandler()
        }
    }

    private static func open(_ link: URL?, mrKey: String?, notes: Int) {
        guard let link, let page = DeckService.resolve(link) else { return }
        // O cache pode ser mais antigo que o comentário que acabou de ser aberto.
        if let mrKey { Store.seenNotes[mrKey] = max(notes, Store.seenNotes[mrKey] ?? 0) }
        #if os(iOS)
        UIApplication.shared.open(page)
        #else
        NSWorkspace.shared.open(page)
        #endif
    }
}
