import AppIntents
import SwiftUI

/// Tamanho pequeno: um assunto por vez, com setas embaixo. Não há espaço para mover cards.
struct SmallDeck: View {
    @Environment(\.isInApp) private var isInApp
    @State private var isSearching = false
    @State private var bayID: String?
    let snapshot: DeckSnapshot
    let deck: String

    private var state: DeckState { snapshot.state }
    private var next: DeckScreen { DeckScreen(rawValue: state.screen.rawValue + 1) ?? .projects }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title).font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if state.screen == .board {
                    if isInApp {
                        FilterMenu(snapshot: snapshot, deck: deck, isSearching: $isSearching)
                    } else {
                        FilterButton(count: snapshot.filter.count, deck: deck)
                    }
                }
                if DeckScreen(fixedIn: deck) == nil {
                    IconButton(icon: next.icon, label: "Ir para \(next.title)", action: .show(next), deck: deck)
                }
            }
            .frame(height: 24)
            if isInApp, state.screen == .board, isSearching || !snapshot.filter.isEmpty {
                FilterBar(snapshot: snapshot, deck: deck, isSearching: $isSearching)
            }
            switch state.screen {
            case .projects: if isInApp { allProjects } else { projects }
            case .board: if isInApp { scrollingBoard } else { board }
            case .mergeRequests: mergeRequests
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var title: String {
        switch state.screen {
        case .projects: snapshot.isDemo ? "Exemplo" : "Projetos"
        case .board: snapshot.project?.name ?? "Board"
        case .mergeRequests: "MRs"
        }
    }

    @ViewBuilder private var projects: some View {
        let perPage = 2
        let pages = max(1, (snapshot.projects.count + perPage - 1) / perPage)
        let page = min(max(0, state.projectPage), pages - 1)
        ForEach(snapshot.projects.dropFirst(page * perPage).prefix(perPage)) { row($0) }
        Spacer(minLength: 0)
        footer(page: page, count: pages) { .projectPage($0) }
    }

    private var allProjects: some View {
        AppScroll {
            LazyVStack(spacing: 4) { ForEach(snapshot.projects) { row($0) } }
        }
    }

    private func row(_ project: Project) -> some View {
            Button(intent: DeckIntent(.select(projectID: project.id), deck: deck)) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 3).fill(project.color).frame(width: 8, height: 8)
                    Text(project.name).font(.caption2.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    Badge(count: snapshot.news(in: project))
                }
                .padding(.horizontal, 7)
                .frame(height: 28)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 9))
                .contentShape(.rect)
            }
    }

    /// Uma baia por vez: para o lado troca de baia, para baixo rola as issues.
    @ViewBuilder private var scrollingBoard: some View {
        let bays = snapshot.visibleBays
        if snapshot.board == nil || bays.isEmpty {
            EmptyNote(text: "Board indisponível")
        } else {
            GeometryReader { geometry in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(bays) { bay in
                            VStack(alignment: .leading, spacing: 4) {
                                bayHeader(bay)
                                ScrollView(.vertical) {
                                    LazyVStack(alignment: .leading, spacing: 5) {
                                        ForEach(snapshot.issues(in: bay)) { issue in
                                            Link(destination: DeepLink(issue.webURL).url) {
                                                Text(issue.title).font(.caption2).lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                            }
                                            .foregroundStyle(.primary)
                                        }
                                    }
                                }
                                .scrollIndicators(.never)
                            }
                            .frame(width: geometry.size.width)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.never)
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $bayID)
            }
        }
    }

    private func bayHeader(_ bay: Bay) -> some View {
        HStack {
            BayTitle(bay: bay)
            Spacer(minLength: 0)
            Text("\(snapshot.issues(in: bay).count)").font(.title3.bold().monospacedDigit())
        }
        .frame(height: 22)
    }

    @ViewBuilder private var board: some View {
        let bays = snapshot.visibleBays
        let index = min(max(0, state.bayOffset), max(0, bays.count - 1))
        if bays.indices.contains(index) {
            let issues = snapshot.issues(in: bays[index])
            bayHeader(bays[index])
            ForEach(issues.prefix(2)) { issue in
                Text(issue.title).font(.caption2).lineLimit(1)
            }
            if issues.isEmpty { Text("Nenhuma issue").font(.caption2).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
            footer(page: index, count: bays.count) { .bayOffset($0) }
        } else {
            EmptyNote(text: "Board indisponível")
        }
    }

    @ViewBuilder private var mergeRequests: some View {
        count(.returned, "retornados", .red)
        count(.reviewRequested, "para revisar", .blue)
        Spacer(minLength: 0)
        if let first = snapshot.mergeRequests.first {
            Text(first.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func count(_ section: MRSection, _ text: String, _ color: Color) -> some View {
        let count = snapshot.mergeRequests.filter { $0.section == section }.count
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(count)").font(.title2.bold().monospacedDigit())
                .foregroundStyle(count > 0 ? color : .secondary)
            Text(text).font(.caption2)
        }
        .lineLimit(1)
    }

    private func footer(page: Int, count: Int, action: @escaping (Int) -> DeckAction) -> some View {
        HStack(spacing: 0) {
            Pager(page: page, count: count, deck: deck, action: action)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 20)
    }
}
