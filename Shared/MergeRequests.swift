import Foundation

enum ReviewState: String, Codable {
    case unreviewed = "UNREVIEWED"
    case reviewed = "REVIEWED"
    case requestedChanges = "REQUESTED_CHANGES"
    case approved = "APPROVED"
    case unapproved = "UNAPPROVED"
    case reviewStarted = "REVIEW_STARTED"

    var needsAuthor: Bool { self == .reviewed || self == .requestedChanges }
}

/// As mesmas seções da página de merge requests do GitLab, na mesma ordem.
enum MRSection: String, Codable, CaseIterable, Identifiable {
    case returned, reviewRequested, yours, waitingAuthor, waitingApprovals, approvedByYou, approvedByOthers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .returned: "Returned to you"
        case .reviewRequested: "Review requested"
        case .yours: "Your merge requests"
        case .waitingAuthor: "Waiting for author or assignee"
        case .waitingApprovals: "Waiting for approvals"
        case .approvedByYou: "Approved by you"
        case .approvedByOthers: "Approved by others"
        }
    }

    static let defaults: [MRSection] = [.returned, .reviewRequested, .yours, .waitingApprovals]

    /// Regra para MRs em que a pessoa é autora ou responsável.
    static func forOwner(reviewers: [ReviewState]) -> MRSection {
        if reviewers.isEmpty { return .yours }
        if reviewers.contains(where: \.needsAuthor) { return .returned }
        if reviewers.allSatisfy({ $0 == .approved }) { return .approvedByOthers }
        return .waitingApprovals
    }

    /// Regra para MRs em que a pessoa é revisora.
    static func forReviewer(myState: ReviewState) -> MRSection {
        switch myState {
        case .unreviewed, .unapproved, .reviewStarted: .reviewRequested
        case .reviewed, .requestedChanges: .waitingAuthor
        case .approved: .approvedByYou
        }
    }
}

enum MRStatus: String, Codable {
    case changesRequested, commented, draft, reviewersNeeded, requested, reviewStarted, waiting, approved, readyToMerge

    var title: String {
        switch self {
        case .changesRequested: "Changes requested"
        case .commented: "Reviewer commented"
        case .draft: "Draft"
        case .reviewersNeeded: "Reviewers needed"
        case .requested: "Requested"
        case .reviewStarted: "Review started"
        case .waiting: "Waiting for approvals"
        case .approved: "Approved"
        case .readyToMerge: "Ready to merge"
        }
    }

    static func make(section: MRSection, reviewers: [ReviewState], myState: ReviewState?,
                     draft: Bool, mergeable: Bool) -> MRStatus {
        switch section {
        case .returned:
            return reviewers.contains(.requestedChanges) ? .changesRequested : .commented
        case .waitingAuthor:
            return myState == .requestedChanges ? .changesRequested : .commented
        case .reviewRequested:
            return myState == .reviewStarted ? .reviewStarted : .requested
        case .yours:
            return draft ? .draft : .reviewersNeeded
        case .waitingApprovals:
            return mergeable ? .readyToMerge : .waiting
        case .approvedByYou, .approvedByOthers:
            return mergeable ? .readyToMerge : .approved
        }
    }
}

struct MergeRequest: Codable, Identifiable, Hashable {
    let accountID: UUID
    let iid: Int
    let title: String
    let projectPath: String
    let webURL: URL
    let section: MRSection
    let status: MRStatus
    let notes: Int
    let unresolvedThreads: Int
    let additions: Int
    let deletions: Int
    let updatedAt: String

    /// Identifica o MR sem a seção, para guardar o que já foi visto.
    var key: String { "\(accountID.uuidString)/\(projectPath)!\(iid)" }
    var id: String { "\(section.rawValue):\(key)" }

    var projectName: String { projectPath.split(separator: "/").last.map(String.init) ?? projectPath }

    /// Número vermelho: comentários novos desde a última abertura pelo widget.
    /// Se o MR nunca foi aberto por aqui, conta as conversas não resolvidas.
    func news(seenNotes: Int?) -> Int {
        if let seenNotes { return max(0, notes - seenNotes) }
        return section == .returned ? max(1, unresolvedThreads) : unresolvedThreads
    }
}

struct MRGroup: Identifiable, Hashable {
    let section: MRSection
    let items: [MergeRequest]
    var id: String { section.rawValue }
}

enum MRPager {
    static let headerHeight = 32.0
    static let rowHeight = 40.0

    /// Divide as seções em páginas que cabem na altura do widget, que não tem rolagem.
    static func pages(_ groups: [MRGroup], height: Double) -> [[MRGroup]] {
        var pages: [[MRGroup]] = [[]]
        var used = 0.0
        for group in groups {
            var rest = group.items
            repeat {
                if used > 0, used + headerHeight + (rest.isEmpty ? 0 : rowHeight) > height {
                    pages.append([])
                    used = 0
                }
                let fit = max(1, Int((height - used - headerHeight) / rowHeight))
                let slice = Array(rest.prefix(fit))
                rest.removeFirst(slice.count)
                pages[pages.count - 1].append(MRGroup(section: group.section, items: slice))
                used += headerHeight + Double(slice.count) * rowHeight
            } while !rest.isEmpty
        }
        return pages
    }
}
