import AppKit
import IOKit

// MARK: - Ficha del monitor (EDID + DDC + macOS)
//
// El EDID es la "ficha de fábrica" que el monitor envía al conectarse: fabricante, modelo,
// número de serie, fecha, tamaño, primarios de color, punto blanco y metadatos HDR.

struct EDID {
    let raw: [UInt8]

    /// EDID del primer monitor externo (no Apple) encontrado en el IORegistry.
    static func external() -> EDID? {
        var it = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOService"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var s = IOIteratorNext(it)
        while s != 0 {
            defer { IOObjectRelease(s); s = IOIteratorNext(it) }
            guard let data = IORegistryEntryCreateCFProperty(s, "EDID" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data, data.count >= 128 else { continue }
            let e = EDID(raw: [UInt8](data))
            if e.valid && e.manufacturer != "APP" { return e }
        }
        return nil
    }

    var valid: Bool { raw.count >= 128 && raw[0...7] == [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00] }

    var manufacturer: String {
        let v = UInt16(raw[8]) << 8 | UInt16(raw[9])
        return String([(v >> 10) & 31, (v >> 5) & 31, v & 31].map { Character(UnicodeScalar(UInt8($0) + 64)) })
    }
    var productID: Int { Int(raw[10]) | Int(raw[11]) << 8 }
    var serialNumber: UInt32 { UInt32(raw[12]) | UInt32(raw[13]) << 8 | UInt32(raw[14]) << 16 | UInt32(raw[15]) << 24 }
    var week: Int { Int(raw[16]) }
    var year: Int { Int(raw[17]) + 1990 }
    var version: String { "\(raw[18]).\(raw[19])" }
    var sizeCM: (Int, Int) { (Int(raw[21]), Int(raw[22])) }
    var diagonalInches: Double { (Double(sizeCM.0 * sizeCM.0 + sizeCM.1 * sizeCM.1)).squareRoot() / 2.54 }
    var gamma: Double { raw[23] == 0xFF ? 0 : Double(raw[23]) / 100 + 1 }
    var digital: Bool { raw[20] & 0x80 != 0 }

    private func descriptor(_ tag: UInt8) -> String? {
        for i in stride(from: 54, to: 126, by: 18) where raw[i] == 0 && raw[i + 1] == 0 && raw[i + 3] == tag {
            let bytes = raw[(i + 5)..<(i + 18)].prefix { $0 != 0x0A }
            return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
    var name: String? { descriptor(0xFC) }
    var serialString: String? { descriptor(0xFF) }

    // Primarios y blanco en coordenadas CIE 1931 xy
    typealias XY = (x: Double, y: Double)
    private func coord(_ hi: UInt8, _ lo: UInt8) -> Double { Double(Int(hi) << 2 | Int(lo)) / 1024 }
    var red: XY { (coord(raw[27], raw[25] >> 6 & 3), coord(raw[28], raw[25] >> 4 & 3)) }
    var green: XY { (coord(raw[29], raw[25] >> 2 & 3), coord(raw[30], raw[25] & 3)) }
    var blue: XY { (coord(raw[31], raw[26] >> 6 & 3), coord(raw[32], raw[26] >> 4 & 3)) }
    var white: XY { (coord(raw[33], raw[26] >> 2 & 3), coord(raw[34], raw[26] & 3)) }

    /// Temperatura de color aproximada del blanco (fórmula de McCamy).
    var whiteKelvin: Int {
        let n = (white.x - 0.3320) / (0.1858 - white.y)
        return Int((449 * n * n * n + 3525 * n * n + 6823.3 * n + 5520.33).rounded())
    }

    // Metadatos HDR del bloque CTA-861
    struct HDRInfo { var sdr = false, pq = false, hlg = false, maxNits = 0, maxFALL = 0, bt2020 = false, dciP3 = false }
    var hdr: HDRInfo {
        var h = HDRInfo()
        for e in stride(from: 128, to: raw.count, by: 128) where raw[e] == 0x02 {
            let end = min(e + Int(raw[e + 2]), e + 127)
            var i = e + 4
            while i < end {
                let tag = raw[i] >> 5, len = Int(raw[i] & 31)
                if tag == 7, len >= 2, i + len < raw.count {
                    let b = Array(raw[(i + 1)...(i + len)])
                    if b[0] == 6 {
                        h.sdr = b[1] & 1 != 0; h.pq = b[1] & 4 != 0; h.hlg = b[1] & 8 != 0
                        if len >= 4 { h.maxNits = Int((50 * pow(2, Double(b[3]) / 32)).rounded()) }
                        if len >= 5 { h.maxFALL = Int((50 * pow(2, Double(b[4]) / 32)).rounded()) }
                    }
                    if b[0] == 5 { h.bt2020 = b[1] & 0xE0 != 0; h.dciP3 = len >= 3 && b[2] & 0x80 != 0 }
                }
                i += 1 + len
            }
        }
        return h
    }

    // Cobertura de gamas: área de la intersección de triángulos en xy
    static let sRGB: [XY] = [(0.64, 0.33), (0.30, 0.60), (0.15, 0.06)]
    static let displayP3: [XY] = [(0.680, 0.320), (0.265, 0.690), (0.150, 0.060)]
    static let rec2020: [XY] = [(0.708, 0.292), (0.170, 0.797), (0.131, 0.046)]

    var gamut: [XY] { [red, green, blue] }

    func coverage(of target: [XY]) -> Double {
        Self.area(Self.clip(target, by: gamut)) / Self.area(target) * 100
    }

    private static func area(_ p: [XY]) -> Double {
        guard p.count > 2 else { return 0 }
        var a = 0.0
        for i in p.indices { let j = (i + 1) % p.count; a += p[i].x * p[j].y - p[j].x * p[i].y }
        return abs(a) / 2
    }

    /// Sutherland–Hodgman: recorta `subject` con el triángulo convexo `clip`.
    private static func clip(_ subject: [XY], by clip: [XY]) -> [XY] {
        let ccw = (clip[1].x - clip[0].x) * (clip[2].y - clip[0].y) - (clip[1].y - clip[0].y) * (clip[2].x - clip[0].x) > 0
        func inside(_ p: XY, _ a: XY, _ b: XY) -> Bool {
            let c = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            return ccw ? c >= 0 : c <= 0
        }
        func intersect(_ p: XY, _ q: XY, _ a: XY, _ b: XY) -> XY {
            let a1 = q.y - p.y, b1 = p.x - q.x, c1 = a1 * p.x + b1 * p.y
            let a2 = b.y - a.y, b2 = a.x - b.x, c2 = a2 * a.x + b2 * a.y
            let d = a1 * b2 - a2 * b1
            return ((b2 * c1 - b1 * c2) / d, (a1 * c2 - a2 * c1) / d)
        }
        var out = subject
        for i in clip.indices {
            let a = clip[i], b = clip[(i + 1) % clip.count]
            let input = out; out = []
            guard !input.isEmpty else { break }
            var prev = input.last!
            for cur in input {
                if inside(cur, a, b) {
                    if !inside(prev, a, b) { out.append(intersect(prev, cur, a, b)) }
                    out.append(cur)
                } else if inside(prev, a, b) { out.append(intersect(prev, cur, a, b)) }
                prev = cur
            }
        }
        return out
    }
}

// MARK: - Informe completo

enum MonitorReport {
    struct Section { let title: String; let rows: [(String, String)] }

    static func build() -> [Section] {
        var sections: [Section] = []
        let f2 = { (v: Double) in String(format: "%.3f", v) }

        if let e = EDID.external() {
            sections.append(Section(title: "Identificación", rows: [
                ("Modelo", e.name ?? "—"),
                ("Fabricante", e.manufacturer == "SAM" ? "Samsung (SAM)" : e.manufacturer),
                ("N.º de serie", e.serialString ?? "—"),
                ("Serie numérica", String(e.serialNumber)),
                ("ID de producto", String(format: "0x%04X (%d)", e.productID, e.productID)),
                ("Fabricado", "semana \(e.week) de \(e.year)"),
                ("Versión EDID", e.version),
            ]))
            let h = e.hdr
            sections.append(Section(title: "Panel y color", rows: [
                ("Tamaño", String(format: "%d × %d cm (%.0f\")", e.sizeCM.0, e.sizeCM.1, e.diagonalInches)),
                ("Gamma de fábrica", String(format: "%.2f", e.gamma)),
                ("Punto blanco", "x \(f2(e.white.x)) · y \(f2(e.white.y)) (≈ \(e.whiteKelvin) K)"),
                ("Rojo", "x \(f2(e.red.x)) · y \(f2(e.red.y))"),
                ("Verde", "x \(f2(e.green.x)) · y \(f2(e.green.y))"),
                ("Azul", "x \(f2(e.blue.x)) · y \(f2(e.blue.y))"),
                ("Cobertura sRGB", String(format: "%.0f %%", e.coverage(of: EDID.sRGB))),
                ("Cobertura Display P3", String(format: "%.0f %%", e.coverage(of: EDID.displayP3))),
                ("Cobertura Rec.2020", String(format: "%.0f %%", e.coverage(of: EDID.rec2020))),
                ("HDR", [h.pq ? "HDR10 (PQ)" : nil, h.hlg ? "HLG" : nil].compactMap { $0 }.joined(separator: ", ").ifEmpty("no")),
                ("Brillo máx. HDR", h.maxNits > 0 ? "\(h.maxNits) nits (promedio \(h.maxFALL))" : "—"),
                ("Colorimetría", [h.bt2020 ? "BT.2020" : nil, h.dciP3 ? "DCI-P3" : nil].compactMap { $0 }.joined(separator: ", ").ifEmpty("—")),
            ]))
        }

        var mac: [(String, String)] = []
        if let s = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) == 0 } ?? false }) {
            let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            if let mode = CGDisplayCopyDisplayMode(id) {
                mac.append(("Parece", "\(mode.width) × \(mode.height)"))
                mac.append(("Renderiza a", "\(mode.pixelWidth) × \(mode.pixelHeight)\(mode.pixelWidth > mode.width ? " (HiDPI)" : "")"))
                mac.append(("Frecuencia", String(format: "%.0f Hz", mode.refreshRate)))
            }
            mac.append(("Perfil de color", s.colorSpace?.localizedName ?? "—"))
            let potential = s.maximumPotentialExtendedDynamicRangeColorComponentValue
            mac.append(("HDR en macOS", potential > 1 ? String(format: "activado (EDR %.1fx)", potential) : "desactivado"))
        }
        if !mac.isEmpty { sections.append(Section(title: "macOS", rows: mac)) }

        if DDC.shared.available {
            var ddc: [(String, String)] = []
            if let (v, _) = DDC.shared.get(0xDF) { ddc.append(("MCCS", "\(v >> 8).\(v & 0xFF)")) }
            if let (v, _) = DDC.shared.get(0xC9) { ddc.append(("Firmware", "\(v >> 8).\(v & 0xFF)")) }
            if let (v, _) = DDC.shared.get(0xC8) { ddc.append(("Controlador", String(v))) }
            if let (v, _) = DDC.shared.get(0xB6) { ddc.append(("Tecnología", v == 3 ? "LCD (matriz activa)" : String(v))) }
            sections.append(Section(title: "DDC/CI", rows: ddc))
        }
        return sections
    }

    static func text(_ sections: [Section]) -> String {
        sections.map { s in
            "\(s.title)\n" + s.rows.map { "  \($0.0.padding(toLength: 22, withPad: " ", startingAt: 0)) \($0.1)" }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
