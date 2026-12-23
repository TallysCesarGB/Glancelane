import Foundation

/// Um aviso pronto para virar notificação.
struct ActivityAlert: Equatable {
    let id: String
    let date: Date
    let title: String
    let subtitle: String
    let body: String
    let webURL: URL
    var mrKey: String?
}

/// Issue ou MR que mudou desde a última consulta.
struct ActivityItem: Decodable {
    struct User: Decodable { let username: String; let name: String }
    struct References: Decodable { let full: String }

    let iid: Int
    let projectId: Int
    let title: String
    let webUrl: URL
    let createdAt: String
    let userNotesCount: Int?
    let author: User?
    let assignees: [User]?
    let references: References?
}

struct ActivityNote: Decodable {
    let id: Int
    let body: String
    let system: Bool
    let createdAt: String
    let author: ActivityItem.User
}

enum Activity {
    enum Kind { case issue, mergeRequest }

    /// Comentários de outras pessoas e, nas issues, a atribuição à conta. O que a própria conta fez não gera aviso.
    static func alerts(kind: Kind, item: ActivityItem, notes: [ActivityNote],
                       account: Account, since: Date) -> [ActivityAlert] {
        func isMe(_ user: ActivityItem.User) -> Bool { same(user.username, account.username) }
        let reference = item.references?.full ?? (kind == .issue ? "#\(item.iid)" : "!\(item.iid)")
        let mrKey = kind == .mergeRequest ? "\(account.id.uuidString)/\(reference)" : nil

        var alerts = notes.compactMap { note -> ActivityAlert? in
            guard !note.system, !isMe(note.author), let date = date(note.createdAt), date > since else { return nil }
            return ActivityAlert(
                id: "note-\(account.host)-\(note.id)", date: date,
                title: "\(note.author.name) comentou em \(kind == .issue ? "uma issue" : "um MR")",
                subtitle: "\(reference) · \(item.title)", body: excerpt(note.body),
                webURL: URL(string: "\(item.webUrl.absoluteString)#note_\(note.id)") ?? item.webUrl, mrKey: mrKey)
        }

        if kind == .issue, (item.assignees ?? []).contains(where: isMe),
           let (id, author, date) = assignment(item, notes, account), !isMe(author), date > since {
            alerts.append(ActivityAlert(
                id: "assigned-\(account.host)-\(id)", date: date,
                title: "\(author.name) atribuiu uma issue a @\(account.username)",
                subtitle: reference, body: item.title, webURL: item.webUrl))
        }
        return alerts.sorted { $0.date < $1.date }
    }

    /// Quem atribuiu e quando. Sem registro no histórico, a issue já nasceu atribuída.
    private static func assignment(_ item: ActivityItem, _ notes: [ActivityNote],
                                   _ account: Account) -> (id: String, author: ActivityItem.User, date: Date)? {
        let latest = notes
            .filter { $0.system && assigns($0.body, to: account.username) }
            .compactMap { note in date(note.createdAt).map { (id: "\(note.id)", author: note.author, date: $0) } }
            .max { $0.date < $1.date }
        if let latest { return latest }
        guard let author = item.author, let created = date(item.createdAt) else { return nil }
        return ("\(item.projectId)-\(item.iid)", author, created)
    }

    /// O histórico do GitLab diz "assigned to @ana and @bia and unassigned @caio".
    static func assigns(_ body: String, to username: String) -> Bool {
        guard body.hasPrefix("assigned to ") else { return false }
        let added = body.components(separatedBy: "unassigned")[0]
        return added.split(whereSeparator: { $0.isWhitespace || $0 == "," })
            .contains { $0.hasPrefix("@") && same(String($0.dropFirst()), username) }
    }

    private static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    private static func excerpt(_ body: String) -> String {
        let text = body.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.count > 200 ? text.prefix(200) + "…" : text
    }

    static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = .withInternetDateTime
        return formatter.date(from: text)
    }
}

/// O que já foi verificado em uma conta. Nada anterior a `start` gera aviso.
struct ActivityState: Codable, Equatable {
    let start: Date
    var checked: Date
    private(set) var delivered: [String] = []

    init(start: Date) {
        self.start = start
        checked = start
    }

    /// Volta 5 minutos para tolerar diferença de relógio com o servidor e, depois de muito tempo parado, só 24 horas.
    func since(now: Date) -> Date {
        max(start, checked.addingTimeInterval(-5 * 60), now.addingTimeInterval(-24 * 60 * 60))
    }

    func isNew(_ alert: ActivityAlert) -> Bool { !delivered.contains(alert.id) }

    mutating func record(_ alert: ActivityAlert) { delivered = (delivered + [alert.id]).suffix(500) }
}
