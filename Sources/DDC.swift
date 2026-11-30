import Foundation
import IOKit
import CoreGraphics

@_silgen_name("IOAVServiceCreateWithService") func IOAVServiceCreateWithService(_ a: CFAllocator?, _ s: io_service_t) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOAVServiceReadI2C") func IOAVServiceReadI2C(_ s: CFTypeRef, _ chip: UInt32, _ off: UInt32, _ buf: UnsafeMutableRawPointer, _ len: UInt32) -> IOReturn
@_silgen_name("IOAVServiceWriteI2C") func IOAVServiceWriteI2C(_ s: CFTypeRef, _ chip: UInt32, _ off: UInt32, _ buf: UnsafeMutableRawPointer, _ len: UInt32) -> IOReturn

final class DDC {
    static let shared = DDC()
    private var svc: CFTypeRef?
    private let q = DispatchQueue(label: "ddc")
    init() { svc = DDC.findExternal() }

    static func findExternal() -> CFTypeRef? {
        var it = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var s = IOIteratorNext(it)
        while s != 0 {
            let loc = IORegistryEntryCreateCFProperty(s, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            if loc == "External", let av = IOAVServiceCreateWithService(kCFAllocatorDefault, s)?.takeRetainedValue() {
                IOObjectRelease(s); return av
            }
            IOObjectRelease(s); s = IOIteratorNext(it)
        }
        return nil
    }
    var available: Bool { svc != nil }

    private func write(_ payload: [UInt8]) -> Bool {
        guard let svc else { return false }
        var d = payload
        var chk: UInt8 = 0x6E ^ 0x51
        for b in d { chk ^= b }
        d.append(chk)
        var ok = false
        for _ in 0..<2 {
            ok = d.withUnsafeMutableBytes { IOAVServiceWriteI2C(svc, 0x37, 0x51, $0.baseAddress!, UInt32($0.count)) } == KERN_SUCCESS
            usleep(10_000)
            if ok { break }
        }
        return ok
    }

    /// returns (current, max) or nil if unsupported
    /// `patient`: reintenta ~3 s (útil justo después de escribir). Por defecto, 3 intentos rápidos.
    func get(_ vcp: UInt8, patient: Bool = false) -> (Int, Int)? {
        q.sync {
            guard let svc else { return nil }
            // Tras una escritura, algunos Samsung tardan ~1 s en volver a responder lecturas.
            for attempt in 0..<(patient ? 14 : 3) {
                guard write([0x82, 0x01, vcp]) else { usleep(150_000); continue }
                usleep(40_000)
                var buf = [UInt8](repeating: 0, count: 12)
                let r = buf.withUnsafeMutableBytes { IOAVServiceReadI2C(svc, 0x37, 0x51, $0.baseAddress!, 12) }
                // buf: 6E 88 02 result vcp type maxH maxL curH curL chk
                if r == KERN_SUCCESS, buf[2] == 0x02, buf[4] == vcp {
                    if buf[3] != 0 { return nil }
                    return (Int(buf[8]) << 8 | Int(buf[9]), Int(buf[6]) << 8 | Int(buf[7]))
                }
                usleep(patient && attempt >= 2 ? 200_000 : 30_000)
            }
            return nil
        }
    }
    @discardableResult func set(_ vcp: UInt8, _ v: Int) -> Bool {
        q.sync { write([0x84, 0x03, vcp, UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]) }
    }
}

let vcpNames: [UInt8: String] = [
    0x02: "New control value", 0x04: "Reset fábrica", 0x05: "Reset brillo/contraste", 0x08: "Reset color",
    0x0B: "Paso temp. color", 0x0C: "Temperatura color", 0x10: "Brillo", 0x12: "Contraste", 0x14: "Preset de color",
    0x16: "Ganancia rojo", 0x18: "Ganancia verde", 0x1A: "Ganancia azul", 0x52: "Active control", 0x60: "Entrada",
    0x62: "Volumen", 0x6C: "Black level rojo", 0x6E: "Black level verde", 0x70: "Black level azul",
    0x72: "Gamma", 0x86: "Escalado", 0x87: "Nitidez", 0x8A: "Saturación", 0x8D: "Mute", 0x90: "Tono (hue)",
    0xAA: "Orientación", 0xAC: "Frecuencia H", 0xAE: "Frecuencia V", 0xB2: "Tipo subpíxel", 0xB6: "Tecnología",
    0xC0: "Horas de uso", 0xC6: "App enable key", 0xC8: "Controlador", 0xC9: "Versión firmware",
    0xCA: "OSD", 0xCC: "Idioma OSD", 0xD6: "Modo energía", 0xDC: "Modo de imagen", 0xDF: "Versión MCCS",
    0xE0: "Fabricante E0", 0xE1: "Fabricante E1", 0xE2: "Fabricante E2", 0xF0: "Fabricante F0",
]

// Atenuación por software (gamma) — permite bajar más allá del mínimo del hardware
enum Gamma {
    static func externalID() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8); var n: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) == 0 }
    }
    static func dim(_ factor: Double, warm: Double = 0) {
        guard let id = externalID() else { return }
        let f = Float(max(0.05, min(1, factor)))
        let w = Float(warm)
        CGSetDisplayTransferByFormula(id, 0, f, 1, 0, f * (1 - 0.1 * w), 1, 0, f * (1 - 0.45 * w), 1)
    }
    static func reset() { CGDisplayRestoreColorSyncSettings() }
}
