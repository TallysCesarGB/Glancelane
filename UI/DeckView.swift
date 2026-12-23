import AppIntents
import SwiftUI

/// O carrossel de três telas. É a mesma view no app e no widget, então só usa botões com intent.
struct DeckView: View {
    @Environment(\.isInApp) private var isInApp
    let snapshot: DeckSnapshot
    let deck: String

    private var state: DeckState { snapshot.state }

    var body: some View {
        GeometryReader { geometry in
            let metrics = DeckMetrics(size: geometry.size)
            if metrics.isSmall, let panel = state.panel {
                PanelPage(snapshot: snapshot, deck: deck, panel: panel, metrics: metrics)
            } else if metrics.isSmall {
                SmallDeck(snapshot: snapshot, deck: deck)
            } else {
                carousel(metrics)
            }
        }
        .buttonStyle(.plain)
    }

    private func carousel(_ metrics: DeckMetrics) -> some View {
            HStack(spacing: 8) {
                VStack(spacing: 4) {
                    page(metrics)
                        .id(state.panel == nil ? "\(state.screen)" : "panel")
                        .transition(.push(from: state.movingDown ? .bottom : .top))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    if let error = snapshot.error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.caption2).foregroundStyle(.orange).lineLimit(metrics.isCompact ? 1 : 2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .clipped()
                if DeckScreen(fixedIn: deck) == nil {
                    rail(metrics)
                        .contentShape(.rect)
                        .simultaneousGesture(swipe, including: isInApp ? .all : .subviews)
                }
            }
    }

    @ViewBuilder private func page(_ metrics: DeckMetrics) -> some View {
        if let panel = state.panel {
            PanelPage(snapshot: snapshot, deck: deck, panel: panel, metrics: metrics)
        } else {
            switch state.screen {
            case .projects: ProjectsPage(snapshot: snapshot, deck: deck, metrics: metrics)
            case .board: BoardPage(snapshot: snapshot, deck: deck, metrics: metrics)
            case .mergeRequests: MergeRequestsPage(snapshot: snapshot, deck: deck, metrics: metrics)
            }
        }
    }

    /// Arrastar sobre os pontos troca de tela.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 14).onEnded { value in
            let step = value.translation.height < 0 ? 1 : -1
            guard abs(value.translation.height) > 14,
                  let target = DeckScreen(rawValue: state.screen.rawValue + step) else { return }
            Task { await DeckService.perform(.show(target), deck: deck) }
        }
    }

    private func rail(_ metrics: DeckMetrics) -> some View {
        VStack(spacing: metrics.isCompact ? 2 : 8) {
            if !metrics.isCompact { step(-1, "chevron.up", "Tela anterior") }
            ForEach(DeckScreen.allCases, id: \.self) { screen in
                Button(intent: DeckIntent(.show(screen), deck: deck)) {
                    Capsule()
                        .fill(screen == state.screen ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                        .frame(width: 6, height: screen == state.screen ? 20 : 8)
                        .frame(width: 24, height: 24)
                        .contentShape(.rect)
                }
                .accessibilityLabel(screen.title)
            }
            if !metrics.isCompact { step(1, "chevron.down", "Próxima tela") }
        }
        .frame(width: 24)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private func step(_ offset: Int, _ icon: String, _ label: String) -> some View {
        if let target = DeckScreen(rawValue: state.screen.rawValue + offset) {
            IconButton(icon: icon, label: label, action: .show(target), deck: deck)
        } else {
            Color.clear.frame(width: 28, height: 28)
        }
    }
}

/// O widget não rola: tudo é calculado para caber no tamanho recebido.
struct DeckMetrics {
    let size: CGSize

    var isWide: Bool { size.width > 500 }
    /// Altura do widget médio: cada item vira uma linha.
    var isCompact: Bool { size.height < 220 }
    var isSmall: Bool { isCompact && size.width < 220 }

    var bays: Int { min(6, max(1, Int(size.width / 150))) }
    var cards: Int { max(1, isCompact ? Int((size.height - 62) / 29) : Int((size.height - 66) / 92)) }

    var projectColumns: Int { size.width > 900 ? 3 : isWide || isCompact ? 2 : 1 }
    var projectRow: Double { isCompact ? 40 : 48 }
    var projects: Int { max(1, Int((size.height - 30) / (projectRow + 6))) * projectColumns }

    var mrHeight: Double { max(80, size.height - 40) }
    var mrRows: Int { max(1, Int((size.height - 32) / 42)) }

    var panelRow: Double { isCompact ? 24 : 31 }
    var panelRows: Int { max(3, Int((size.height - 36) / (panelRow + 1))) }
}

// MARK: Peças

struct IconButton: View {
    let icon: String
    let label: String
    let action: DeckAction
    let deck: String

    var body: some View {
        Button(intent: DeckIntent(action, deck: deck)) { IconLabel(icon: icon) }
            .accessibilityLabel(label)
    }
}

/// Abre os filtros no widget; fica azul com a quantidade quando há algum ativo.
struct FilterButton: View {
    let count: Int
    let deck: String

    var body: some View {
        Button(intent: DeckIntent(.open(.filters), deck: deck)) {
            HStack(spacing: 2) {
                Image(systemName: "line.3.horizontal.decrease")
                if count > 0 { Text("\(count)").monospacedDigit() }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(count > 0 ? AnyShapeStyle(.blue) : AnyShapeStyle(.primary))
            .frame(minWidth: 28, minHeight: 28)
            .contentShape(.rect)
        }
        .accessibilityLabel(count > 0 ? "Filtrar issues, \(count) ativos" : "Filtrar issues")
    }
}

struct IconLabel: View {
    let icon: String

    var body: some View {
        Image(systemName: icon)
            .font(.caption.weight(.semibold))
            .frame(width: 28, height: 28)
            .contentShape(.rect)
            .controlSurface(.circle, fallback: 0)
    }
}

/// No app o conteúdo rola; no widget, que não aceita gestos, aparece só o que cabe.
struct AppScroll<Content: View>: View {
    @Environment(\.isInApp) private var isInApp
    @ViewBuilder let content: Content

    var body: some View {
        if isInApp {
            ScrollView(.vertical) { content }.scrollIndicators(.never).clipShape(.rect(cornerRadius: 12))
        } else {
            content
        }
    }
}

struct ChipButton: View {
    let title: String
    let hint: String
    let action: DeckAction
    let deck: String

    var body: some View {
        Button(intent: DeckIntent(action, deck: deck)) {
            Text(title)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .controlSurface(.capsule)
        }
        .accessibilityHint(hint)
    }
}

struct PageHeader<Actions: View>: View {
    let title: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 4)
            actions
        }
        .frame(height: 30)
    }
}

/// Setas de paginação, visíveis só quando há mais de uma página.
struct Pager: View {
    let page: Int
    let count: Int
    let deck: String
    let action: (Int) -> DeckAction

    var body: some View {
        if count > 1 {
            IconButton(icon: "chevron.left", label: "Página anterior", action: action(max(0, page - 1)), deck: deck)
            Text("\(page + 1)/\(count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            IconButton(icon: "chevron.right", label: "Próxima página", action: action(min(count - 1, page + 1)), deck: deck)
        }
    }
}

struct EmptyNote: View {
    let text: String

    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
