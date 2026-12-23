import Foundation

enum DeckScreen: Int, Codable, CaseIterable {
    case projects, board, mergeRequests

    var title: String {
        switch self {
        case .projects: "Projetos"
        case .board: "Board"
        case .mergeRequests: "Merge requests"
        }
    }

    /// Widgets com tela fixa levam a tela no nome do carrossel, como "widget-large#1".
    /// Empilhados na Tela de Início, deslizar entre eles faz o papel do carrossel.
    static func deckName(_ base: String, fixedOn screen: DeckScreen?) -> String {
        screen.map { "\(base)#\($0.rawValue)" } ?? base
    }

    init?(fixedIn deck: String) {
        let parts = deck.split(separator: "#")
        guard parts.count == 2, let value = Int(parts[1]) else { return nil }
        self.init(rawValue: value)
    }

    var icon: String {
        switch self {
        case .projects: "folder"
        case .board: "rectangle.split.3x1"
        case .mergeRequests: "arrow.triangle.pull"
        }
    }
}

enum DeckPanel: Codable, Hashable {
    case bays
    case sections
    case filters
    case filter(FilterField)
    case move(issue: Int)
}

/// Tudo o que um toque pode fazer. Viaja como JSON dentro do `DeckIntent`.
enum DeckAction: Codable, Hashable {
    case show(DeckScreen)
    case select(projectID: String)
    case projectPage(Int)
    case mineOnly(Bool)
    case bayOffset(Int)
    case mrPage(Int)
    case currentProjectOnly(Bool)
    case open(DeckPanel)
    case panelPage(Int)
    case closePanel
    case toggleBay(id: String)
    case toggleSection(MRSection)
    case move(issue: Int, bayID: String)
    case setFilter(projectID: String, IssueFilter)
    case refresh
}

struct DeckState: Codable, Hashable {
    var screen = DeckScreen.projects
    var projectID: String?
    var projectPage = 0
    var mineOnly = true
    var bayOffset = 0
    var mrPage = 0
    var currentProjectOnly = false
    var panel: DeckPanel?
    var panelPage: Int?
    /// Sentido da última troca de tela, para animar o carrossel.
    var movingDown = true
    var error: String?

    /// Parte pura das ações; o que mexe em rede ou preferências fica no `DeckService`.
    mutating func reduce(_ action: DeckAction) {
        error = nil
        switch action {
        case .show(let next):
            movingDown = next.rawValue >= screen.rawValue
            screen = next
            panel = nil
        case .select(let id):
            projectID = id
            bayOffset = 0
            mrPage = 0
            movingDown = true
            screen = .board
        case .projectPage(let page): projectPage = page
        case .mineOnly(let value): mineOnly = value
        case .bayOffset(let offset): bayOffset = offset
        case .mrPage(let page): mrPage = page
        case .currentProjectOnly(let value):
            currentProjectOnly = value
            mrPage = 0
        case .open(let next):
            panel = next
            panelPage = nil
        case .panelPage(let page): panelPage = page
        case .closePanel, .move: panel = nil
        case .toggleBay, .setFilter: bayOffset = 0
        case .toggleSection: mrPage = 0
        case .refresh: break
        }
    }
}
