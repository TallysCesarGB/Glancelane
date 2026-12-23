#if os(macOS)
import AppKit
import SwiftUI

/// Painel preso à mesa. Widgets do sistema não aceitam gestos; aqui dá para rolar e arrastar os cards.
@MainActor
final class DesktopPanel {
    static let shared = DesktopPanel()
    static let visibleKey = "showsDesktopPanel"
    private static let frameName = "GlancelaneDesktopPanel"
    private var panel: NSPanel?
    private let focus = DesktopFocus()

    func setVisible(_ visible: Bool) {
        if visible {
            if panel == nil { panel = makePanel() }
            panel?.orderFront(nil)
        } else {
            focus.stop()
            panel?.close()
            panel = nil
        }
    }

    private func makePanel() -> NSPanel {
        let panel = WidgetPanel(contentRect: NSRect(origin: .zero, size: PanelSize.medium.size),
                                styleMask: [.borderless, .resizable, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        // Acima dos ícones da mesa e abaixo de todas as janelas comuns.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.title = "Glancelane na mesa"
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.contentMinSize = PanelSize.small.size
        panel.contentView = NSHostingView(rootView: PanelContent(focus: focus))
        panel.onResize = { [weak self] in self?.resize(to: $0, animate: true) }
        panel.onRemove = { [weak self] in
            UserDefaults.standard.set(false, forKey: Self.visibleKey)
            self?.setVisible(false)
        }
        self.panel = panel
        if !panel.setFrameUsingName(Self.frameName) { panel.center() }
        // Definir o nome aplica de novo a medida salva, então vem antes do ajuste.
        panel.setFrameAutosaveName(Self.frameName)
        // Um painel quase do tamanho de um widget fica exatamente do tamanho dele, para alinhar com os outros.
        if let near = PanelSize.allCases.first(where: {
            abs($0.size.width - panel.frame.width) < 60 && abs($0.size.height - panel.frame.height) < 60
        }) { resize(to: near, animate: false) }
        focus.start(panel)
        return panel
    }

    /// Mantém o canto superior esquerdo no lugar.
    private func resize(to size: PanelSize, animate: Bool) {
        guard let panel else { return }
        let top = panel.frame.maxY
        let frame = NSRect(x: panel.frame.minX, y: top - size.size.height, width: size.size.width, height: size.size.height)
        panel.setFrame(frame, display: true, animate: animate)
    }
}

/// Janela sem borda que se comporta como um widget: arrastar move, botão direito abre as opções.
final class WidgetPanel: NSPanel {
    var onResize: (PanelSize) -> Void = { _ in }
    var onRemove: () -> Void = {}
    /// Posição do mouse na tela; trocada nos testes.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    private var grab: (pointer: NSPoint, origin: NSPoint)?
    private var isMoving = false

    // Sem borda, a janela não recebe teclado por padrão, e a busca dos filtros precisa dele.
    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            // Sem isso, o primeiro clique com outro app em foco só ativaria o painel.
            if !isKeyWindow { makeKey() }
            isMoving = false
            grab = movesWindow(event.locationInWindow) ? (pointer(), frame.origin) : nil
        case .leftMouseDragged:
            if let grab {
                let now = pointer(), dx = now.x - grab.pointer.x, dy = now.y - grab.pointer.y
                if isMoving || hypot(dx, dy) > 4 {
                    isMoving = true
                    setFrameOrigin(NSPoint(x: grab.origin.x + dx, y: grab.origin.y + dy))
                }
                return
            }
        case .leftMouseUp:
            grab = nil
            if isMoving {
                isMoving = false
                releaseOutside(event)
                return
            }
        case .rightMouseDown:
            NSMenu.popUpContextMenu(optionsMenu(), with: event, for: contentView ?? NSView())
            return
        default: break
        }
        super.sendEvent(event)
    }

    /// A faixa do título e as bordas movem o painel; o resto rola as listas e arrasta os cards.
    private func movesWindow(_ point: NSPoint) -> Bool {
        point.y > frame.height - 46 || point.y < 14 || point.x < 14 || point.x > frame.width - 14
    }

    /// Solta o botão que estava sob o mouse sem acioná-lo.
    private func releaseOutside(_ event: NSEvent) {
        guard let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -500, y: -500),
                                          modifierFlags: event.modifierFlags, timestamp: event.timestamp,
                                          windowNumber: windowNumber, context: nil, eventNumber: event.eventNumber,
                                          clickCount: 1, pressure: 0) else { return }
        super.sendEvent(up)
    }

    func optionsMenu() -> NSMenu {
        let menu = NSMenu()
        for size in PanelSize.allCases {
            let item = menu.addItem(withTitle: size.rawValue, action: #selector(pickSize), keyEquivalent: "")
            item.target = self
            item.representedObject = size.rawValue
            item.state = frame.size == size.size ? .on : .off
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Remover da mesa", action: #selector(removeFromDesktop), keyEquivalent: "").target = self
        return menu
    }

    @objc private func pickSize(_ item: NSMenuItem) {
        if let size = (item.representedObject as? String).flatMap(PanelSize.init) { onResize(size) }
    }

    @objc private func removeFromDesktop() { onRemove() }
}

/// Os widgets do macOS têm cores com a mesa em foco e ficam monocromáticos quando outro app assume.
@MainActor
@Observable
final class DesktopFocus {
    private(set) var isFocused = false
    @ObservationIgnored private weak var panel: NSPanel?
    @ObservationIgnored private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    func start(_ panel: NSPanel) {
        stop()
        self.panel = panel
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification, nil)
        observe(.default, NSWindow.didBecomeKeyNotification, panel)
        observe(.default, NSWindow.didResignKeyNotification, panel)
        update()
    }

    func stop() {
        tokens.forEach { $0.0.removeObserver($0.1) }
        tokens = []
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ object: Any?) {
        tokens.append((center, center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }))
    }

    /// Clicar na mesa ativa o Finder.
    private func update() {
        isFocused = panel?.isKeyWindow == true
            || NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
    }
}

/// Os mesmos tamanhos dos widgets do macOS.
enum PanelSize: String, CaseIterable {
    case small = "Pequeno", medium = "Médio", large = "Grande", extraLarge = "Extragrande"

    var size: NSSize {
        switch self {
        case .small: NSSize(width: 164, height: 164)
        case .medium: NSSize(width: 344, height: 164)
        case .large: NSSize(width: 344, height: 344)
        case .extraLarge: NSSize(width: 704, height: 344)
        }
    }
}

private struct PanelContent: View {
    let focus: DesktopFocus
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        DeckHost(deck: "desktop")
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { background }
            .overlay { shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5).allowsHitTesting(false) }
            .clipShape(shape)
            .grayscale(focus.isFocused ? 0 : 1)
            .opacity(focus.isFocused ? 1 : 0.75)
            .animation(.easeInOut(duration: 0.25), value: focus.isFocused)
    }

    /// Em foco, fundo cheio como os widgets coloridos; fora de foco, só o vidro.
    @ViewBuilder private var background: some View {
        ZStack {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                Color.clear.glassEffect(.regular, in: shape)
            } else {
                shape.fill(.ultraThinMaterial)
            }
            #else
            shape.fill(.ultraThinMaterial)
            #endif
            shape.fill(Color(nsColor: .windowBackgroundColor).gradient).opacity(focus.isFocused ? 1 : 0)
        }
        .allowsHitTesting(false)
    }
}
#endif
