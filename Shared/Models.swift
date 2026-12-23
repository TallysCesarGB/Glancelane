import Foundation

/// Uma conta em qualquer instância do GitLab (gitlab.com, universidade, empresa...).
struct Account: Codable, Identifiable, Hashable {
    var id = UUID()
    var baseURL: URL
    var username: String

    var host: String { baseURL.host() ?? baseURL.absoluteString }
}

struct Project: Codable, Identifiable, Hashable {
    let accountID: UUID
    let remoteID: Int
    let name: String
    let path: String
    let webURL: URL
    let openIssues: Int
    let lastActivity: String

    var id: String { "\(accountID.uuidString)-\(remoteID)" }

    /// O GitLab escolhe a cor do avatar pelo ID, entre sete.
    var colorIndex: Int { remoteID % 7 }

    /// "grupo/subgrupo" para "grupo/subgrupo/projeto".
    var groupPath: String { path.split(separator: "/").dropLast().joined(separator: "/") }

    var initials: String {
        let words = name.split { !$0.isLetter && !$0.isNumber }
        let letters = words.count > 1 ? words.prefix(2).compactMap(\.first) : Array(name.prefix(2))
        return String(letters).uppercased()
    }
}

/// Uma coluna do board. Open e Closed não vêm na API de listas; são montadas pelo app.
struct Bay: Codable, Identifiable, Hashable {
    enum Kind: Codable, Hashable {
        case open
        case label(String)
        case closed
    }

    let kind: Kind
    let colorHex: String

    var id: String {
        switch kind {
        case .open: "open"
        case .label(let name): "label:\(name)"
        case .closed: "closed"
        }
    }

    /// Mostra "Review" para a label com escopo "status::Review".
    var title: String {
        switch kind {
        case .open: "Open"
        case .label(let name): name.components(separatedBy: "::").last ?? name
        case .closed: "Closed"
        }
    }

    static let open = Bay(kind: .open, colorHex: "#57555C")
    static let closed = Bay(kind: .closed, colorHex: "#57555C")
}

struct IssueLabel: Codable, Hashable {
    let name: String
    let colorHex: String
}

struct Person: Codable, Hashable {
    let username: String
    let name: String
}

struct Issue: Codable, Identifiable, Hashable {
    let iid: Int
    let title: String
    var isOpen: Bool
    var labels: [IssueLabel]
    let webURL: URL
    let isMine: Bool
    var author: Person?
    var assignees: [Person]?
    var milestone: String?

    var id: Int { iid }
}

enum FilterField: String, Codable, CaseIterable {
    case assignee, author, label, milestone

    var title: String {
        switch self {
        case .assignee: "Responsável"
        case .author: "Autor"
        case .label: "Label"
        case .milestone: "Milestone"
        }
    }
}

struct FilterOption: Hashable {
    let title: String
    let value: String
    var colorHex: String?
}

/// Filtros do board. Todos precisam bater, como na busca do GitLab.
struct IssueFilter: Codable, Hashable {
    /// Valor para "sem responsável" ou "sem milestone".
    static let none = "\u{0}none"

    var text = ""
    var assignee: String?
    var author: String?
    var milestone: String?
    var labels: [String] = []

    var count: Int { (text.isEmpty ? 0 : 1) + [assignee, author, milestone].compactMap { $0 }.count + labels.count }
    var isEmpty: Bool { count == 0 }

    func isOn(_ field: FilterField, _ value: String) -> Bool {
        switch field {
        case .assignee: assignee == value
        case .author: author == value
        case .milestone: milestone == value
        case .label: labels.contains(value)
        }
    }

    /// Escolher de novo a opção marcada tira o filtro.
    mutating func toggle(_ field: FilterField, _ value: String) {
        let next = isOn(field, value) ? nil : value
        switch field {
        case .assignee: assignee = next
        case .author: author = next
        case .milestone: milestone = next
        case .label: if next == nil { labels.removeAll { $0 == value } } else { labels.append(value) }
        }
    }

