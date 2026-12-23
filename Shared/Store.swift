import Foundation
import Security

/// Dados compartilhados entre o app e o widget pelo App Group. Tokens ficam só no Keychain.
enum Store {
    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String ?? ""
    private static let defaults = UserDefaults(suiteName: appGroup) ?? .standard

    // MARK: Preferências

    private static func read<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func write<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    static var accounts: [Account] {
        get { read("accounts") ?? [] }
        set { write(newValue, "accounts") }
    }

    /// Dados fictícios: ligados sem contas ou quando a pessoa quer tirar prints.
    static var demoRequested: Bool {
        get { defaults.bool(forKey: "demo") }
        set { defaults.set(newValue, forKey: "demo") }
    }
    static var isDemo: Bool { demoRequested || accounts.isEmpty }

    /// Cada tamanho de widget e o app têm seu próprio carrossel.
    static func state(_ deck: String) -> DeckState {
        var state = read("state-\(deck)") ?? DeckState()
        if let screen = DeckScreen(fixedIn: deck) {
            state.screen = screen
            state.projectID = read("fixed-project")
        }
        return state
    }

    static func save(_ state: DeckState, deck: String) {
        write(state, "state-\(deck)")
        // Os widgets de tela fixa mostram todos o mesmo projeto.
        if DeckScreen(fixedIn: deck) != nil { write(state.projectID, "fixed-project") }
    }

    static func visibleBays(_ projectID: String) -> [String]? { read("bays-\(projectID)") }
    static func setVisibleBays(_ ids: [String], projectID: String) { write(ids, "bays-\(projectID)") }

    /// Vale para o app e os widgets, como as baias escolhidas.
    static func filter(_ projectID: String) -> IssueFilter { read("filter-\(projectID)") ?? IssueFilter() }
    static func setFilter(_ filter: IssueFilter, projectID: String) { write(filter, "filter-\(projectID)") }

    static var visibleSections: [MRSection] {
        get { read("sections") ?? MRSection.defaults }
        set { write(newValue, "sections") }
    }

    static var seenNotes: [String: Int] {
        get { read("seen") ?? [:] }
        set { write(newValue, "seen") }
    }

    static func markSeen(_ mr: MergeRequest) { seenNotes[mr.key] = mr.notes }

    // MARK: Avisos

    static func activity(_ account: Account) -> ActivityState? { read("activity-\(account.id)") }
    static func setActivity(_ state: ActivityState, _ account: Account) { write(state, "activity-\(account.id)") }
    static func resetActivity(_ account: Account) { defaults.removeObject(forKey: "activity-\(account.id)") }

    // MARK: Cache

    struct Cached<T: Codable>: Codable {
        let date: Date
        let value: T
    }

    private static func cacheURL(_ key: String) -> URL {
        let manager = FileManager.default
        let root = manager.containerURL(forSecurityApplicationGroupIdentifier: appGroup) ?? manager.temporaryDirectory
        let folder = root.appending(path: "Cache")
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "\(key).json")
    }

    static func cached<T: Codable>(_ key: String, as type: T.Type = T.self) -> Cached<T>? {
        guard let data = try? Data(contentsOf: cacheURL(key)) else { return nil }
        return try? JSONDecoder().decode(Cached<T>.self, from: data)
    }

    static func cache<T: Codable>(_ value: T, _ key: String) {
        let data = try? JSONEncoder().encode(Cached(date: .now, value: value))
        try? data?.write(to: cacheURL(key), options: .atomic)
    }

    static func clearCache() {
        try? FileManager.default.removeItem(at: cacheURL("x").deletingLastPathComponent())
    }

    // MARK: Contas

    static func add(_ account: Account, token: String) throws {
        try Keychain.save(token, account: account.id.uuidString)
        accounts.append(account)
    }

    static func remove(_ account: Account) {
        Keychain.delete(account: account.id.uuidString)
        accounts.removeAll { $0.id == account.id }
        resetActivity(account)
        clearCache()
    }

    static func client(for account: Account) throws -> GitLabClient {
        guard let token = Keychain.read(account: account.id.uuidString) else { throw GitLabError.missingToken }
        return GitLabClient(baseURL: account.baseURL, token: token)
    }
}

enum Keychain {
    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "Não foi possível salvar o token no Keychain (código \(status))." }
    }

    private static func query(_ account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "gitlab-token",
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true
        ]
        if let group = Bundle.main.object(forInfoDictionaryKey: "KeychainGroup") as? String, !group.isEmpty {
            query[kSecAttrAccessGroup as String] = group
        }
        return query
    }

    static func save(_ token: String, account: String) throws {
        delete(account: account)
        var item = query(account)
        item[kSecValueData as String] = Data(token.utf8)
        // Permite ao widget atualizar com o aparelho bloqueado, sem sincronizar o token no iCloud.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func read(account: String) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
