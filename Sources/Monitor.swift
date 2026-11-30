import AppKit
import SwiftUI

struct Control: Identifiable { let id: UInt8; var cur: Double; var max: Int }

// MARK: - Presets (guardados en ~/.odysseymenu/presets.json)

struct Preset: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var brightness: Double   // % del máximo del monitor
    var contrast: Double     // % del máximo del monitor
    var dim: Double          // atenuación por software, 5…100
    var warm: Double         // tono cálido por software, 0…100

    static let defaults: [Preset] = [
        Preset(name: "☀️ Máx", brightness: 100, contrast: 100, dim: 100, warm: 0),
        Preset(name: "🌤 Día", brightness: 70, contrast: 75, dim: 100, warm: 0),
        Preset(name: "🌙 Noche", brightness: 10, contrast: 60, dim: 80, warm: 40),
        Preset(name: "🕯 Cueva", brightness: 0, contrast: 50, dim: 40, warm: 70),
    ]
}

enum PresetStore {
    static var url: URL { ConfigDir.root.appendingPathComponent("presets.json") }

    static func load() -> [Preset] {
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([Preset].self, from: data) else { return Preset.defaults }
        return list
    }

    static func save(_ list: [Preset]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(list) else { return }
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

// MARK: - Monitor (DDC/CI + atenuación por software)

@MainActor
final class Monitor: ObservableObject {
    @Published var nombre = "—"
    @Published var info = ""
    @Published var ctrls: [UInt8: Control] = [:]
    @Published var dim: Double = 100
    @Published var calido: Double = 0
    @Published var scan: [(UInt8, Int, Int)] = []
    @Published var escaneando = false
    @Published var hdr = ""
    @Published var report: [MonitorReport.Section] = []
    @Published var log = ""
    @Published var tab = UserDefaults.standard.integer(forKey: "tab") {
        didSet { UserDefaults.standard.set(tab, forKey: "tab") }
    }
    @Published var rawCode = "10"
    @Published var rawVal = ""
    @Published var presets: [Preset] = PresetStore.load()
    @Published var newPresetName = ""
    @Published var launchAtLogin = LoginItem.isEnabled {
        didSet { LoginItem.set(launchAtLogin) }
    }

    let principales: [UInt8] = [0x10, 0x12, 0x62, 0x16, 0x18, 0x1A, 0x14, 0x0C, 0x87, 0x8A, 0x72, 0xDC, 0x60, 0xD6, 0x8D]

    init() {
        // La primera vez, la app queda configurada para abrirse al iniciar sesión.
        if !UserDefaults.standard.bool(forKey: "loginItemConfigured") {
            UserDefaults.standard.set(true, forKey: "loginItemConfigured")
            launchAtLogin = true
        }
    }

    /// true mientras se leen los controles secundarios (color, avanzado…).
    @Published var cargando = false
    /// Códigos que el monitor no soporta (no se muestran ni como fila provisional).
    @Published var unsupported: Set<UInt8> = []
    /// true hasta que termina la primera lectura del monitor.
    @Published var firstLoad = true

    /// Carga en dos fases: brillo y contraste primero (lo que se usa al abrir el panel),
    /// luego el resto de controles y, al final, la info del sistema.

    func cargar() {
        let first: [UInt8] = [0x10, 0x12]
        let rest = principales.filter { !first.contains($0) }
        cargando = true
        DispatchQueue.global().async {
            func read(_ codes: [UInt8]) -> [UInt8: Control] {
                var r: [UInt8: Control] = [:]
                for c in codes {
                    if let (v, m) = DDC.shared.get(c), m > 0 || c == 0x60 || c == 0xDC { r[c] = Control(id: c, cur: Double(v), max: m) }
                }
                return r
            }
            let a = read(first)
            DispatchQueue.main.async { self.ctrls.merge(a) { $1 }; self.syncGeneral() }
            let b = read(rest)
            DispatchQueue.main.async {
                let all = a.merging(b) { $1 }
                self.unsupported = Set(self.principales.filter { all[$0] == nil })
                self.ctrls = all
                self.syncGeneral()
                self.cargando = false
                self.firstLoad = false
                self.log = DDC.shared.available ? "DDC conectado · \(self.ctrls.count) controles" : "⚠️ Sin DDC (¿monitor desconectado o DDC/CI apagado?)"
            }
            let info = Self.sysInfo()
            let report = MonitorReport.build()
            DispatchQueue.main.async {
                self.report = report
                self.info = info.1; self.nombre = info.0
                if let s = NSScreen.screens.first(where: { $0.localizedName.contains("Odyssey") || $0 != NSScreen.screens.last }) {
                    self.hdr = "EDR potencial: \(String(format: "%.1f", s.maximumPotentialExtendedDynamicRangeColorComponentValue))x · actual: \(String(format: "%.1f", s.maximumExtendedDynamicRangeColorComponentValue))x"
                }
            }
        }
    }

    /// Vuelve a leer la ficha (resolución, perfil, HDR…) sin recargar los controles DDC.
    func refreshReport() {
        DispatchQueue.global().async {
            let r = MonitorReport.build()
            DispatchQueue.main.async { self.report = r }
        }
    }

    nonisolated static func sysInfo() -> (String, String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPDisplaysDataType"]; let o = Pipe(); p.standardOutput = o
        try? p.run(); p.waitUntilExit()
        let t = String(data: o.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        var name = "Monitor externo"; var lines: [String] = []; var on = false
        for l in t.split(separator: "\n") {
            let s = l.trimmingCharacters(in: .whitespaces)
            let ind = l.prefix { $0 == " " }.count
            if ind == 8 && s.hasSuffix(":") { on = !s.hasPrefix("Color LCD"); if on { name = String(s.dropLast()) }; continue }
            if on && ind > 8 { lines.append(s) }
        }
        return (name, lines.joined(separator: "\n"))
    }

    /// Escribe por DDC sin acumular cola: si llegan muchos valores seguidos (un deslizador),
    /// solo se envía el último de cada control.
    func set(_ c: UInt8, _ v: Double) { DDCWriter.shared.enqueue(c, Int(v)) }

    /// Como `set`, pero si es el brillo, pone el contraste en el mismo porcentaje.
    /// Posición de la barra «Brillo general» (0–100).
    @Published var general: Double = 50
    /// Punto de partida del arrastre: (barra, brillo %, contraste %).
    private var anchor: (g: Double, b: Double, c: Double)?

    func syncGeneral() {
        guard let b = ctrls[0x10], b.max > 0, let c = ctrls[0x12], c.max > 0 else { return }
        general = max(b.cur / Double(b.max), c.cur / Double(c.max)) * 100
    }

    private func pct(_ code: UInt8) -> Double {
        guard let c = ctrls[code], c.max > 0 else { return 0 }
        return c.cur / Double(c.max) * 100
    }

    /// Mueve brillo y contraste juntos conservando su relación (los ajustes individuales se respetan):
    /// al subir, cada uno recorre la misma fracción de lo que le falta hasta el 100 %;
    /// al bajar, cada uno se reduce en la misma proporción. Barra 100 % = ambos al máximo, 0 % = ambos a 0.
    func setGeneral(_ p: Double, send: Bool = true) {
        guard let b = ctrls[0x10], b.max > 0, let c = ctrls[0x12], c.max > 0 else { return }
        let a = anchor ?? (general, pct(0x10), pct(0x12))
        if anchor == nil { anchor = a }
        let g1 = min(100, max(0, p))
        func move(_ v0: Double) -> Double {
            if g1 >= a.g { return a.g >= 100 ? v0 : v0 + (100 - v0) * (g1 - a.g) / (100 - a.g) }
            return a.g <= 0 ? v0 : v0 * g1 / a.g
        }
        general = g1
        let bv = (move(a.b) / 100 * Double(b.max)).rounded(), cv = (move(a.c) / 100 * Double(c.max)).rounded()
        ctrls[0x10]?.cur = bv; ctrls[0x12]?.cur = cv
        if send { set(0x10, bv); set(0x12, cv); anchor = nil }
    }

    func apply(_ p: Preset) {
        for (k, v) in [(UInt8(0x10), p.brightness), (0x12, p.contrast)] {
            if let m = ctrls[k]?.max { let val = (v / 100 * Double(m)).rounded(); ctrls[k]?.cur = val; set(k, val) }
        }
        dim = p.dim; calido = p.warm; Gamma.dim(p.dim / 100, warm: p.warm / 100)
    }

    private func percent(_ code: UInt8) -> Double {
        guard let c = ctrls[code], c.max > 0 else { return 0 }
        return (c.cur / Double(c.max) * 100).rounded()
    }

    /// Guarda los valores actuales como un preset nuevo.
    func saveCurrentAsPreset() {
        let name = newPresetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        presets.append(Preset(name: name, brightness: percent(0x10), contrast: percent(0x12), dim: dim, warm: calido))
        PresetStore.save(presets)
        newPresetName = ""
    }

    func delete(_ p: Preset) {
        presets.removeAll { $0.id == p.id }
        PresetStore.save(presets)
    }

    func restoreDefaultPresets() {
        presets = Preset.defaults
        PresetStore.save(presets)
    }

    func reloadPresets() { presets = PresetStore.load() }

    func escanear() {
        escaneando = true; scan = []
        DispatchQueue.global().async {
            var r: [(UInt8, Int, Int)] = []
            for c in UInt8(0x01)...UInt8(0xFF) { if let (v, m) = DDC.shared.get(c) { r.append((c, v, m)) } }
            DispatchQueue.main.async { self.scan = r; self.escaneando = false }
        }
    }
}


final class DDCWriter: @unchecked Sendable {
    static let shared = DDCWriter()
    private let lock = NSLock()
    private var pending: [UInt8: Int] = [:]
    private var order: [UInt8] = []
    private var lastSent: [UInt8: Int] = [:]
    private var running = false
    /// Pausa entre órdenes: si llegan muy seguidas, el monitor descarta las siguientes.
    private let gap: useconds_t = 120_000
    /// Tras dejar de mover la barra, se reenvía el valor final para asegurar que se aplicó.
    private let settle: TimeInterval = 0.6

    func enqueue(_ code: UInt8, _ value: Int) {
        lock.lock()
        if pending[code] == nil { order.append(code) }
        pending[code] = value
        let start = !running
        running = true
        lock.unlock()
        if start { DispatchQueue.global(qos: .userInitiated).async { self.drain() } }
    }

    private func drain() {
        var sent: [UInt8: Int] = [:]
        while true {
            lock.lock()
            if order.isEmpty {
                running = false
                lock.unlock()
                break
            }
            let code = order.removeFirst()
            let value = pending.removeValue(forKey: code)
            lock.unlock()
            if let value { DDC.shared.set(code, value); sent[code] = value; usleep(gap) }
        }
        // Confirmación: reenvía los valores finales una vez, pasado un momento sin cambios.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + settle) {
            self.lock.lock()
            let busy = self.running
            for (code, value) in sent where self.pending[code] == nil { self.lastSent[code] = value }
            self.lock.unlock()
            guard !busy else { return }
            for (code, value) in sent.sorted(by: { $0.key < $1.key }) { DDC.shared.set(code, value); usleep(self.gap) }
        }
    }
}
