import SwiftUI

/// Botão de filtros do board, com as opções tiradas das issues carregadas. Só no app: widgets não abrem menus.
struct FilterMenu: View {
    let snapshot: DeckSnapshot
    let deck: String
    @Binding var isSearching: Bool

    private var filter: IssueFilter { snapshot.filter }

    var body: some View {
        Menu {
            Button("Buscar no título", systemImage: "magnifyingglass") { isSearching = true }
            Divider()
            options(.assignee, "person")
            options(.author, "pencil")
            options(.label, "tag")
            options(.milestone, "diamond")
            if !filter.isEmpty {
                Divider()
                Button("Limpar filtros", systemImage: "xmark", role: .destructive) {
                    isSearching = false
                    apply { $0 = IssueFilter() }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.caption.weight(.semibold))
                .foregroundStyle(filter.isEmpty ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                .frame(width: 28, height: 28)
                .contentShape(.rect)
                .controlSurface(.circle, fallback: 0)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(filter.isEmpty ? "Filtrar issues" : "Filtrar issues, \(filter.count) ativos")
    }

    private func options(_ field: FilterField, _ icon: String) -> some View {
        Menu(field.title, systemImage: icon) {
            ForEach(snapshot.board?.options(field) ?? [], id: \.value) { option in
                Toggle(option.title, isOn: Binding { filter.isOn(field, option.value) } set: { _ in
                    apply { $0.toggle(field, option.value) }
                })
            }
        }
    }

    private func apply(_ change: (inout IssueFilter) -> Void) { snapshot.updateFilter(deck: deck, change) }
}

/// Filtros ativos, um por etiqueta, como na busca do GitLab.
struct FilterBar: View {
    let snapshot: DeckSnapshot
    let deck: String
    @Binding var isSearching: Bool
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var filter: IssueFilter { snapshot.filter }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                if isSearching || !filter.text.isEmpty { search }
                if let value = filter.assignee { token("Responsável", name(value)) { $0.assignee = nil } }
                if let value = filter.author { token("Autor", name(value)) { $0.author = nil } }
                ForEach(filter.labels, id: \.self) { label in
                    token("Label", label) { $0.labels.removeAll { $0 == label } }
                }
                if let value = filter.milestone {
                    token("Milestone", value == IssueFilter.none ? "Nenhum" : value) { $0.milestone = nil }
                }
            }
        }
        .frame(height: 24)
        .onAppear { text = filter.text }
        .onChange(of: filter.text) { if !isFocused { text = filter.text } }
        .task(id: text) {
            guard text != filter.text else { return }
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { snapshot.updateFilter(deck: deck) { $0.text = text } }
        }
    }

    private var search: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Buscar", text: $text).textFieldStyle(.plain).focused($isFocused).frame(width: 110)
            close("Fechar busca") {
                text = ""
                isSearching = false
                snapshot.updateFilter(deck: deck) { $0.text = "" }
            }
        }
        .modifier(Token())
        .onAppear { if isSearching { isFocused = true } }
    }

    private func token(_ field: String, _ value: String, remove: @escaping (inout IssueFilter) -> Void) -> some View {
        HStack(spacing: 4) {
            Text(field).foregroundStyle(.secondary)
            Text(value).fontWeight(.semibold)
            close("Remover filtro \(field) \(value)") { snapshot.updateFilter(deck: deck, remove) }
        }
        .lineLimit(1)
        .modifier(Token())
    }

    private func close(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).frame(width: 16, height: 20).contentShape(.rect)
        }
        .accessibilityLabel(label)
    }

    private func name(_ username: String) -> String {
        if username == IssueFilter.none { return "Ninguém" }
        let people = (snapshot.board?.issues ?? []).flatMap { ($0.assignees ?? []) + [$0.author].compactMap { $0 } }
        return people.first { $0.username == username }?.name ?? username
    }

    private struct Token: ViewModifier {
        func body(content: Content) -> some View {
            content.font(.caption2).padding(.leading, 8).padding(.trailing, 4).frame(height: 24)
                .background(.quaternary, in: .capsule)
        }
    }
}

extension DeckSnapshot {
    func updateFilter(deck: String, _ change: (inout IssueFilter) -> Void) {
        guard let project else { return }
        var next = filter
        change(&next)
        let action = DeckAction.setFilter(projectID: project.id, next)
        Task { await DeckService.perform(action, deck: deck) }
    }
}
