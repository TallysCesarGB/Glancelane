import AppIntents
import SwiftUI

struct ProjectsPage: View {
    @Environment(\.isInApp) private var isInApp
    let snapshot: DeckSnapshot
    let deck: String
    let metrics: DeckMetrics

    var body: some View {
        let pages = max(1, Int((Double(snapshot.projects.count) / Double(metrics.projects)).rounded(.up)))
        let page = min(max(0, snapshot.state.projectPage), pages - 1)
        let visible = isInApp ? snapshot.projects[...]
            : snapshot.projects.dropFirst(page * metrics.projects).prefix(metrics.projects)

        VStack(spacing: 6) {
            PageHeader(title: snapshot.isDemo ? "Projetos (exemplo)" : "Projetos") {
                if !isInApp { Pager(page: page, count: pages, deck: deck) { .projectPage($0) } }
                IconButton(icon: "arrow.clockwise", label: "Atualizar", action: .refresh, deck: deck)
            }
            if visible.isEmpty {
                EmptyNote(text: "Nenhum projeto encontrado")
            } else {
                AppScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: metrics.projectColumns),
                              spacing: 6) {
                        ForEach(Array(visible)) { row($0) }
                    }
                }
            }
        }
    }

    private func row(_ project: Project) -> some View {
        Button(intent: DeckIntent(.select(projectID: project.id), deck: deck)) {
            HStack(spacing: 8) {
                Text(project.initials)
                    .font(.caption2.bold())
                    .foregroundStyle(project.color)
                    .frame(width: 30, height: 30)
                    .background(project.color.opacity(0.22), in: .rect(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 1) {
                    Text(project.name).font(.caption.weight(.semibold))
                    Text("\(project.groupPath) · \(project.openIssues) issues")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Badge(count: snapshot.news(in: project))
            }
            .padding(.horizontal, 8)
            .frame(height: metrics.projectRow)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
            .overlay {
                // Com tela fixa, tocar não abre o board aqui; a borda mostra qual projeto os outros widgets usam.
                if DeckScreen(fixedIn: deck) != nil, project.id == snapshot.project?.id {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(project.color, lineWidth: 1.5)
                }
            }
            .contentShape(.rect)
        }
    }
}

struct BoardPage: View {
    @Environment(\.isInApp) private var isInApp
    @Environment(\.openURL) private var openURL
    @State private var moving: Set<Int> = []
    /// Volta a nil sozinho quando o gesto termina ou é cancelado.
    @GestureState private var gestureDrag: CardDrag?
    /// Usado no iOS 18 ou mais recente, em que o gesto vem do UIKit.
    @State private var heldDrag: CardDrag?
    private var drag: CardDrag? { gestureDrag ?? heldDrag }

    private struct CardDrag {
        let issue: Issue
        let bay: Bay
        /// Nil enquanto o card só foi segurado, sem sair do lugar.
        let location: CGPoint?
    }

    @State private var isSearching = false
    /// Primeira baia à vista, movida pela rolagem ou pelas setas.
    @State private var leadingBayID: String?

    private static let space = "board"
    private static let spacing = 6.0
    let snapshot: DeckSnapshot
    let deck: String
    let metrics: DeckMetrics

    var body: some View {
        let mine = snapshot.state.mineOnly
        let bays = snapshot.visibleBays
        let last = max(0, bays.count - metrics.bays)
        let current = isInApp ? bays.firstIndex { $0.id == leadingBayID } ?? 0 : snapshot.state.bayOffset
        let offset = min(max(0, current), last)

        VStack(spacing: 6) {
            PageHeader(title: snapshot.project?.name ?? "Board") {
                if last > 0 {
                    step(to: max(0, offset - 1), in: bays, "chevron.left", "Baias anteriores")
                    step(to: min(last, offset + 1), in: bays, "chevron.right", "Próximas baias")
                }
                if snapshot.filter.assignee == nil {
                    ChipButton(title: mine ? "Minhas" : "Todas", hint: "Alterna entre as minhas issues e todas",
                               action: .mineOnly(!mine), deck: deck)
                }
                if isInApp {
                    FilterMenu(snapshot: snapshot, deck: deck, isSearching: $isSearching)
                } else {
                    FilterButton(count: snapshot.filter.count, deck: deck)
                }
                IconButton(icon: "gearshape", label: "Escolher baias", action: .open(.bays), deck: deck)
            }
            if isInApp, isSearching || !snapshot.filter.isEmpty {
                FilterBar(snapshot: snapshot, deck: deck, isSearching: $isSearching)
            }
            if snapshot.board == nil || bays.isEmpty {
                EmptyNote(text: snapshot.board == nil ? "Board indisponível" : "Escolha as baias na engrenagem")
            } else if isInApp {
                GeometryReader { scrollingBoard(bays, size: $0.size) }
            } else {
                HStack(alignment: .top, spacing: Self.spacing) {
                    ForEach(bays.dropFirst(offset).prefix(metrics.bays)) { bay in
                        column(bay) { cards(in: bay) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func step(to index: Int, in bays: [Bay], _ icon: String, _ label: String) -> some View {
        if isInApp {
            Button { withAnimation(.snappy) { leadingBayID = bays[index].id } } label: { IconLabel(icon: icon) }
                .accessibilityLabel(label)
        } else {
            IconButton(icon: icon, label: label, action: .bayOffset(index), deck: deck)
        }
    }

    // MARK: App: rolagem e arraste

    private func scrollingBoard(_ bays: [Bay], size: CGSize) -> some View {
        let shown = Double(min(metrics.bays, bays.count))
        let width = max(0, (size.width - Self.spacing * (shown - 1)) / shown)
        let target = drag?.location.flatMap { bay(at: $0, in: bays, width: width, size: size) }

        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Self.spacing) {
                ForEach(bays) { bay in
                    column(bay) {
                        ScrollView(.vertical) {
                            LazyVStack(spacing: metrics.isCompact ? 4 : 5) {
                                ForEach(snapshot.issues(in: bay)) { issue in
                                    draggableCard(issue, in: bay, bays: bays, width: width, size: size)
                                }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                    .overlay {
                        if let drag, target == bay, drag.bay != bay {
                            RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: bay.colorHex), lineWidth: 2)
                        }
                    }
                    .frame(width: width)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.never)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $leadingBayID, anchor: .leading)
        .scrollDisabled(drag != nil)
        .coordinateSpace(.named(Self.space))
        .overlay {
            if let drag, let location = drag.location {
                cardBody(drag.issue, in: drag.bay)
                    .background(.background, in: .rect(cornerRadius: 10))
                    .frame(width: max(0, width - 12))
                    .shadow(radius: 6)
                    .position(location)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .task(id: edge(size)) { await scrollWhileDragging(bays, edge: edge(size)) }
    }

    /// -1 ou 1 quando o card arrastado encosta em um dos lados.
    private func edge(_ size: CGSize) -> Int {
        guard let x = drag?.location?.x else { return 0 }
        return x < 22 ? -1 : x > size.width - 22 ? 1 : 0
    }

    /// Traz as baias escondidas enquanto o card é segurado na borda.
    private func scrollWhileDragging(_ bays: [Bay], edge: Int) async {
        guard edge != 0 else { return }
        let last = max(0, bays.count - metrics.bays)
        while true {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { leadingBayID = bays[min(last, max(0, leadingIndex(bays) + edge))].id }
        }
    }

    private func leadingIndex(_ bays: [Bay]) -> Int {
        min(max(0, bays.count - metrics.bays), bays.firstIndex { $0.id == leadingBayID } ?? 0)
    }

    /// A rolagem sempre para alinhada a uma baia, então a primeira à vista diz quanto somar.
    private func bay(at point: CGPoint, in bays: [Bay], width: Double, size: CGSize) -> Bay? {
        guard CGRect(origin: .zero, size: size).contains(point) else { return nil }
        let index = leadingIndex(bays) + Int(point.x / (width + Self.spacing))
        return bays.indices.contains(index) ? bays[index] : nil
    }

    private func drop(_ issue: Issue, from source: Bay, on bay: Bay?) {
        guard let bay, bay != source, !moving.contains(issue.iid) else { return }
        moving.insert(issue.iid)
        Task {
            await DeckService.perform(.move(issue: issue.iid, bayID: bay.id), deck: deck)
            moving.remove(issue.iid)
        }
    }

    /// No toque é preciso segurar antes, senão o gesto rola a lista; com o mouse, basta arrastar.
    private func dragGesture(_ issue: Issue, in source: Bay, onDrop: @escaping (CGPoint) -> Void) -> some Gesture {
        #if os(macOS)
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .updating($gestureDrag) { value, drag, _ in
                drag = CardDrag(issue: issue, bay: source, location: value.location)
            }
            .onEnded { onDrop($0.location) }
        #else
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space)))
            .updating($gestureDrag) { value, drag, _ in
                guard case .second(true, let move) = value else { return }
                drag = CardDrag(issue: issue, bay: source, location: move?.location)
            }
            .onEnded { value in
                if case .second(true, let move?) = value { onDrop(move.location) }
            }
        #endif
    }

    @ViewBuilder
    private func draggableCard(_ issue: Issue, in source: Bay, bays: [Bay], width: Double, size: CGSize) -> some View {
        let card = cardBody(issue, in: source)
            .contentShape(.rect)
            .opacity(moving.contains(issue.iid) || drag?.issue.iid == issue.iid ? 0.4 : 1)
        let onDrop = { (point: CGPoint) in
            drop(issue, from: source, on: bay(at: point, in: bays, width: width, size: size))
        }
        #if os(iOS)
        if #available(iOS 18, *) {
            card.gesture(HoldGesture(space: Self.space) { phase in
                switch phase {
                case .moved(let point): heldDrag = CardDrag(issue: issue, bay: source, location: point)
                case .dropped(let point):
                    heldDrag = nil
                    onDrop(point)
                case .cancelled: heldDrag = nil
                }
            })
        } else {
            card.simultaneousGesture(dragGesture(issue, in: source, onDrop: onDrop))
        }
        #else
        card.simultaneousGesture(dragGesture(issue, in: source, onDrop: onDrop))
        #endif
    }

    // MARK: Peças

    /// `Link` captura o clique e impede o arraste, por isso no app o título é um texto com toque.
    @ViewBuilder private func title(_ issue: Issue) -> some View {
        let text = Text(issue.title).font(.caption2.weight(.semibold)).lineLimit(metrics.isCompact ? 1 : 2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        let url = DeepLink(issue.webURL).url
        if isInApp {
            text.contentShape(.rect)
                .onTapGesture { openURL(url) }
                .accessibilityAddTraits(.isLink)
        } else {
            Link(destination: url) { text }.foregroundStyle(.primary)
        }
    }

    /// Cards que cabem no widget, mais o total escondido.
    @ViewBuilder private func cards(in bay: Bay) -> some View {
        let issues = snapshot.issues(in: bay)
        ForEach(issues.prefix(metrics.cards)) { cardBody($0, in: bay) }
        // No tamanho médio o total no topo da baia já basta.
        if issues.count > metrics.cards, !metrics.isCompact {
            Text("+\(issues.count - metrics.cards)").font(.caption2).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
    }

    private func column(_ bay: Bay, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: metrics.isCompact ? 4 : 5) {
            HStack {
                BayTitle(bay: bay)
                Spacer(minLength: 2)
                Text("\(snapshot.issues(in: bay).count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            content()
        }
        .padding(metrics.isCompact ? 5 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
    }

    @ViewBuilder private func cardBody(_ issue: Issue, in bay: Bay) -> some View {
        if metrics.isCompact {
            HStack(spacing: 4) {
                title(issue)
                moveButton(issue)
            }
            .padding(.leading, 6)
            .padding(.trailing, 3)
            .frame(height: 25)
            .background(.quaternary.opacity(0.7), in: .rect(cornerRadius: 8))
        } else {
            fullCard(issue, in: bay)
        }
    }

    private func moveButton(_ issue: Issue) -> some View {
        Button(intent: DeckIntent(.open(.move(issue: issue.iid)), deck: deck)) {
            Image(systemName: "arrow.left.arrow.right")
                .font(.caption2.weight(.semibold))
                .frame(width: metrics.isCompact ? 24 : 30, height: metrics.isCompact ? 20 : 22)
                .contentShape(.rect)
                .background(.quaternary, in: .capsule)
        }
        .accessibilityLabel("Mover issue \(issue.iid)")
    }

    private func fullCard(_ issue: Issue, in bay: Bay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            title(issue)
            // A label da própria baia já está no topo da coluna.
            HStack(spacing: 3) {
                ForEach(issue.labels.filter { bay.kind != .label($0.name) }.prefix(2), id: \.name) { label in
                    Circle().fill(Color(hex: label.colorHex)).frame(width: 6, height: 6)
                    Text(label.name).padding(.trailing, 3)
                }
            }
            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            HStack {
                Text(verbatim: "#\(issue.iid)").font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                moveButton(issue)
            }
        }
        .padding(6)
        .background(.quaternary.opacity(0.7), in: .rect(cornerRadius: 10))
    }
}

#if os(iOS)
/// Segurar e arrastar pelo UIKit: diferente do gesto do SwiftUI, não impede a lista de rolar.
@available(iOS 18, *)
private struct HoldGesture: UIGestureRecognizerRepresentable {
    enum Phase {
        case moved(CGPoint), dropped(CGPoint), cancelled
    }

    let space: String
    let onChange: (Phase) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.25
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .named(space))
        switch recognizer.state {
        case .began, .changed: onChange(.moved(point))
        case .ended: onChange(.dropped(point))
        case .cancelled, .failed: onChange(.cancelled)
        default: break
        }
    }
}
#endif

struct MergeRequestsPage: View {
    @Environment(\.isInApp) private var isInApp
    let snapshot: DeckSnapshot
    let deck: String
    let metrics: DeckMetrics

    var body: some View {
        if metrics.isCompact { compact } else { sections }
    }

    /// Sem títulos de seção: o status de cada MR já diz em que pé ele está.
    private var compact: some View {
        let items = snapshot.mrGroups.flatMap(\.items)
        let count = max(1, (items.count + metrics.mrRows - 1) / metrics.mrRows)
        let page = min(max(0, snapshot.state.mrPage), count - 1)

        return VStack(spacing: 4) {
            PageHeader(title: "Merge requests") {
                if !isInApp { Pager(page: page, count: count, deck: deck) { .mrPage($0) } }
                filterChip
            }
            if items.isEmpty { EmptyNote(text: "Nenhum merge request") }
            AppScroll {
                VStack(spacing: 4) {
                    ForEach(isInApp ? items[...] : items.dropFirst(page * metrics.mrRows).prefix(metrics.mrRows)) {
                        row($0).clipShape(.rect(cornerRadius: 10))
                    }
                }
            }
        }
    }

    private var filterChip: some View {
        let only = snapshot.state.currentProjectOnly
        return ChipButton(title: only ? snapshot.project?.name ?? "Projeto" : "Todos",
                          hint: "Alterna entre todos os projetos e o escolhido",
                          action: .currentProjectOnly(!only), deck: deck)
    }

    private var sections: some View {
        let pages = isInApp ? [snapshot.mrGroups] : MRPager.pages(snapshot.mrGroups, height: metrics.mrHeight)
        let page = min(max(0, snapshot.state.mrPage), pages.count - 1)

        return VStack(spacing: 6) {
            PageHeader(title: "Merge requests") {
                Pager(page: page, count: pages.count, deck: deck) { .mrPage($0) }
                filterChip
                IconButton(icon: "gearshape", label: "Escolher seções", action: .open(.sections), deck: deck)
            }
            if pages[page].isEmpty {
                EmptyNote(text: "Escolha as seções na engrenagem")
            } else {
                AppScroll {
                    VStack(spacing: 6) {
                        ForEach(pages[page]) { section($0) }
                    }
                }
            }
        }
    }

    private func section(_ group: MRGroup) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(group.section.title).font(.caption.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(count(group.section))").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
            ForEach(group.items) { row($0) }
        }
        .background(.quaternary.opacity(0.5))
        .clipShape(.rect(cornerRadius: 12))
    }

    private func count(_ section: MRSection) -> Int {
        snapshot.mrGroups.first { $0.section == section }?.items.count ?? 0
    }

    private func row(_ mr: MergeRequest) -> some View {
        Link(destination: DeepLink(mr.webURL, mrKey: mr.key).url) {
            HStack(spacing: 7) {
                Rectangle().fill(mr.status.color).frame(width: 3)
                MergeRequestText(mr: mr)
                Spacer(minLength: 0)
                if metrics.isWide {
                    Text(verbatim: "+\(mr.additions)").font(.caption2).foregroundStyle(.green)
                    Text(verbatim: "−\(mr.deletions)").font(.caption2).foregroundStyle(.red)
                }
                Badge(count: snapshot.news(mr))
            }
            .padding(.trailing, 6)
            .frame(height: 38)
            .background(mr.status.color.opacity(mr.section == .returned ? 0.18 : 0.06))
        }
        .foregroundStyle(.primary)
    }
}

/// Painel sobre a tela: escolher baias, escolher seções ou mover uma issue.
struct PanelPage: View {
    @Environment(\.isInApp) private var isInApp
    let snapshot: DeckSnapshot
    let deck: String
    let panel: DeckPanel
    let metrics: DeckMetrics

    private struct Row: Identifiable {
        let id: String
        let title: String
        let colorHex: String?
        let isOn: Bool?
        let action: DeckAction
    }

    var body: some View {
        VStack(spacing: 6) {
            PageHeader(title: title) {
                if !isInApp, metrics.isSmall, pages > 1 {
                    // Sem espaço para as duas setas: uma só, que volta ao começo no fim.
                    IconButton(icon: "chevron.right", label: "Próxima página, \(page + 1) de \(pages)",
                               action: .panelPage((page + 1) % pages), deck: deck)
                } else if !isInApp {
                    Pager(page: page, count: pages, deck: deck) { .panelPage($0) }
                }
                if case .filter = panel {
                    IconButton(icon: "arrow.uturn.backward", label: "Voltar aos filtros", action: .open(.filters), deck: deck)
                } else if metrics.isSmall {
                    IconButton(icon: "xmark", label: "Fechar", action: .closePanel, deck: deck)
                } else {
                    ChipButton(title: isMove ? "Cancelar" : "Pronto", hint: "Fecha o painel", action: .closePanel, deck: deck)
                }
            }
            AppScroll { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 0) {
                ForEach(isInApp ? rows[...] : rows.dropFirst(page * perPage).prefix(perPage)) { row in
                    Button(intent: DeckIntent(row.action, deck: deck)) { label(row) }
                        .accessibilityAddTraits(row.isOn == true ? .isSelected : [])
                }
            } }
        }
    }

    private func label(_ row: Row) -> some View {
        HStack(spacing: 6) {
            if let hex = row.colorHex { Circle().fill(Color(hex: hex)).frame(width: 8, height: 8) }
            Text(row.title).font(.caption).lineLimit(1)
            Spacer(minLength: 4)
            if let isOn = row.isOn {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
            } else {
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(height: metrics.panelRow)
        .contentShape(.rect)
        .overlay(alignment: .bottom) { Rectangle().fill(.quaternary).frame(height: 0.5) }
    }

    /// Colunas estreitas demais cortam os nomes; o que não cabe vai para outra página.
    private var columns: Int {
        let needed = (rows.count + metrics.panelRows - 1) / metrics.panelRows
        return min(max(1, needed), max(1, Int(metrics.size.width / 150)))
    }
    private var perPage: Int { metrics.panelRows * columns }
    private var pages: Int { max(1, (rows.count + perPage - 1) / perPage) }
    private var page: Int { min(max(0, snapshot.state.panelPage ?? 0), pages - 1) }

    private var isMove: Bool { if case .move = panel { true } else { false } }

    private var title: String {
        switch panel {
        case .bays: "Baias exibidas"
        case .sections: "Seções exibidas"
        case .move(let issue): "Mover #\(issue) para"
        case .filters: "Filtros"
        case .filter(let field): field.title
        }
    }

    private func chosen(_ field: FilterField) -> String? {
        let titles = (snapshot.board?.options(field) ?? []).filter { snapshot.filter.isOn(field, $0.value) }.map(\.title)
        return titles.isEmpty ? nil : titles.joined(separator: ", ")
    }

    private var rows: [Row] {
        let bays = snapshot.board?.bays ?? []
        switch panel {
        case .bays:
            return bays.map { Row(id: $0.id, title: $0.title, colorHex: $0.colorHex,
                                  isOn: snapshot.visibleBayIDs.contains($0.id), action: .toggleBay(id: $0.id)) }
        case .sections:
            return MRSection.allCases.map { Row(id: $0.id, title: $0.title, colorHex: nil,
                                                isOn: snapshot.visibleSections.contains($0), action: .toggleSection($0)) }
        case .move(let iid):
            return bays
                .filter { bay in !(snapshot.board?.issues(in: bay, mineOnly: false).contains { $0.iid == iid } ?? false) }
                .map { Row(id: $0.id, title: $0.title, colorHex: $0.colorHex, isOn: nil,
                           action: .move(issue: iid, bayID: $0.id)) }
        case .filters:
            guard let project = snapshot.project else { return [] }
            let fields = FilterField.allCases.map { field in
                Row(id: field.rawValue, title: chosen(field).map { "\(field.title): \($0)" } ?? field.title,
                    colorHex: nil, isOn: nil, action: .open(.filter(field)))
            }
            // Primeiro na lista para estar sempre à vista, mesmo no tamanho pequeno.
            return (snapshot.filter.isEmpty ? [] : [
                Row(id: "clear", title: "Limpar filtros", colorHex: "#DD2B0E", isOn: nil,
                    action: .setFilter(projectID: project.id, IssueFilter()))
            ]) + fields
        case .filter(let field):
            guard let project = snapshot.project else { return [] }
            return (snapshot.board?.options(field) ?? []).map { option in
                var next = snapshot.filter
                next.toggle(field, option.value)
                return Row(id: option.value, title: option.title, colorHex: option.colorHex,
                           isOn: snapshot.filter.isOn(field, option.value),
                           action: .setFilter(projectID: project.id, next))
            }
        }
    }
}
