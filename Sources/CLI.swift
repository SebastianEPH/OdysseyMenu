import AppKit
import Foundation

// MARK: - Modo terminal
//
// El mismo ejecutable de la app funciona como comando: si recibe argumentos, ejecuta
// la orden y sale sin abrir el panel. Lo que depende de la app abierta (atenuación y tono
// cálido por software, recargar ícono/presets, actualizar) se le envía por
// DistributedNotificationCenter.

enum RemoteCommand {
    static let name = Notification.Name("io.github.sebastianeph.odysseymenu.command")

    static func send(_ cmd: String, _ args: [String: String] = [:]) {
        var info = args; info["cmd"] = cmd
        DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: info, deliverImmediately: true)
    }
}

enum CLI {
    static let bundleID = "io.github.sebastianeph.odysseymenu"
    /// Versión del bundle real, aunque se ejecute desde el enlace `odysseymenu`.
    static var version: String {
        let exe = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
        let app = exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    /// Preferencias de la app. Dentro del bundle es `.standard`; desde el enlace de terminal, el mismo dominio por nombre.
    static var defaults: UserDefaults {
        Bundle.main.bundleIdentifier == bundleID ? .standard : (UserDefaults(suiteName: bundleID) ?? .standard)
    }

    /// Controles con nombre: alias → código VCP.
    static let controls: [(names: [String], code: UInt8)] = [
        (["brillo", "brightness"], 0x10), (["contraste", "contrast"], 0x12), (["volumen", "volume"], 0x62),
        (["rojo", "red"], 0x16), (["verde", "green"], 0x18), (["azul", "blue"], 0x1A),
        (["nitidez", "sharpness"], 0x87), (["saturacion", "saturation"], 0x8A), (["temperatura", "temperature"], 0x0C),
        (["gamma"], 0x72), (["preset-color", "color-preset"], 0x14), (["modo-imagen", "picture-mode"], 0xDC),
        (["entrada", "input"], 0x60), (["energia", "power"], 0xD6), (["mute", "silencio"], 0x8D),
    ]
    static let inputs: [String: Int] = ["dp": 15, "displayport": 15, "hdmi1": 17, "hdmi2": 18, "usbc": 27, "usb-c": 27]

    static var shouldRun: Bool {
        let a = CommandLine.arguments.dropFirst()
        // macOS a veces pasa -psn_… al abrir desde Finder; eso no es una orden.
        return !a.isEmpty && !a.allSatisfy { $0.hasPrefix("-psn_") || $0.hasPrefix("-NS") }
    }

    static func run() -> Never {
        var args = Array(CommandLine.arguments.dropFirst())
        let json = args.contains("--json"); args.removeAll { $0 == "--json" }
        let cmd = args.first?.lowercased() ?? "help"
        let rest = Array(args.dropFirst())
        do {
            try MainActor.assumeIsolated { try dispatch(cmd, rest, json: json) }
            exit(0)
        } catch let e as CLIError {
            FileHandle.standardError.write(Data("error: \(e.message)\n".utf8))
            exit(e.code)
        } catch {
            FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    struct CLIError: Error { let message: String; var code: Int32 = 1 }

    // MARK: Órdenes

    @MainActor
    static func dispatch(_ cmd: String, _ a: [String], json: Bool) throws {
        switch cmd {
        case "help", "-h", "--help", "ayuda": print(help)
        case "version", "-v", "--version": print(version)
        case "status", "estado": try status(json: json)
        case "list", "controles": for c in controls { print("\(c.names.joined(separator: ", "))  (0x\(hex(c.code)))") }
        case "get": try get(arg(a, 0, "control"), json: json)
        case "set": try set(arg(a, 0, "control"), arg(a, 1, "valor"))
        case "input", "entrada": try setInput(arg(a, 0, "dp|hdmi1|hdmi2|usbc"))
        case "off", "apagar": try ddcSet(0xD6, 4); print("Pantalla apagada")
        case "on", "encender": try ddcSet(0xD6, 1); print("Pantalla encendida")
        case "reset-color": try ddcSet(0x08, 1); print("Colores de fábrica restaurados")
        case "scan", "escanear": try scan(json: json)
        case "info": print(MonitorReport.text(MonitorReport.build()))
        case "dim", "atenuar": try software(dim: arg(a, 0, "5-100"))
        case "warm", "calido": try software(warm: arg(a, 0, "0-100"))
        case "reset-software": try requireApp(); RemoteCommand.send("software", ["dim": "100", "warm": "0"]); print("Atenuación y tono restaurados")
        case "preset": try preset(a, json: json)
        case "icon", "icono": try icon(a)
        case "login": try login(a)
        case "auto-update": try flag("autoCheckUpdates", a)
        case "link-contrast", "contraste-con-brillo": try flag("linkContrast", a)
        case "general": try general(a)
        case "brightness-keys", "teclas-brillo":
            if let v = try onOff(a) { try requireApp(); RemoteCommand.send("brightnessKeys", ["on": v ? "1" : "0"]); defaults.set(v, forKey: "brightnessKeys") }
            print("teclas de brillo: \(defaults.object(forKey: "brightnessKeys") as? Bool ?? true ? "on" : "off")")
        case "backup": try backup(a)
        case "update", "actualizar": try update(a)
        case "app": try app(a)
        case "resolution", "resolucion", "res": try resolution(a, json: json)
        default:
            // Atajo: `odysseymenu brillo 50` = `set brillo 50`, `odysseymenu brillo` = `get brillo`
            if let code = try? resolve(cmd) {
                if let v = a.first { try set(cmd, v) } else { try get(String(format: "0x%02X", code), json: json) }
            } else { throw CLIError(message: "orden desconocida «\(cmd)». Usa `odysseymenu help`.", code: 2) }
        }
    }

    // MARK: DDC

    static func requireDDC() throws {
        guard DDC.shared.available else { throw CLIError(message: "sin DDC: ¿monitor desconectado o DDC/CI apagado en el OSD?", code: 3) }
    }

    static func resolve(_ s: String) throws -> UInt8 {
        let k = s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        if let c = controls.first(where: { $0.names.contains(k) }) { return c.code }
        let h = k.hasPrefix("0x") ? String(k.dropFirst(2)) : k
        if let v = UInt8(h, radix: 16), k.hasPrefix("0x") || h.count == 2 { return v }
        throw CLIError(message: "control desconocido «\(s)». Usa `odysseymenu list` o un código como 0x10.", code: 2)
    }

    static func name(of code: UInt8) -> String {
        controls.first { $0.code == code }?.names.first ?? vcpNames[code] ?? "0x\(hex(code))"
    }

    static func hex(_ c: UInt8) -> String { String(format: "%02X", c) }

    /// Escribe y, para controles legibles, comprueba que el monitor lo aplicó (reintenta hasta 3 veces).
    static func ddcSet(_ code: UInt8, _ v: Int, verify: Bool = true) throws {
        try requireDDC()
        let readable: Set<UInt8> = [0x10, 0x12, 0x62, 0x16, 0x18, 0x1A, 0x87, 0x0C, 0x14]
        for attempt in 0..<3 {
            guard DDC.shared.set(code, v) else { throw CLIError(message: "el monitor no aceptó la escritura en 0x\(hex(code))") }
            guard verify, readable.contains(code) else { return }
            usleep(300_000)
            if let (cur, _) = DDC.shared.get(code, patient: true), cur == v { return }
            if attempt == 2 { throw CLIError(message: "el monitor no aplicó 0x\(hex(code)) = \(v)") }
        }
    }

    static func get(_ control: String, json: Bool) throws {
        try requireDDC()
        let code = try resolve(control)
        guard let (v, m) = DDC.shared.get(code, patient: true) else { throw CLIError(message: "el monitor no respondió a 0x\(hex(code))") }
        if json { print(#"{"control":"\#(name(of: code))","code":"0x\#(hex(code))","value":\#(v),"max":\#(m)}"#) }
        else { print("\(name(of: code)): \(v) / \(m)") }
    }

    /// Valor absoluto, porcentaje ("50%") o relativo ("+10", "-5", "+10%").
    static func set(_ control: String, _ raw: String) throws {
        try requireDDC()
        let code = try resolve(control)
        if code == 0x60, let v = inputs[raw.lowercased()] { try ddcSet(code, v); print("entrada: \(raw)"); return }
        var s = raw
        let relative = s.hasPrefix("+") || s.hasPrefix("-")
        let percent = s.hasSuffix("%")
        if percent { s.removeLast() }
        guard let n = Double(s) else { throw CLIError(message: "valor no válido «\(raw)»", code: 2) }
        var value = n
        if percent || relative {
            guard let (cur, m) = DDC.shared.get(code) else { throw CLIError(message: "no se pudo leer 0x\(hex(code)) para calcular el valor") }
            let delta = percent ? n / 100 * Double(m) : n
            value = relative ? Double(cur) + delta : delta
            value = min(max(0, value), Double(m))
        }
        try ddcSet(code, Int(value.rounded()))
        if code == 0x10 { RemoteCommand.send("reload") }
        print("\(name(of: code)): \(Int(value.rounded()))")
    }

    static func setInput(_ s: String) throws {
        guard let v = inputs[s.lowercased()] ?? Int(s) else { throw CLIError(message: "entrada no válida «\(s)» (dp, hdmi1, hdmi2, usbc)", code: 2) }
        try ddcSet(0x60, v); print("entrada: \(s)")
    }

    static func status(json: Bool) throws {
        try requireDDC()
        let codes: [UInt8] = [0x10, 0x12, 0x62, 0x16, 0x18, 0x1A, 0x0C, 0x87, 0x8A, 0x72, 0x14, 0xDC, 0x60, 0xD6, 0x8D]
        var rows: [(UInt8, Int, Int)] = []
        for c in codes { if let (v, m) = DDC.shared.get(c) { rows.append((c, v, m)) } }
        if json {
            let items = rows.map { #"{"control":"\#(name(of: $0.0))","code":"0x\#(hex($0.0))","value":\#($0.1),"max":\#($0.2)}"# }
            print("[" + items.joined(separator: ",") + "]")
        } else {
            print(Monitor.sysInfo().0)
            for (c, v, m) in rows { print("  \(name(of: c).padding(toLength: 14, withPad: " ", startingAt: 0)) \(v) / \(m)") }
        }
    }

    static func scan(json: Bool) throws {
        try requireDDC()
        var rows: [String] = []
        for c in UInt8(0x01)...UInt8(0xFF) {
            if let (v, m) = DDC.shared.get(c) {
                rows.append(json ? #"{"code":"0x\#(hex(c))","name":"\#(vcpNames[c] ?? "")","value":\#(v),"max":\#(m)}"#
                                 : "0x\(hex(c))  \(v) / \(m)  \(vcpNames[c] ?? "")")
            }
        }
        print(json ? "[" + rows.joined(separator: ",") + "]" : rows.joined(separator: "\n"))
    }

    // MARK: Software (requiere la app abierta)

    static func appRunning() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    }

    static func requireApp() throws {
        guard appRunning() else { throw CLIError(message: "esta orden necesita Odyssey Menu abierto (`odysseymenu app open`).", code: 4) }
    }

    static func software(dim: String? = nil, warm: String? = nil) throws {
        try requireApp()
        var info: [String: String] = [:]
        if let dim { guard let v = Double(dim), (5...100).contains(v) else { throw CLIError(message: "dim va de 5 a 100", code: 2) }; info["dim"] = String(v) }
        if let warm { guard let v = Double(warm), (0...100).contains(v) else { throw CLIError(message: "warm va de 0 a 100", code: 2) }; info["warm"] = String(v) }
        RemoteCommand.send("software", info)
        print(info.map { "\($0.key): \($0.value)" }.sorted().joined(separator: ", "))
    }

    // MARK: Presets

    @MainActor
    static func preset(_ a: [String], json: Bool) throws {
        ConfigDir.prepare()
        var list = PresetStore.load()
        let sub = a.first?.lowercased() ?? "list"
        let presetName = a.dropFirst().joined(separator: " ")
        func find() throws -> Preset {
            let k = presetName.lowercased()
            guard let p = list.first(where: { $0.name.lowercased() == k })
                ?? list.first(where: { $0.name.lowercased().contains(k) }) else {
                throw CLIError(message: "no existe el preset «\(presetName)»", code: 2)
            }
            return p
        }
        switch sub {
        case "list", "ls":
            if json {
                let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
                print(String(data: try enc.encode(list), encoding: .utf8) ?? "[]")
            } else {
                for p in list { print("\(p.name)  · brillo \(Int(p.brightness))% contraste \(Int(p.contrast))% atenuación \(Int(p.dim))% cálido \(Int(p.warm))%") }
            }
        case "apply", "aplicar":
            let p = try find()
            try requireDDC()
            for (code, pct) in [(UInt8(0x10), p.brightness), (0x12, p.contrast)] {
                if let (_, m) = DDC.shared.get(code), m > 0 { DDC.shared.set(code, Int((pct / 100 * Double(m)).rounded())) }
            }
            if appRunning() { RemoteCommand.send("software", ["dim": String(p.dim), "warm": String(p.warm)]) }
            else if p.dim < 100 || p.warm > 0 { print("aviso: la atenuación y el tono cálido solo se aplican con la app abierta") }
            print("Preset aplicado: \(p.name)")
        case "save", "guardar":
            guard !presetName.isEmpty else { throw CLIError(message: "falta el nombre del preset", code: 2) }
            try requireDDC()
            func pct(_ c: UInt8) -> Double { guard let (v, m) = DDC.shared.get(c), m > 0 else { return 0 }; return (Double(v) / Double(m) * 100).rounded() }
            list.removeAll { $0.name.lowercased() == presetName.lowercased() }
            list.append(Preset(name: presetName, brightness: pct(0x10), contrast: pct(0x12), dim: 100, warm: 0))
            PresetStore.save(list); RemoteCommand.send("reload")
            print("Preset guardado: \(presetName)")
        case "delete", "rm", "borrar":
            let p = try find()
            list.removeAll { $0.id == p.id }
            PresetStore.save(list); RemoteCommand.send("reload")
            print("Preset borrado: \(p.name)")
        case "reset":
            PresetStore.save(Preset.defaults); RemoteCommand.send("reload")
            print("Presets de fábrica restaurados")
        default: throw CLIError(message: "uso: preset list|apply <nombre>|save <nombre>|delete <nombre>|reset", code: 2)
        }
    }

    // MARK: Configuración

    static func icon(_ a: [String]) throws {
        guard let v = a.first else {
            print("actual: \(AppIcon(rawValue: defaults.string(forKey: "icon") ?? "")?.rawValue ?? "odyssey")")
            print("opciones: " + AppIcon.allCases.map(\.rawValue).joined(separator: ", ")); return
        }
        if FileManager.default.fileExists(atPath: (v as NSString).expandingTildeInPath) {
            ConfigDir.prepare()
            let src = URL(fileURLWithPath: (v as NSString).expandingTildeInPath)
            guard let img = NSImage(contentsOf: src), let tiff = img.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
                throw CLIError(message: "no se pudo leer la imagen", code: 2)
            }
            try png.write(to: AppIcon.customURL); ConfigDir.secure()
            defaults.set(AppIcon.custom.rawValue, forKey: "icon")
        } else {
            guard let i = AppIcon(rawValue: v.lowercased()) else { throw CLIError(message: "ícono no válido. Opciones: " + AppIcon.allCases.map(\.rawValue).joined(separator: ", "), code: 2) }
            defaults.set(i.rawValue, forKey: "icon")
        }
        RemoteCommand.send("reload")
        print("ícono: \(defaults.string(forKey: "icon") ?? "")")
    }

    static func onOff(_ a: [String]) throws -> Bool? {
        guard let v = a.first?.lowercased() else { return nil }
        switch v {
        case "on", "si", "sí", "true", "1": return true
        case "off", "no", "false", "0": return false
        default: throw CLIError(message: "usa on u off", code: 2)
        }
    }

    static func login(_ a: [String]) throws {
        if let v = try onOff(a) { LoginItem.set(v) }
        print("abrir al iniciar sesión: \(LoginItem.isEnabled ? "on" : "off")")
    }

    static func flag(_ key: String, _ a: [String]) throws {
        if let v = try onOff(a) { defaults.set(v, forKey: key); RemoteCommand.send("reload") }
        print("\(key): \(defaults.bool(forKey: key) ? "on" : "off")")
    }

    @MainActor
    static func backup(_ a: [String]) throws {
        ConfigDir.prepare()
        switch a.first?.lowercased() ?? "list" {
        case "list", "ls": for u in Backup.existing { print(u.path) }
        case "create", "crear":
            let dest = a.count > 1 ? URL(fileURLWithPath: (a[1] as NSString).expandingTildeInPath)
                                   : ConfigDir.backups.appendingPathComponent(Backup.defaultName)
            try Backup.create(at: dest); print(dest.path)
        case "restore", "restaurar":
            guard a.count > 1 else { throw CLIError(message: "falta la ruta del backup", code: 2) }
            let safety = try Backup.restore(from: URL(fileURLWithPath: (a[1] as NSString).expandingTildeInPath))
            RemoteCommand.send("reload")
            print("Restaurado. Copia previa: \(safety.path)")
        default: throw CLIError(message: "uso: backup list|create [ruta]|restore <ruta>", code: 2)
        }
    }

    // MARK: Actualizaciones y app

    @MainActor
    static func update(_ a: [String]) throws {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Updater.repo)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let sem = DispatchSemaphore(value: 0)
        var tag: String?
        URLSession.shared.dataTask(with: request) { data, _, _ in
            if let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { tag = obj["tag_name"] as? String }
            sem.signal()
        }.resume()
        sem.wait()
        guard let tag else { throw CLIError(message: "no se pudo consultar GitHub") }
        let remote = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let newer = Updater.isNewer(remote, than: version)
        print("instalada: \(version) · última: \(remote)\(newer ? " (hay actualización)" : " (al día)")")
        if a.first == "install", newer {
            try requireApp()
            RemoteCommand.send("update")
            print("La app descargará e instalará \(remote) y se reabrirá.")
        }
    }

    static func app(_ a: [String]) throws {
        switch a.first?.lowercased() ?? "status" {
        case "status": print(appRunning() ? "abierta" : "cerrada")
        case "open", "abrir":
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            p.arguments = ["-b", bundleID]; try p.run(); p.waitUntilExit()
        case "quit", "salir": RemoteCommand.send("quit"); print("Cerrando Odyssey Menu")
        case "panel": try requireApp(); RemoteCommand.send("panel")
        default: throw CLIError(message: "uso: app status|open|quit|panel", code: 2)
        }
    }

    static func resolution(_ a: [String], json: Bool) throws {
        guard Resolution.externalID() != nil else { throw CLIError(message: "no hay monitor externo conectado", code: 3) }
        let sub = a.first?.lowercased() ?? "current"
        switch sub {
        case "current", "actual":
            print("actual: \(Resolution.current()?.label ?? "—")")
            print("fijada: \(Resolution.locked ?? "no")")
        case "list", "ls":
            let cur = Resolution.current()
            for m in Resolution.list() { print("\(m == cur ? "*" : " ") \(m.label)") }
        case "lock", "fijar":
            let spec = a.count > 1 ? a[1] : Resolution.current()?.id
            guard let spec, Resolution.parse(spec) != nil else { throw CLIError(message: "uso: resolution lock [3840x1620[@hidpi]]", code: 2) }
            guard Resolution.apply(spec) else { throw CLIError(message: "el monitor no tiene el modo \(spec)") }
            Resolution.locked = Resolution.current()?.id ?? spec
            print("fijada: \(Resolution.locked!) (la app la mantiene al abrir o cerrar la tapa)")
        case "unlock", "liberar":
            Resolution.locked = nil; print("resolución liberada")
        default:
            guard Resolution.parse(sub) != nil else { throw CLIError(message: "uso: resolution [list|lock [WxH]|unlock|WxH[@hidpi|@lodpi]]", code: 2) }
            guard Resolution.apply(sub) else { throw CLIError(message: "el monitor no tiene el modo \(sub). Usa `odysseymenu resolution list`.") }
            print("actual: \(Resolution.current()?.label ?? sub)")
            if Resolution.locked != nil { Resolution.locked = Resolution.current()?.id; print("fijada: \(Resolution.locked!)") }
        }
    }

    /// `general 60` mueve brillo y contraste con sus curvas; `general curve` muestra la configuración;
    /// `general set bMin=10 cCurve=1.3` la cambia; `general reset` la restablece.
    static func general(_ a: [String]) throws {
        switch a.first?.lowercased() {
        case nil, "curve", "curva":
            let b = General.brightness, c = General.contrast
            print("brillo:    mín \(Int(b.min))% · máx \(Int(b.max))% · curva \(b.curve)")
            print("contraste: mín \(Int(c.min))% · máx \(Int(c.max))% · curva \(c.curve)")
            for p in [100.0, 75, 50, 25, 0] { print("  \(Int(p))% → brillo \(Int(b.percent(p)))%, contraste \(Int(c.percent(p)))%") }
        case "set":
            for kv in a.dropFirst() {
                let parts = kv.split(separator: "=")
                guard parts.count == 2, let v = Double(parts[1]), General.defaults["general." + parts[0]] != nil else {
                    throw CLIError(message: "uso: general set bMin=10 bMax=100 bCurve=1 cMin=0 cMax=100 cCurve=1.32", code: 2)
                }
                General.set("general." + parts[0], v)
            }
            try general(["curve"])
        case "reset":
            General.reset(); try general(["curve"])
        case let s?:
            guard let p = Double(s.replacingOccurrences(of: "%", with: "")), (0...100).contains(p) else { throw CLIError(message: "uso: general <0-100>", code: 2) }
            try requireDDC()
            guard let (_, bm) = DDC.shared.get(0x10, patient: true), let (_, cm) = DDC.shared.get(0x12, patient: true) else { throw CLIError(message: "no se pudo leer brillo/contraste") }
            let (bv, cv) = General.raw(p, bMax: bm, cMax: cm)
            try ddcSet(0x10, bv); try ddcSet(0x12, cv)
            RemoteCommand.send("reload")
            print("general \(Int(p))% → brillo \(bv)/\(bm), contraste \(cv)/\(cm)")
        }
    }

    static func arg(_ a: [String], _ i: Int, _ what: String) throws -> String {
        guard i < a.count else { throw CLIError(message: "falta: \(what)", code: 2) }
        return a[i]
    }

    static let help = """
    Odyssey Menu — control del monitor por DDC/CI desde la terminal

    USO: odysseymenu <orden> [argumentos] [--json]

    MONITOR (DDC)
      status                       Valores actuales de todos los controles
      list                         Controles con nombre
      get <control>                Lee un control (nombre o código: brillo, 0x10…)
      set <control> <valor>        Escribe: 50 | 50% | +10 | -5 | +10%
      <control> [valor]            Atajo: `odysseymenu brillo 70`, `odysseymenu volumen`
      input dp|hdmi1|hdmi2|usbc    Cambia la entrada
      off | on                     Apaga / enciende la pantalla
      reset-color                  Colores de fábrica
      scan                         Escanea todos los códigos VCP
      info                         Datos del monitor

    SOFTWARE (con la app abierta)
      dim <5-100>                  Atenuación extra
      warm <0-100>                 Tono cálido
      reset-software               Quita atenuación y tono

    PRESETS
      preset list | apply <n> | save <n> | delete <n> | reset

    CONFIGURACIÓN
      icon [nombre|ruta.png]       Ícono de la barra
      login [on|off]               Abrir al iniciar sesión
      auto-update [on|off]         Buscar actualizaciones al abrir el panel
      brightness-keys [on|off]     Teclas de brillo → monitor externo (requiere Accesibilidad)
      link-contrast [on|off]       Las teclas de brillo mueven también el contraste
      general <0-100>              Brillo general: brillo y contraste con sus curvas
      general [curve|set k=v…|reset]  Ver o cambiar las curvas (bMin bMax bCurve cMin cMax cCurve)
      backup list | create [ruta] | restore <ruta>

    RESOLUCIÓN
      resolution                   Actual y fijada
      resolution list              Modos disponibles (HiDPI = nítido)
      resolution 3840x1620         Cambia (prefiere HiDPI; @lodpi para forzar lo contrario)
      resolution lock [WxH]        Fija la resolución: la app la reaplica al abrir/cerrar la tapa
      resolution unlock            Deja de fijarla

    APP
      update [install]             Comprueba (e instala) la última versión de GitHub
      app status|open|quit|panel
      version | help

    Códigos de salida: 0 ok · 1 error · 2 uso incorrecto · 3 sin DDC · 4 app cerrada
    """
}