    func matches(_ issue: Issue) -> Bool {
        let query = text.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty, !issue.title.localizedStandardContains(query), "#\(issue.iid)" != query, "\(issue.iid)" != query {
            return false
        }
        if let assignee {
            let people = issue.assignees ?? []
            guard assignee == Self.none ? people.isEmpty : people.contains(where: { $0.username == assignee }) else { return false }
        }
        if let author, issue.author?.username != author { return false }
        if let milestone, issue.milestone != (milestone == Self.none ? nil : milestone) { return false }
        return Set(labels).isSubset(of: issue.labels.map(\.name))
    }
}

struct Board: Codable, Hashable {
    var bays: [Bay]
    var issues: [Issue]

    /// Opções de filtro tiradas das issues carregadas. As labels mais usadas vêm primeiro.
    func options(_ field: FilterField) -> [FilterOption] {
        func people(_ list: [Person]) -> [FilterOption] {
            Set(list).sorted { ($0.name.lowercased(), $0.username) < ($1.name.lowercased(), $1.username) }
                .map { FilterOption(title: $0.name, value: $0.username) }
        }
        switch field {
        case .assignee:
            return [FilterOption(title: "Ninguém", value: IssueFilter.none)] + people(issues.flatMap { $0.assignees ?? [] })
        case .author:
            return people(issues.compactMap(\.author))
        case .milestone:
            return [FilterOption(title: "Nenhum", value: IssueFilter.none)]
                + Set(issues.compactMap(\.milestone)).sorted().map { FilterOption(title: $0, value: $0) }
        case .label:
            let uses = Dictionary(grouping: issues.flatMap(\.labels), by: \.name)
            return uses.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }
                .map { FilterOption(title: $0.key, value: $0.key, colorHex: $0.value.first?.colorHex) }
        }
    }

    private var listLabels: Set<String> {
        Set(bays.compactMap { if case .label(let name) = $0.kind { name } else { nil } })
    }

    func issues(in bay: Bay, mineOnly: Bool) -> [Issue] {
        let lists = listLabels
        return issues.filter { issue in
            guard !mineOnly || issue.isMine else { return false }
            let names = Set(issue.labels.map(\.name))
            switch bay.kind {
            case .open: return issue.isOpen && names.isDisjoint(with: lists)
            case .label(let name): return issue.isOpen && names.contains(name)
            case .closed: return !issue.isOpen
            }
        }
    }

    /// O que precisa mudar na issue para ela aparecer em `target`.
    func change(for issue: Issue, to target: Bay) -> IssueChange {
        let current = issue.labels.map(\.name).filter(listLabels.contains)
        switch target.kind {
        case .open:
            return IssueChange(remove: current, stateEvent: issue.isOpen ? nil : "reopen")
        case .label(let name):
            return IssueChange(add: issue.labels.contains { $0.name == name } ? [] : [name],
                               remove: current.filter { $0 != name },
                               stateEvent: issue.isOpen ? nil : "reopen")
        case .closed:
            return IssueChange(stateEvent: issue.isOpen ? "close" : nil)
        }
    }

    mutating func apply(_ change: IssueChange, to iid: Int) {
        guard let index = issues.firstIndex(where: { $0.iid == iid }) else { return }
        issues[index].labels.removeAll { change.remove.contains($0.name) }
        for name in change.add {
            let color = bays.first { $0.kind == .label(name) }?.colorHex ?? "#57555C"
            issues[index].labels.append(IssueLabel(name: name, colorHex: color))
        }
        if let event = change.stateEvent { issues[index].isOpen = event == "reopen" }
        // A lista vem por data de atualização; no topo, o card movido não some atrás do "+N".
        issues.insert(issues.remove(at: index), at: 0)
    }

    /// Baias exibidas enquanto a pessoa não escolhe: Open, em andamento e review.
    var defaultBayIDs: [String] {
        let words = ["progress", "andamento", "doing", "fazendo", "review", "revis"]
        let labels = bays.filter { if case .label = $0.kind { true } else { false } }
        let matches = labels.filter { bay in words.contains { bay.title.lowercased().contains($0) } }
        let chosen = matches.isEmpty ? Array(labels.prefix(2)) : matches
        return [Bay.open.id] + chosen.map(\.id)
    }
}

struct IssueChange: Equatable {
    var add: [String] = []
    var remove: [String] = []
    var stateEvent: String?

    var isEmpty: Bool { add.isEmpty && remove.isEmpty && stateEvent == nil }
}
