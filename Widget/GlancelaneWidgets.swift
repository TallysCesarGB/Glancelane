import SwiftUI
import WidgetKit

@main
struct GlancelaneWidgets: WidgetBundle {
    var body: some Widget {
        #if !os(watchOS)
        DeckWidget()
        #endif
        SummaryWidget()
    }
}
