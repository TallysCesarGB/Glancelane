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
        if enabled { await check() }
    }

    func isBlocked() async -> Bool { await center.notificationSettings().authorizationStatus == .denied }

    /// Quem chama durante uma consulta espera por ela, para o iOS não suspender o app no meio.
    func check() async {
        let task = running ?? Task {
            await run()
            running = nil
        }
        running = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func run() async {
        let isActive = isEnabled && !Store.isDemo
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
        for account in Store.accounts { await check(account) }
    }

    private func check(_ account: Account) async {
        let now = Date()
        var state = Store.activity(account) ?? ActivityState(start: now)
        do {
            let alerts = try await Store.client(for: account).activity(account: account, since: state.since(now: now))
            // A conta pode ter saído, ou os avisos desligados, enquanto o GitLab respondia.
            guard isEnabled, Store.accounts.contains(account) else { return }
            for alert in alerts where state.isNew(alert) {
                try await center.add(request(alert))
                state.record(alert)
            }
            state.checked = now
        } catch {
            // Mantém `checked` para tentar o mesmo período na próxima vez.
        }
        guard isEnabled, Store.accounts.contains(account) else { return }
        Store.setActivity(state, account)
    }

    private func request(_ alert: ActivityAlert) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.subtitle = alert.subtitle
        content.body = alert.body
        content.sound = .default
        content.threadIdentifier = alert.webURL.path()
        content.userInfo = ["link": DeepLink(alert.webURL, mrKey: alert.mrKey).url.absoluteString]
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

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["link"] as? String,
              let link = URL(string: text) else { return }
        await MainActor.run {
            guard let page = DeckService.resolve(link) else { return }
            #if os(iOS)
            UIApplication.shared.open(page)
            #else
            NSWorkspace.shared.open(page)
            #endif
        }
    }
}
