import AppIntents
import SwiftUI
import WidgetKit

extension Color {
    init(hex: String) {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x57555C
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

extension EnvironmentValues {
    /// Ligado só no app e no painel da mesa: widgets não recebem gestos nem desenham Liquid Glass próprio.
    @Entry var isInApp = false
}

/// Fundo dos controles: Liquid Glass no app; no widget, quem aplica o vidro é o sistema.
struct ControlSurface<S: Shape>: ViewModifier {
    @Environment(\.isInApp) private var isInApp
    let shape: S
    /// Preenchimento usado sem Liquid Glass.
    let fallback: Double

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if isInApp, #available(iOS 26, macOS 26, watchOS 26, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(.quaternary.opacity(fallback), in: shape)
        }
        #else
        content.background(.quaternary.opacity(fallback), in: shape)
        #endif
    }
}

extension View {
    func controlSurface(_ shape: some Shape, fallback: Double = 1) -> some View {
        modifier(ControlSurface(shape: shape, fallback: fallback))
    }
}

extension Project {
    var color: Color { [.red, .purple, .indigo, .blue, .green, .orange, .gray][colorIndex] }
}

extension MRStatus {
    var color: Color {
        switch self {
        case .changesRequested: .red
        case .commented: .orange
        case .readyToMerge, .approved: .green
        case .requested, .reviewStarted: .blue
        case .draft, .reviewersNeeded, .waiting: .gray
        }
    }
}

struct Badge: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let count: Int

    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.caption2.bold().monospacedDigit())
                .foregroundStyle(renderingMode == .fullColor ? .white : .primary)
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 18)
                // No modo transparente ou tingido o sistema usa uma cor só, e o fundo cobriria o número.
                .background(.red.opacity(renderingMode == .fullColor ? 1 : 0.25), in: .capsule)
                .widgetAccentable()
                .accessibilityLabel("\(count) notificações")
        }
    }
}

struct BayTitle: View {
    let bay: Bay

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Color(hex: bay.colorHex)).frame(width: 8, height: 8).widgetAccentable()
            Text(bay.title).font(.caption.weight(.semibold)).lineLimit(1)
        }
    }
}

struct MergeRequestText: View {
    let mr: MergeRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(mr.title).font(.caption.weight(.semibold)).lineLimit(1)
            HStack(spacing: 4) {
                Text(mr.status.title).foregroundStyle(mr.status.color)
                Text("\(mr.projectName)!\(mr.iid)").foregroundStyle(.secondary)
            }
            .font(.caption2)
            .lineLimit(1)
        }
    }
}
