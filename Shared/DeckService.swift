import Foundation
import WidgetKit

/// Tudo o que a tela precisa, já pronto para desenhar.
struct DeckSnapshot {
    var state = DeckState()
    var projects: [Project] = []
    var project: Project?
    var board: Board?
    var visibleBayIDs: [String] = []
    var mergeRequests: [MergeRequest] = []
    var visibleSections = MRSection.defaults
    var seenNotes: [String: Int] = [:]
    var filter = IssueFilter()
    var isDemo = false
    var error: String?

    var visibleBays: [Bay] { board?.bays.filter { visibleBayIDs.contains($0.id) } ?? [] }

    /// Escolher um responsável no filtro vale mais do que o botão "Minhas".
    func issues(in bay: Bay) -> [Issue] {
        (board?.issues(in: bay, mineOnly: state.mineOnly && filter.assignee == nil) ?? []).filter(filter.matches)
    }

    func news(_ mr: MergeRequest) -> Int { mr.news(seenNotes: seenNotes[mr.key]) }

    func news(in project: Project) -> Int {
        var counted = Set<String>()
        return mergeRequests
            .filter { $0.accountID == project.accountID && $0.projectPath == project.path }
            .filter { counted.insert($0.key).inserted }
            .reduce(0) { $0 + news($1) }
    }

    /// Exemplo para a galeria de widgets.
    static var sample: DeckSnapshot {
        var sample = DeckSnapshot()
        sample.state.screen = .board
        sample.projects = Demo.projects
        sample.project = Demo.projects.first
        sample.board = sample.project.map(Demo.board(for:))
        sample.visibleBayIDs = sample.board?.defaultBayIDs ?? []
        sample.mergeRequests = Demo.mergeRequests
        sample.isDemo = true
        return sample
    }

    var mrGroups: [MRGroup] {
        MRSection.allCases.filter(visibleSections.contains).map { section in
            MRGroup(section: section, items: mergeRequests.filter { mr in
                guard mr.section == section else { return false }
                guard state.currentProjectOnly, let project else { return true }
                return mr.accountID == project.accountID && mr.projectPath == project.path
            })
        }
    }
}

extension Notification.Name {
    static let deckChanged = Notification.Name("deckChanged")
}

enum DeckService {
    private static let maxAge: TimeInterval = 10 * 60

    // MARK: Leitura

    static func snapshot(deck: String) async -> DeckSnapshot {
        let state = Store.state(deck)
        var result = DeckSnapshot(state: state, visibleSections: Store.visibleSections,
                                  seenNotes: Store.seenNotes, isDemo: Store.isDemo)
        if result.isDemo {
            result.projects = Demo.projects
            result.mergeRequests = Demo.mergeRequests
        } else {
            await loadAccounts(into: &result)
        }

        result.project = result.projects.first { $0.id == state.projectID } ?? result.projects.first
        if let project = result.project, state.screen == .board {
            do {
                let board = try await board(for: project)
                result.board = board
                result.filter = Store.filter(project.id)
                result.visibleBayIDs = Store.visibleBays(project.id) ?? board.defaultBayIDs
            } catch {
                result.error = error.localizedDescription
            }
        }
        result.error = state.error ?? result.error
        return result
    }

    private static func loadAccounts(into result: inout DeckSnapshot) async {
        typealias Loaded = (projects: [Project], mrs: [MergeRequest], error: String?)
        let loaded = await withTaskGroup(of: Loaded.self) { group in
            for account in Store.accounts {
                group.addTask {
                    async let projects = fetch("projects-\(account.id)", empty: [Project]()) {
                        try await Store.client(for: account).projects(accountID: account.id)
                    }
                    async let mrs = fetch("mrs-\(account.id)", empty: [MergeRequest]()) {
                        try await Store.client(for: account)
                            .mergeRequests(accountID: account.id, username: account.username)
                    }
                    let (p, m) = await (projects, mrs)
                    return (p.value, m.value, (p.error ?? m.error).map { "\(account.host): \($0)" })
                }
            }
            var all: [Loaded] = []
            for await item in group { all.append(item) }
            return all
        }
        result.projects = loaded.flatMap(\.projects).sorted { $0.lastActivity > $1.lastActivity }
        result.mergeRequests = loaded.flatMap(\.mrs).sorted { $0.updatedAt > $1.updatedAt }
        result.error = loaded.compactMap(\.error).first
    }

    /// Usa o cache recente; se a rede falhar, devolve o último dado salvo junto com o erro.
    private static func fetch<T: Codable>(_ key: String, empty: T,
                                          _ load: () async throws -> T) async -> (value: T, error: String?) {
        let cached = Store.cached(key, as: T.self)
        if let cached, -cached.date.timeIntervalSinceNow < maxAge { return (cached.value, nil) }
        do {
            let value = try await load()
            Store.cache(value, key)
            return (value, nil)
        } catch {
            return (cached?.value ?? empty, error.localizedDescription)
        }
    }

