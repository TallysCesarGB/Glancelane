import Foundation

/// Dados fictícios para testar sem conta e publicar prints sem expor projetos reais.
enum Demo {
    private static let account = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private static let site = URL(string: "https://gitlab.com")!

    private static func project(_ id: Int, _ name: String, _ group: String, _ issues: Int) -> Project {
        Project(accountID: account, remoteID: id, name: name, path: "\(group)/\(name)", webURL: site,
                openIssues: issues, lastActivity: "\(9 - id)")
    }

    static let projects = [
        project(1, "loja-api", "exemplo/loja", 12), project(2, "loja-app", "exemplo/loja", 7),
        project(3, "design-system", "exemplo", 4), project(4, "site", "exemplo", 2)
    ]

    static func board(for project: Project) -> Board {
        let progress = IssueLabel(name: "status::In progress", colorHex: "#6FA073")
        let waiting = IssueLabel(name: "status::Waiting", colorHex: "#E5191B")
        let review = IssueLabel(name: "status::Review", colorHex: "#4A84B4")
        let api = IssueLabel(name: "backend", colorHex: "#33617F")
        let bug = IssueLabel(name: "bug", colorHex: "#A8323E")

        let ana = Person(username: "ana", name: "Ana"), bia = Person(username: "bia", name: "Bia")

        func issue(_ iid: Int, _ title: String, _ labels: [IssueLabel], mine: Bool = true, open: Bool = true) -> Issue {
            Issue(iid: iid, title: title, isOpen: open, labels: labels, webURL: site, isMine: mine,
                  author: iid % 2 == 0 ? bia : ana, assignees: [mine ? ana : bia], milestone: iid > 23 ? "v1.0" : nil)
        }
        return Board(
            bays: [.open] + [progress, waiting, review].map { Bay(kind: .label($0.name), colorHex: $0.colorHex) } + [.closed],
            issues: [
                issue(31, "Permitir cupom no carrinho", [api]),
                issue(28, "Calcular frete por região", [progress, api]),
                issue(24, "Total do pedido ignora desconto", [review, bug]),
                issue(22, "Paginar lista de produtos", [review, api]),
                issue(20, "Trocar provedor de e-mail", [waiting, api], mine: false),
                issue(17, "Cadastro de clientes", [api], open: false)
            ])
    }

    static let mergeRequests: [MergeRequest] = [
        mr(52, "Calcular frete por região", "exemplo/loja/loja-api", .returned, .changesRequested, 3, 120, 18),
        mr(49, "Tela de favoritos", "exemplo/loja/loja-app", .returned, .commented, 1, 64, 9),
        mr(55, "Tokens de cor", "exemplo/design-system", .reviewRequested, .requested, 0, 31, 4),
        mr(47, "Paginar lista de produtos", "exemplo/loja/loja-api", .waitingApprovals, .readyToMerge, 0, 16, 3)
    ]

    private static func mr(_ iid: Int, _ title: String, _ path: String, _ section: MRSection, _ status: MRStatus,
                           _ threads: Int, _ additions: Int, _ deletions: Int) -> MergeRequest {
        MergeRequest(accountID: account, iid: iid, title: title, projectPath: path, webURL: site, section: section,
                     status: status, notes: threads, unresolvedThreads: threads, additions: additions,
                     deletions: deletions, updatedAt: "\(iid)")
    }
}
