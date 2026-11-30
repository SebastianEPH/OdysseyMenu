import CoreGraphics
import Foundation

// MARK: - Resolución del monitor externo
//
// macOS guarda una resolución distinta para cada combinación de pantallas (tapa abierta o
// cerrada, con o sin otros monitores). Con una resolución fijada, la app la vuelve a aplicar
// cada vez que la configuración cambia.

enum Resolution {
    static let key = "lockedResolution"   // "3840x1620@hidpi"

    struct Mode: Hashable {
        let width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, hz: Double
        var hidpi: Bool { pixelWidth > width }
        var label: String { "\(width)x\(height)\(hidpi ? " HiDPI" : "") @ \(Int(hz.rounded())) Hz" }
        var id: String { "\(width)x\(height)@\(hidpi ? "hidpi" : "lodpi")" }
    }

    static func mode(_ m: CGDisplayMode) -> Mode {
        Mode(width: m.width, height: m.height, pixelWidth: m.pixelWidth, pixelHeight: m.pixelHeight, hz: m.refreshRate)
    }

    static func externalID() -> CGDirectDisplayID? { Gamma.externalID() }

    static func allModes(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        return (CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode] ?? []).filter { $0.isUsableForDesktopGUI() }
    }

    /// Modos únicos (resolución + HiDPI) con su frecuencia más alta.
    static func list() -> [Mode] {
        guard let id = externalID() else { return [] }
        var best: [String: Mode] = [:]
        for m in allModes(id).map(mode) where (best[m.id]?.hz ?? -1) < m.hz { best[m.id] = m }
        return best.values.sorted { ($0.width, $0.hidpi ? 1 : 0) > ($1.width, $1.hidpi ? 1 : 0) }
    }

    static func current() -> Mode? {
        guard let id = externalID(), let m = CGDisplayCopyDisplayMode(id) else { return nil }
        return mode(m)
    }

    /// Acepta "3840x1620", "3840x1620@hidpi" o "3840x1620@lodpi". Sin sufijo prefiere HiDPI.
    static func parse(_ s: String) -> (Int, Int, Bool?)? {
        let parts = s.lowercased().split(separator: "@")
        let wh = parts[0].split(separator: "x").compactMap { Int($0) }
        guard wh.count == 2 else { return nil }
        let dpi: Bool? = parts.count > 1 ? parts[1].hasPrefix("hidpi") : nil
        return (wh[0], wh[1], dpi)
    }

    @discardableResult
    static func apply(_ spec: String) -> Bool {
        guard let id = externalID(), let (w, h, dpi) = parse(spec) else { return false }
        let candidates = allModes(id).filter { $0.width == w && $0.height == h && (dpi == nil || ($0.pixelWidth > $0.width) == dpi!) }
        guard let target = candidates.max(by: { (($0.pixelWidth > $0.width ? 1 : 0), $0.refreshRate) < (($1.pixelWidth > $1.width ? 1 : 0), $1.refreshRate) }) else { return false }
        if let cur = CGDisplayCopyDisplayMode(id), mode(cur) == mode(target) { return true }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        CGConfigureDisplayWithDisplayMode(config, id, target, nil)
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    static var locked: String? {
        get { CLI.defaults.string(forKey: key) }
        set { CLI.defaults.set(newValue, forKey: key) }
    }

    /// La app llama a esto al iniciar: reaplica la resolución fijada cuando cambia la configuración.
    static func startWatching() {
        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            guard !flags.contains(.beginConfigurationFlag) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { Resolution.enforce() }
        }, nil)
        enforce()
    }

    /// Pantallas conectadas en la última comprobación (para distinguir "abrir la tapa" de "el usuario cambió la resolución").
    /// Tras abrir/cerrar la tapa, macOS puede cambiar el modo varias veces: durante este margen se reaplica.
    private static var graceUntil = Date.distantPast
    private static var lastDisplays: Set<CGDirectDisplayID> = []

    static func onlineDisplays() -> Set<CGDirectDisplayID> {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16); var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        return Set(ids.prefix(Int(n)))
    }

    /// Si cambiaron las pantallas conectadas (tapa, monitor), reaplica la fijada.
    /// Si son las mismas, el cambio lo hizo el usuario: esa pasa a ser la fijada.
    static func enforce() {
        let displays = onlineDisplays()
        defer { lastDisplays = displays }
        guard let spec = locked, let cur = current() else { return }
        if displays != lastDisplays { graceUntil = Date().addingTimeInterval(6) }
        guard cur.id != spec else { return }
        if Date() < graceUntil { apply(spec) } else { locked = cur.id }
    }
}
