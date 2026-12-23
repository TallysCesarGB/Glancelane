import AppIntents
import Foundation

/// Único intent dos botões do widget. Widgets não têm gestos, então todo toque passa por aqui.
struct DeckIntent: AppIntent {
    static var title: LocalizedStringResource = "Usar o Glancelane"
    static var isDiscoverable = false

    @Parameter(title: "Carrossel") var deck: String
    @Parameter(title: "Ação") var payload: String

    init() {}

    init(_ action: DeckAction, deck: String) {
        self.deck = deck
        let data = (try? JSONEncoder().encode(action)) ?? Data()
        payload = String(decoding: data, as: UTF8.self)
    }

    func perform() async throws -> some IntentResult {
        if let action = try? JSONDecoder().decode(DeckAction.self, from: Data(payload.utf8)) {
            await DeckService.perform(action, deck: deck)
        }
        return .result()
    }
}
