import Foundation

enum GitLabError: LocalizedError {
    case unauthorized
    case forbidden
    case http(Int)
    case graphQL(String)
    case missingToken

    var errorDescription: String? {
        switch self {
        case .unauthorized: "Token inválido ou expirado."
        case .forbidden: "Sem permissão. O token precisa do escopo api."
        case .http(let code): "O GitLab respondeu com erro \(code)."
        case .graphQL(let message): message
        case .missingToken: "Token não encontrado. Adicione a conta de novo."
        }
    }
}

/// Cliente mínimo: REST para projetos, board e issues; GraphQL para o estado dos revisores.
struct GitLabClient {
    let baseURL: URL
    let token: String
    /// Os testes trocam por uma sessão sem rede.
    var session = GitLabClient.defaultSession

    private static let defaultSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    // MARK: Conta e projetos

    func username() async throws -> String {
        struct User: Decodable { let username: String }
        let user: User = try await get("user")
        return user.username
    }

    func projects(accountID: UUID) async throws -> [Project] {
        struct Item: Decodable {
            let id: Int
            let name: String
            let pathWithNamespace: String
            let webUrl: URL
            let openIssuesCount: Int?
            let lastActivityAt: String?
        }
        let items: [Item] = try await getAll("projects", [
            "membership": "true", "archived": "false", "order_by": "last_activity_at"
        ], maxPages: 3)
        return items.map {
            Project(accountID: accountID, remoteID: $0.id, name: $0.name, path: $0.pathWithNamespace,
                    webURL: $0.webUrl, openIssues: $0.openIssuesCount ?? 0, lastActivity: $0.lastActivityAt ?? "")
        }
    }

    // MARK: Board

    func board(project: Project, username: String) async throws -> Board {
        async let bays = bays(project: project)
        async let issues = issues(projectID: project.remoteID, username: username)
        return try await Board(bays: [.open] + bays + [.closed], issues: issues)
    }

    private struct BoardItem: Decodable {
        struct List: Decodable {
            struct Label: Decodable { let name: String; let color: String }
            let label: Label?
            let position: Int?
        }
        let lists: [List]
    }

    /// Usa o board do projeto; se ele não tiver listas, procura nos grupos acima.
    private func bays(project: Project) async throws -> [Bay] {
        let own: [BoardItem] = try await get("projects/\(project.remoteID)/boards")
        if let bays = Self.bays(from: own) { return bays }

        var group = project.groupPath
        while !group.isEmpty {
            if let boards: [BoardItem] = try? await get("groups/\(Self.encode(group))/boards"),
               let bays = Self.bays(from: boards) {
                return bays
            }
            group = group.split(separator: "/").dropLast().joined(separator: "/")
        }
        return []
    }

    private static func bays(from boards: [BoardItem]) -> [Bay]? {
        for board in boards {
            let bays = board.lists
                .sorted { ($0.position ?? 0) < ($1.position ?? 0) }
                .compactMap(\.label)
                .map { Bay(kind: .label($0.name), colorHex: $0.color) }
            if !bays.isEmpty { return bays }
        }
        return nil
    }

    private struct IssueItem: Decodable {
        struct Label: Decodable { let name: String; let color: String }
        struct User: Decodable { let username: String; let name: String }
        struct Milestone: Decodable { let title: String }
        let iid: Int
        let title: String
        let state: String
        let labels: [Label]
        let assignees: [User]?
        let author: User?
        let milestone: Milestone?
        let webUrl: URL
    }

    private func issues(projectID: Int, username: String) async throws -> [Issue] {
        let path = "projects/\(projectID)/issues"
        let common = ["with_labels_details": "true", "order_by": "updated_at"]
        @Sendable func query(_ extra: [String: String]) -> [String: String] { common.merging(extra) { $1 } }

        // As minhas vêm em uma consulta própria para nunca ficarem de fora em projetos grandes.
        async let mine: [IssueItem] = getAll(path, query(["state": "opened", "scope": "assigned_to_me"]), maxPages: 2)
        async let all: [IssueItem] = getAll(path, query(["state": "opened", "scope": "all"]), maxPages: 2)
        async let closed: [IssueItem] = get(path, query(["state": "closed", "scope": "all", "per_page": "20"]))

        var seen = Set<Int>()
        return try await (mine + all + closed).filter { seen.insert($0.iid).inserted }.map { item in
            Issue(iid: item.iid, title: item.title, isOpen: item.state == "opened",
                  labels: item.labels.map { IssueLabel(name: $0.name, colorHex: $0.color) },
                  webURL: item.webUrl,
                  isMine: item.assignees?.contains { $0.username == username } ?? false,
                  author: item.author.map { Person(username: $0.username, name: $0.name) },
                  assignees: item.assignees?.map { Person(username: $0.username, name: $0.name) },
                  milestone: item.milestone?.title)
        }
    }

