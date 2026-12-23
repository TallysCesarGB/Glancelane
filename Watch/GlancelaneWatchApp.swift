import SwiftUI

@main
struct GlancelaneWatchApp: App {
    var body: some Scene {
        WindowGroup { WatchDeckView() }
    }
}

/// As mesmas três telas, trocadas com a Digital Crown.
struct WatchDeckView: View {
    @StateObject private var sync = WatchSync()
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot = DeckSnapshot()
    @State private var screen = DeckScreen.projects
    @State private var moving: Issue?
    private let deck = "watch"

    var body: some View {
        TabView(selection: $screen) {
            NavigationStack { projects.navigationTitle("Projetos") }.tag(DeckScreen.projects)
            NavigationStack { board.navigationTitle(snapshot.project?.name ?? "Board") }.tag(DeckScreen.board)
            NavigationStack { mergeRequests.navigationTitle("MRs") }.tag(DeckScreen.mergeRequests)
        }
        .tabViewStyle(.verticalPage)
        .task { await reload() }
        .onChange(of: screen) { if screen != snapshot.state.screen { perform(.show(screen)) } }
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await reload() } } }
        .onReceive(NotificationCenter.default.publisher(for: .deckChanged)) { _ in Task { await reload() } }
        .confirmationDialog("Mover para", isPresented: Binding { moving != nil } set: { if !$0 { moving = nil } },
                            presenting: moving) { issue in
            ForEach(targets(for: issue)) { bay in
                Button(bay.title) { perform(.move(issue: issue.iid, bayID: bay.id)) }
            }
        }
    }

    private var projects: some View {
        List {
            if let error = snapshot.error { Text(error).font(.caption2).foregroundStyle(.orange) }
            ForEach(snapshot.projects) { project in
                Button { perform(.select(projectID: project.id)) } label: {
                    HStack {
                        Text(project.name).lineLimit(2)
                        Spacer()
                        Badge(count: snapshot.news(in: project))
                    }
                }
            }
            Section {
                Button("Buscar contas do iPhone") { sync.requestAccounts() }
            } footer: {
                Text(sync.message ?? (snapshot.isDemo ? "Mostrando dados de exemplo." : ""))
            }
        }
    }

    private var board: some View {
        List {
            Toggle("Só minhas", isOn: Binding { snapshot.state.mineOnly } set: { perform(.mineOnly($0)) })
            if let error = snapshot.error { Text(error).font(.caption2).foregroundStyle(.orange) }
            ForEach(snapshot.board?.bays.filter { snapshot.visibleBayIDs.contains($0.id) } ?? []) { bay in
                Section {
                    ForEach(snapshot.board?.issues(in: bay, mineOnly: snapshot.state.mineOnly) ?? []) { issue in
                        Button { moving = issue } label: {
                            VStack(alignment: .leading) {
                                Text(issue.title).font(.caption).lineLimit(3)
                                Text(verbatim: "#\(issue.iid)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityHint("Mover para outra baia")
                    }
                } header: { BayTitle(bay: bay) }
            }
        }
    }

    private var mergeRequests: some View {
        List {
            Toggle("Só o projeto atual", isOn: Binding { snapshot.state.currentProjectOnly }
                   set: { perform(.currentProjectOnly($0)) })
            ForEach(snapshot.mrGroups.filter { !$0.items.isEmpty }) { group in
                Section(group.section.title) {
                    ForEach(group.items) { mr in
                        HStack {
                            MergeRequestText(mr: mr)
                            Spacer(minLength: 2)
                            Badge(count: snapshot.news(mr))
                        }
                    }
                }
            }
        }
    }

    private func targets(for issue: Issue) -> [Bay] {
        guard let board = snapshot.board else { return [] }
        return board.bays.filter { !board.issues(in: $0, mineOnly: false).contains(issue) }
    }

    private func perform(_ action: DeckAction) { Task { await DeckService.perform(action, deck: deck) } }

    private func reload() async {
        snapshot = await DeckService.snapshot(deck: deck)
        screen = snapshot.state.screen
    }
}
