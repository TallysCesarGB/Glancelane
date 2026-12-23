import SwiftUI

@main
struct GlancelaneApp: App {
    #if os(iOS)
    @Environment(\.scenePhase) private var scenePhase
    #endif

    init() {
        Notifier.shared.start()
        #if os(iOS)
        PhoneSync.shared.start()
        #endif
    }

    var body: some Scene {
        WindowGroup { ContentView() }
        #if os(macOS)
            .defaultSize(width: 760, height: 520)
        #else
            .onChange(of: scenePhase) { if scenePhase == .background { Notifier.shared.scheduleRefresh() } }
            .backgroundTask(.appRefresh(Notifier.refreshID)) {
                await Notifier.shared.scheduleRefresh()
                await Notifier.shared.check()
            }
        #endif
    }
}

struct ContentView: View {
    @Environment(\.openURL) private var openURL
    @State private var showsAccounts = false
    #if os(macOS)
    @AppStorage(DesktopPanel.visibleKey) private var showsPanel = false
    #endif

    var body: some View {
        NavigationStack {
            DeckHost(deck: "app")
                .padding()
                .navigationTitle("Glancelane")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    #if os(macOS)
                    Toggle("Mostrar na mesa", systemImage: "menubar.dock.rectangle", isOn: $showsPanel)
                        .help("Prende o Glancelane à mesa, com cards que podem ser arrastados")
                    #endif
                    Button("Contas", systemImage: "person.crop.circle") { showsAccounts = true }
                }
        }
        .onOpenURL { url in
            if let page = DeckService.resolve(url) { openURL(page) }
        }
        .sheet(isPresented: $showsAccounts) { AccountsView() }
        #if os(macOS)
        .onChange(of: showsPanel, initial: true) { DesktopPanel.shared.setVisible(showsPanel) }
        #endif
    }
}

/// Carrega os dados de um carrossel e o mantém atualizado. Usado na janela e no painel da mesa.
struct DeckHost: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot: DeckSnapshot?
    let deck: String

    var body: some View {
        Group {
            if let snapshot {
                DeckView(snapshot: snapshot, deck: deck)
                    .animation(.snappy, value: snapshot.state)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.isInApp, true)
        .environment(\.openURL, OpenURLAction { url in
            if let page = DeckService.resolve(url) { openURL(page) }
            return .handled
        })
        .task {
            while !Task.isCancelled {
                await reload()
                try? await Task.sleep(for: .seconds(10 * 60))
            }
        }
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await reload() } } }
        .onReceive(NotificationCenter.default.publisher(for: .deckChanged)) { _ in Task { await reload() } }
    }

    private func reload() async { snapshot = await DeckService.snapshot(deck: deck) }
}
