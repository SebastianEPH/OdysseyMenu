import AppKit
import ApplicationServices

// MARK: - Teclas de brillo del teclado → brillo del monitor externo (DDC)
//
// macOS solo envía las teclas de brillo a pantallas de Apple. Con el permiso de Accesibilidad,
// la app intercepta esas teclas cuando el puntero está sobre el monitor externo y cambia su
// brillo por DDC. Sobre la pantalla de la Mac, las teclas siguen funcionando como siempre.
// ⌥⇧ + tecla = paso fino.

@MainActor
enum BrightnessKeys {
    static let key = "brightnessKeys"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key); newValue ? start() : stop() }
    }

    private static var tap: CFMachPort?
    private static var source: CFRunLoopSource?
    private static var retry: Timer?
    private static var level: (cur: Int, max: Int)?
    private static var contrast: (cur: Int, max: Int)?

    /// Bajar/subir el contraste junto con el brillo.
    static let linkKey = "linkContrast"
    static var linkContrast: Bool {
        get { UserDefaults.standard.object(forKey: linkKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: linkKey) }
    }
    weak static var monitor: Monitor?

    static var trusted: Bool { AXIsProcessTrusted() }

    /// Abre el aviso de macOS para dar el permiso de Accesibilidad.
    static func requestPermission() {
        let opt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([opt: true] as CFDictionary)
    }

    static func start() {
        guard enabled, tap == nil else { return }
        guard trusted else {
            // Espera a que el usuario dé el permiso y entonces se activa sola.
            if retry == nil {
                retry = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
                    MainActor.assumeIsolated { if trusted { retry?.invalidate(); retry = nil; start() } }
                }
            }
            return
        }
        let mask = CGEventMask(1 << 14) // NSEvent.EventType.systemDefined
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                DispatchQueue.main.async { if let t = BrightnessKeys.tapPort { CGEvent.tapEnable(tap: t, enable: true) } }
                return Unmanaged.passUnretained(event)
            }
            return BrightnessKeys.handle(event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: nil) else { return }
        tap = t; tapPort = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    nonisolated(unsafe) static var tapPort: CFMachPort?

    static func stop() {
        retry?.invalidate(); retry = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        tap = nil; tapPort = nil; source = nil
    }

    /// Devuelve true si la tecla se usó para el monitor externo (y no debe llegar a macOS).
    nonisolated static func handle(_ cg: CGEvent) -> Bool {
        guard let e = NSEvent(cgEvent: cg), e.subtype.rawValue == 8 else { return false }
        let code = (e.data1 & 0xFFFF0000) >> 16
        let down = (e.data1 & 0xFF00) >> 8 == 0x0A
        guard code == 2 || code == 3 else { return false } // NX_KEYTYPE_BRIGHTNESS_UP / DOWN
        guard pointerOnExternal() else { return false }
        guard down else { return true }
        let fine = e.modifierFlags.contains(.option) && e.modifierFlags.contains(.shift)
        let up = code == 2
        DispatchQueue.main.async { MainActor.assumeIsolated { step(up: up, fine: fine) } }
        return true
    }

    nonisolated static func pointerOnExternal() -> Bool {
        let p = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
        return CGDisplayIsBuiltin(id) == 0
    }

    static func step(up: Bool, fine: Bool) {
        // Con «contraste junto al brillo», las teclas mueven la barra «Brillo general».
        if linkContrast, let m = monitor, m.ctrls[0x10] != nil, m.ctrls[0x12] != nil {
            m.setGeneral(m.general + (up ? 1 : -1) * (fine ? 100.0 / 64 : 100.0 / 16), send: true)
            BrightnessHUD.show(m.general / 100)
            return
        }
        DispatchQueue.global().async {
            let (current, currentContrast, link) = DispatchQueue.main.sync { (level, contrast, linkContrast) }
            guard let (cur, max) = current ?? DDC.shared.get(0x10), max > 0 else { return }
            let fraction = 1.0 / (fine ? 64 : 16)
            let delta = Swift.max(1, Int((Double(max) * fraction).rounded()))
            let value = Swift.min(max, Swift.max(0, cur + (up ? delta : -delta)))
            DDC.shared.set(0x10, value)
            // Contraste: el mismo paso proporcional, solo mientras el brillo realmente cambia.
            var newContrast: (Int, Int)?
            if link, value != cur, let (cc, cm) = currentContrast ?? DDC.shared.get(0x12), cm > 0 {
                _ = cc
                let cv = Int((Double(value) / Double(max) * Double(cm)).rounded())
                usleep(20_000)
                DDC.shared.set(0x12, cv)
                newContrast = (cv, cm)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    level = (value, max)
                    if let newContrast { contrast = newContrast; monitor?.ctrls[0x12]?.cur = Double(newContrast.0) }
                    monitor?.ctrls[0x10]?.cur = Double(value)
                    BrightnessHUD.show(Double(value) / Double(max))
                }
            }
        }
    }

    /// Olvida el valor en caché (otro programa o la terminal pudo cambiarlo).
    static func invalidate() { level = nil; contrast = nil }
}

// MARK: - Indicador en pantalla

@MainActor
enum BrightnessHUD {
    private static var panel: NSPanel?
    private static var bar: NSLevelIndicator?
    private static var hide: DispatchWorkItem?

    static func show(_ fraction: Double) {
        let p = panel ?? make()
        bar?.doubleValue = fraction * 16
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.frame {
            p.setFrameOrigin(NSPoint(x: f.midX - p.frame.width / 2, y: f.minY + f.height * 0.12))
        }
        p.alphaValue = 1
        p.orderFrontRegardless()
        hide?.cancel()
        let work = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.3; p.animator().alphaValue = 0 }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: work)
    }

    private static func make() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 64), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.level = .statusBar; p.isOpaque = false; p.backgroundColor = .clear; p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let fx = NSVisualEffectView(frame: p.contentView!.bounds)
        fx.material = .hudWindow; fx.state = .active; fx.wantsLayer = true; fx.layer?.cornerRadius = 14
        let icon = NSImageView(frame: NSRect(x: 14, y: 18, width: 28, height: 28))
        icon.image = NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: "Brillo")
        icon.contentTintColor = .labelColor
        let level = NSLevelIndicator(frame: NSRect(x: 52, y: 24, width: 152, height: 16))
        level.levelIndicatorStyle = .discreteCapacity
        level.minValue = 0; level.maxValue = 16
        fx.addSubview(icon); fx.addSubview(level)
        p.contentView = fx
        panel = p; bar = level
        return p
    }
}