    /// O número muda quando o board guarda campos novos, para não reaproveitar dados incompletos.
    private static func boardKey(_ project: Project) -> String { "board2-\(project.id)" }

    private static func board(for project: Project) async throws -> Board {
        let key = boardKey(project)
        let cached = Store.cached(key, as: Board.self)
        if Store.isDemo { return cached?.value ?? Demo.board(for: project) }
        if let cached, -cached.date.timeIntervalSinceNow < maxAge { return cached.value }
        do {
            guard let account = Store.accounts.first(where: { $0.id == project.accountID }) else {
                throw GitLabError.missingToken
            }
            let board = try await Store.client(for: account).board(project: project, username: account.username)
            Store.cache(board, key)
            return board
        } catch {
            if let cached { return cached.value }
            throw error
        }
    }

    // MARK: Ações

    /// As telas ouvem este aviso, então ele sempre sai na thread principal.
    private static func notifyChange() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: .deckChanged, object: nil) }
    }

    /// Valida um link do widget, zera o número do MR e devolve a página para abrir.
    static func resolve(_ url: URL) -> URL? {
        let hosts = Store.isDemo ? ["gitlab.com"] : Store.accounts.map { $0.host.lowercased() }
        guard let link = DeepLink(url, allowedHosts: Set(hosts)) else { return nil }
        let mrs = Store.isDemo ? Demo.mergeRequests : Store.accounts
            .flatMap { Store.cached("mrs-\($0.id)", as: [MergeRequest].self)?.value ?? [] }
        if let mr = mrs.first(where: { $0.key == link.mrKey }) {
            Store.markSeen(mr)
            notifyChange()
            WidgetCenter.shared.reloadAllTimelines()
        }
        return link.webURL
    }

    static func perform(_ action: DeckAction, deck: String) async {
        var state = Store.state(deck)
        state.reduce(action)

        switch action {
        case .refresh:
            if !Store.isDemo { Store.clearCache() }
        case .toggleSection(let section):
            var sections = Store.visibleSections
            if sections.contains(section) { sections.removeAll { $0 == section } } else { sections.append(section) }
            Store.visibleSections = sections
        case .setFilter(let projectID, let filter):
            Store.setFilter(filter, projectID: projectID)
        case .toggleBay(let id):
            await toggleBay(id, state: state)
        case .move(let iid, let bayID):
            do {
                try await move(issue: iid, to: bayID, state: state)
            } catch {
                state.error = "A issue #\(iid) não foi movida. \(error.localizedDescription)"
            }
        default: break
        }

        if case .move = action {
            // A pessoa pode ter navegado enquanto o GitLab respondia; mantém a tela atual dela.
            let error = state.error
            state = Store.state(deck)
            state.reduce(action)
            state.error = error
        }
        Store.save(state, deck: deck)
        notifyChange()
        switch action {
        case .move, .toggleBay, .toggleSection, .setFilter, .refresh: WidgetCenter.shared.reloadAllTimelines()
        case .select where DeckScreen(fixedIn: deck) != nil: WidgetCenter.shared.reloadAllTimelines()
        default: break
        }
    }

    private static func currentProject(_ state: DeckState) -> Project? {
        let projects = Store.isDemo ? Demo.projects : Store.accounts
            .flatMap { Store.cached("projects-\($0.id)", as: [Project].self)?.value ?? [] }
            .sorted { $0.lastActivity > $1.lastActivity }
        return projects.first { $0.id == state.projectID } ?? projects.first
    }

    private static func toggleBay(_ id: String, state: DeckState) async {
        guard let project = currentProject(state), let board = try? await board(for: project) else { return }
        var ids = Store.visibleBays(project.id) ?? board.defaultBayIDs
        if ids.contains(id) { ids.removeAll { $0 == id } } else { ids.append(id) }
        Store.setVisibleBays(ids, projectID: project.id)
    }

    /// Só atualiza a tela depois que o GitLab confirma.
    private static func move(issue iid: Int, to bayID: String, state: DeckState) async throws {
        guard let project = currentProject(state) else { return }
        var board = try await board(for: project)
        guard let issue = board.issues.first(where: { $0.iid == iid }),
              let bay = board.bays.first(where: { $0.id == bayID }) else { return }
        let change = board.change(for: issue, to: bay)
        guard !change.isEmpty else { return }

        if !Store.isDemo {
            guard let account = Store.accounts.first(where: { $0.id == project.accountID }) else {
                throw GitLabError.missingToken
            }
            try await Store.client(for: account).update(issue: iid, projectID: project.remoteID, change: change)
        }
        board.apply(change, to: iid)
        Store.cache(board, boardKey(project))
    }
}
