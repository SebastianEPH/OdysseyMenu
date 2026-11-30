import AppKit
import SwiftUI

// MARK: - Ventana del panel
//
// Sustituye a NSPopover: el popover se recolocaba y a veces se cerraba solo al hacer clic dentro.
// Esta ventana tiene tamaño fijo, se coloca bajo el ícono y solo se cierra al hacer clic fuera,
// con Esc o con el ícono.

final class PanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }   // para escribir en los campos de texto
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { orderOut(nil); onClose?() }
    var onClose: (() -> Void)?

    init<V: View>(size: CGSize, root: V) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        fx.material = .popover
        fx.state = .active
        fx.blendingMode = .behindWindow
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 12
        fx.layer?.masksToBounds = true
        let host = NSHostingView(rootView: root)
        host.frame = fx.bounds
        host.autoresizingMask = [.width, .height]
        fx.addSubview(host)
        contentView = fx
    }

    /// Cambia el alto manteniendo fijo el borde superior (bajo el ícono).
    func setHeight(_ h: CGFloat) {
        guard abs(frame.height - h) > 0.5 else { return }
        var f = frame
        f.origin.y += f.height - h
        f.size.height = h
        setFrame(f, display: true)
    }

    /// Coloca la ventana centrada bajo el botón del ícono, sin salirse de la pantalla.
    func show(below button: NSStatusBarButton) {
        guard let bw = button.window else { return }
        let b = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = bw.screen ?? NSScreen.main
        var x = b.midX - frame.width / 2
        if let vf = screen?.visibleFrame { x = min(max(x, vf.minX + 6), vf.maxX - frame.width - 6) }
        setFrameOrigin(NSPoint(x: x.rounded(), y: (b.minY - frame.height - 6).rounded()))
        makeKeyAndOrderFront(nil)
    }
}