    func update(issue iid: Int, projectID: Int, change: IssueChange) async throws {
        var body: [String: String] = [:]
        if !change.add.isEmpty { body["add_labels"] = change.add.joined(separator: ",") }
        if !change.remove.isEmpty { body["remove_labels"] = change.remove.joined(separator: ",") }
        if let event = change.stateEvent { body["state_event"] = event }
        guard !body.isEmpty else { return }

        var request = URLRequest(url: restURL("projects/\(projectID)/issues/\(iid)", [:]))
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await send(request)
    }

    // MARK: Merge requests

    func mergeRequests(accountID: UUID, username: String) async throws -> [MergeRequest] {
        async let authored = nodes("authoredMergeRequests")
        async let assigned = nodes("assignedMergeRequests")
        async let reviewing = nodes("reviewRequestedMergeRequests")

        var seen = Set<String>()
        let owned = try await (authored + assigned).filter { seen.insert($0.webUrl.absoluteString).inserted }
        let ownedItems = owned.map { node in
            node.model(accountID: accountID, section: .forOwner(reviewers: node.reviewStates), myState: nil)
        }
        let reviewItems = try await reviewing.map { node in
            let state = node.state(of: username) ?? .unreviewed
            return node.model(accountID: accountID, section: .forReviewer(myState: state), myState: state)
        }
        return ownedItems + reviewItems
    }

    struct MRNode: Decodable {
        struct Reviewers: Decodable { let nodes: [Reviewer] }
        struct Reviewer: Decodable {
            struct Interaction: Decodable { let reviewState: String? }
            let username: String
            let mergeRequestInteraction: Interaction?

            var state: ReviewState {
                mergeRequestInteraction?.reviewState.flatMap(ReviewState.init(rawValue:)) ?? .unreviewed
            }
        }
        struct Diff: Decodable { let additions: Int; let deletions: Int }
        struct ProjectRef: Decodable { let fullPath: String }

        let iid: String
        let title: String
        let draft: Bool
        let webUrl: URL
        let updatedAt: String
        let detailedMergeStatus: String?
        let userNotesCount: Int?
        let resolvableDiscussionsCount: Int?
        let resolvedDiscussionsCount: Int?
        let project: ProjectRef
        let diffStatsSummary: Diff?
        let reviewers: Reviewers?

        /// A página do GitLab também ignora a revisão automática do Duo.
        var reviewStates: [ReviewState] {
            (reviewers?.nodes ?? []).filter { $0.username != "GitLabDuo" }.map(\.state)
        }

        func state(of username: String) -> ReviewState? {
            reviewers?.nodes.first { $0.username == username }?.state
        }

        func model(accountID: UUID, section: MRSection, myState: ReviewState?) -> MergeRequest {
            MergeRequest(
                accountID: accountID, iid: Int(iid) ?? 0, title: title, projectPath: project.fullPath,
                webURL: webUrl, section: section,
                status: .make(section: section, reviewers: reviewStates, myState: myState,
                              draft: draft, mergeable: detailedMergeStatus == "MERGEABLE"),
                notes: userNotesCount ?? 0,
                unresolvedThreads: max(0, (resolvableDiscussionsCount ?? 0) - (resolvedDiscussionsCount ?? 0)),
                additions: diffStatsSummary?.additions ?? 0, deletions: diffStatsSummary?.deletions ?? 0,
                updatedAt: updatedAt)
        }
    }

