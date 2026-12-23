import SwiftUI
import WidgetKit

/// Resumo dos MRs para Tela Bloqueada, tamanho pequeno e Apple Watch.
struct SummaryWidget: Widget {
    private var families: [WidgetFamily] {
        #if os(watchOS)
        return [.accessoryRectangular, .accessoryCircular, .accessoryInline]
        #elseif os(macOS)
        return [.systemSmall]
        #else
        return [.systemSmall, .accessoryRectangular, .accessoryCircular, .accessoryInline]
        #endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "summary", provider: DeckProvider()) { entry in
            SummaryView(snapshot: entry.snapshot).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Resumo de MRs")
        .description("Retornados para você e aguardando sua revisão.")
        .supportedFamilies(families)
    }
}

struct SummaryView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: DeckSnapshot

    /// `systemSmall` não existe no watchOS.
    private var isSmall: Bool {
        #if os(watchOS)
        return false
        #else
        return family == .systemSmall
        #endif
    }

    private func count(_ section: MRSection) -> Int { snapshot.mergeRequests.filter { $0.section == section }.count }

    var body: some View {
        let returned = count(.returned), review = count(.reviewRequested)
        switch family {
        case .accessoryInline:
            Text("\(returned) retornados · \(review) para revisar")
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "arrow.triangle.pull").font(.caption)
                Text("\(returned + review)").font(.title3.bold())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(returned + review) merge requests precisam de você")
        default:
            VStack(alignment: .leading, spacing: 4) {
                Label("Merge requests", systemImage: "arrow.triangle.pull").font(.caption.weight(.semibold))
                if isSmall { Spacer(minLength: 0) }
                line(returned, "retornados", returned > 0 ? .red : .secondary)
                line(review, "para revisar", review > 0 ? .blue : .secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func line(_ count: Int, _ text: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(count)").font(isSmall ? .title.bold() : .headline).foregroundStyle(color)
            Text(text).font(.caption)
        }
        .lineLimit(1)
    }
}
