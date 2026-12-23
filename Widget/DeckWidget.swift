import AppIntents
import SwiftUI
import WidgetKit

struct DeckEntry: TimelineEntry {
    let date: Date
    let snapshot: DeckSnapshot
    let deck: String
}

struct DeckProvider: TimelineProvider {
    func placeholder(in context: Context) -> DeckEntry {
        DeckEntry(date: .now, snapshot: .sample, deck: "preview")
    }

    func getSnapshot(in context: Context, completion: @escaping (DeckEntry) -> Void) {
        if context.isPreview { return completion(placeholder(in: context)) }
        load(context.family, completion)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeckEntry>) -> Void) {
        load(context.family) { entry in
            // O sistema limita quantas atualizações por dia cada widget recebe.
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60))))
        }
    }

    private func load(_ family: WidgetFamily, _ completion: @escaping (DeckEntry) -> Void) {
        let deck = "widget-\(family)"
        Task { completion(DeckEntry(date: .now, snapshot: await DeckService.snapshot(deck: deck), deck: deck)) }
    }
}

#if !os(watchOS)
enum DeckChoice: String, AppEnum {
    case all, projects, board, mergeRequests

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Tela"
    static var caseDisplayRepresentations: [DeckChoice: DisplayRepresentation] = [
        .all: "Todas, com botões", .projects: "Projetos", .board: "Board", .mergeRequests: "Merge requests"
    ]

    var screen: DeckScreen? {
        switch self {
        case .all: nil
        case .projects: .projects
        case .board: .board
        case .mergeRequests: .mergeRequests
        }
    }
}

/// Opções de "Editar Widget".
struct DeckOptions: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Board e MRs"
    static var description = IntentDescription("Fixe uma tela em cada widget e empilhe-os para trocar deslizando.")

    @Parameter(title: "Tela", default: .all) var choice: DeckChoice
}

struct DeckOptionsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DeckEntry {
        DeckEntry(date: .now, snapshot: .sample, deck: "preview")
    }

    func snapshot(for options: DeckOptions, in context: Context) async -> DeckEntry {
        context.isPreview ? placeholder(in: context) : await entry(options, context)
    }

    func timeline(for options: DeckOptions, in context: Context) async -> Timeline<DeckEntry> {
        // O sistema limita quantas atualizações por dia cada widget recebe.
        Timeline(entries: [await entry(options, context)], policy: .after(.now.addingTimeInterval(30 * 60)))
    }

    private func entry(_ options: DeckOptions, _ context: Context) async -> DeckEntry {
        let deck = DeckScreen.deckName("widget-\(context.family)", fixedOn: options.choice.screen)
        return DeckEntry(date: .now, snapshot: await DeckService.snapshot(deck: deck), deck: deck)
    }
}

struct DeckWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "deck", intent: DeckOptions.self, provider: DeckOptionsProvider()) { entry in
            DeckView(snapshot: entry.snapshot, deck: entry.deck)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Board e MRs")
        .description("Projetos, board e merge requests do GitLab.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}
#endif