    private func nodes(_ field: String) async throws -> [MRNode] {
        struct Response: Decodable {
            struct Connection: Decodable { let nodes: [MRNode] }
            struct User: Decodable { let items: Connection? }
            struct Payload: Decodable { let currentUser: User? }
            struct Message: Decodable { let message: String }
            let data: Payload?
            let errors: [Message]?
        }
        let query = """
        query { currentUser { items: \(field)(state: opened, sort: UPDATED_DESC, first: 50) { nodes {
          iid title draft webUrl updatedAt detailedMergeStatus userNotesCount
          resolvableDiscussionsCount resolvedDiscussionsCount
          project { fullPath }
          diffStatsSummary { additions deletions }
          reviewers(first: 20) { nodes { username mergeRequestInteraction { reviewState } } }
        } } } }
        """
        var request = URLRequest(url: baseURL.appending(path: "api/graphql"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["query": query])
        let (data, _) = try await send(request)
        // O GraphQL já responde em camelCase, por isso não usa o decoder do REST.
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let message = response.errors?.first?.message { throw GitLabError.graphQL(message) }
        guard let user = response.data?.currentUser else { throw GitLabError.unauthorized }
        return user.items?.nodes ?? []
    }

    // MARK: Avisos

    /// Hora do servidor, porque o relógio do aparelho pode estar errado.
    func serverTime() async throws -> Date {
        let (_, response) = try await send(URLRequest(url: restURL("user", [:])))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return response.value(forHTTPHeaderField: "Date").flatMap(formatter.date) ?? .now
    }

    /// Novidades nas issues e MRs em que a conta é autora, responsável ou revisora.
    func activity(account: Account, mine: [String], since: Date) async throws -> ActivityResult {
        let after = ["updated_after": ISO8601DateFormatter().string(from: since), "order_by": "updated_at"]
        @Sendable func list(_ path: String, _ extra: [String: String]) async throws -> [ActivityItem] {
            try await getAll(path, after.merging(extra) { $1 }, maxPages: 3)
        }
        async let assignedIssues = list("issues", ["scope": "assigned_to_me"])
        async let ownIssues = list("issues", ["scope": "created_by_me"])
        async let assignedMRs = list("merge_requests", ["scope": "assigned_to_me"])
        async let ownMRs = list("merge_requests", ["scope": "created_by_me"])
        async let reviews = list("merge_requests", ["scope": "all", "reviewer_username": account.username])

        let issues: [ActivityItem] = try await assignedIssues + ownIssues
        let mrs: [ActivityItem] = try await assignedMRs + ownMRs + reviews
        var seen = Set<URL>()
        var pending: [(kind: Activity.Kind, item: ActivityItem)] = []
        for item in issues where seen.insert(item.webUrl).inserted {
            // Sem comentários, só interessa a issue que pode ter sido atribuída.
            if item.userNotesCount != 0 || Activity.isAssigned(item, to: account) { pending.append((.issue, item)) }
        }
        for item in mrs where seen.insert(item.webUrl).inserted && item.userNotesCount != 0 {
            pending.append((.mergeRequest, item))
        }

        return await withTaskGroup(of: [ActivityAlert]?.self) { group in
            func startNext() {
                guard let (kind, item) = pending.popLast() else { return }
                group.addTask {
                    guard let notes = try? await notes(kind, item, since: since) else { return nil }
                    return Activity.alerts(kind: kind, item: item, notes: notes,
                                           account: account, mine: mine, since: since)
                }
            }
            // Poucas consultas por vez, para não esbarrar no limite do GitLab.
            for _ in 0..<4 { startNext() }
            var result = ActivityResult()
            for await alerts in group {
                // Uma falha não descarta os avisos dos outros itens.
                if let alerts { result.alerts += alerts } else { result.isComplete = false }
                startNext()
            }
            result.alerts.sort { $0.date < $1.date }
            return result
        }
    }

    /// Lê do mais novo para o mais antigo e para quando sai do período.
    private func notes(_ kind: Activity.Kind, _ item: ActivityItem, since: Date) async throws -> [ActivityNote] {
        let path = "projects/\(item.projectId)/\(kind == .issue ? "issues" : "merge_requests")/\(item.iid)/notes"
        var notes: [ActivityNote] = []
        do {
            for page in 1...5 {
                let batch: [ActivityNote] = try await get(path, [
                    "order_by": "created_at", "sort": "desc", "per_page": "100", "page": "\(page)"
                ])
                notes += batch
                guard batch.count == 100, let oldest = batch.last.flatMap({ Activity.date($0.createdAt) }),
                      oldest > since else { break }
            }
        } catch GitLabError.forbidden, GitLabError.http(404) {
            // Sem acesso a este item: não adianta tentar de novo.
        }
        return notes
    }

    // MARK: HTTP

    private static let restDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    static func encode(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    /// `path` já deve vir codificado, porque caminhos de grupo usam %2F.
    private func restURL(_ path: String, _ query: [String: String]) -> URL {
        var text = baseURL.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        text += "/api/v4/\(path)"
        if !query.isEmpty {
            text += "?" + query.sorted { $0.key < $1.key }
                .map { "\($0.key)=\(Self.encode($0.value))" }.joined(separator: "&")
        }
        return URL(string: text) ?? baseURL
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        let (data, _) = try await send(URLRequest(url: restURL(path, query)))
        return try Self.restDecoder.decode(T.self, from: data)
    }

    private func getAll<T: Decodable>(_ path: String, _ query: [String: String], maxPages: Int) async throws -> [T] {
        var items: [T] = []
        for page in 1...maxPages {
            let pageQuery = query.merging(["per_page": "100", "page": "\(page)"]) { $1 }
            let (data, response) = try await send(URLRequest(url: restURL(path, pageQuery)))
            items += try Self.restDecoder.decode([T].self, from: data)
            let next = response.value(forHTTPHeaderField: "X-Next-Page") ?? ""
            if next.isEmpty { break }
        }
        return items
    }

    private func send(_ original: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = original
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GitLabError.http(0) }
        switch http.statusCode {
        case 200..<300: return (data, http)
        case 401: throw GitLabError.unauthorized
        case 403: throw GitLabError.forbidden
        default: throw GitLabError.http(http.statusCode)
        }
    }
}
