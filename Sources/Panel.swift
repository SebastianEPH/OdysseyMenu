import AppKit
import SwiftUI

struct Cargando: View {
    var texto = "Cargando controles…"
    var body: some View {
        HStack(spacing: 6) { ProgressView().controlSize(.small); Text(texto).font(.caption).foregroundStyle(.secondary) }
            .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 4)
    }
}

struct Fila: View {
    @ObservedObject var m: Monitor
    let code: UInt8; let titulo: String; let icono: String
    var body: some View {
        if m.cargando && m.ctrls[code] == nil && !m.unsupported.contains(code) && m.firstLoad {
            // Misma altura que la fila real, para que la ventana no cambie de tamaño al cargar.
            VStack(alignment: .leading, spacing: 2) {
                HStack { Image(systemName: icono).frame(width: 18); Text(titulo); Spacer(); Text("—").foregroundStyle(.secondary) }
                Slider(value: .constant(0), in: 0...1).disabled(true)
            }.opacity(0.4)
        } else if let c = m.ctrls[code], c.max > 0 {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Image(systemName: icono).frame(width: 18); Text(titulo); Spacer()
                    Text("\(Int(c.cur))/\(c.max) · \(Int(c.cur / Double(c.max) * 100))%").monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .trailing)
                }
                Slider(value: Binding(get: { m.ctrls[code]?.cur ?? 0 }, set: { m.ctrls[code]?.cur = $0.rounded() }),
                       in: 0...Double(c.max)) { editing in
                    if !editing, let v = m.ctrls[code]?.cur { m.set(code, v) }
                }
            }
        }
    }
}

// MARK: - Panel principal

struct ContentHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
struct TotalHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Panel: View {
    static let size = CGSize(width: 360, height: 480)
    /// Alto máximo del área de contenido; si la pestaña es más larga, tiene scroll.
    static let maxContentHeight: CGFloat = 520
    @State private var contentHeight: CGFloat = 60
    /// La ventana se ajusta a este alto (lo fija AppDelegate).
    nonisolated(unsafe) static var onHeight: ((CGFloat) -> Void)?

    @ObservedObject var m: Monitor
    @StateObject private var updater = Updater()
    @StateObject private var ui = UIState()
    @AppStorage("autoCheckUpdates") private var autoCheckUpdates = true
    @AppStorage("brightnessKeys") private var brightnessKeys = true
    @AppStorage("linkContrast") private var linkContrast = true

    var body: some View {
        Group {
            if ui.showSettings {
                ScrollView {
                    SettingsView(m: m, ui: ui, updater: updater)
                        .background(GeometryReader { g in Color.clear.preference(key: ContentHeight.self, value: g.size.height) })
                }
                .frame(height: min(contentHeight, Panel.maxContentHeight + 90))
                .onPreferenceChange(ContentHeight.self) { contentHeight = $0 }
            } else {
                main
            }
        }
        // Ancho exacto del contenido: si algo pide más, se ajusta en vez de desbordar y desplazarlo todo.
        .frame(width: Panel.size.width - 28, alignment: .topLeading)
        .padding(14)
        // Tamaño fijo para todas las pestañas: si la ventana cambia de tamaño, macOS la recoloca y se desalinea.
        .frame(width: Panel.size.width, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { g in Color.clear.preference(key: TotalHeight.self, value: g.size.height) })
        .onPreferenceChange(TotalHeight.self) { h in Panel.onHeight?(ceil(h)) }
        .onAppear {
            if m.ctrls.isEmpty { m.cargar() }
            if autoCheckUpdates && updater.status == .idle { updater.check() }
        }
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(nsImage: AppIcon.current.image ?? NSImage()).resizable().scaledToFit().frame(width: 22, height: 22)
                Text(m.nombre).font(.headline).lineLimit(1)
                Spacer()
                ProgressView().controlSize(.small).frame(width: 16, height: 16).opacity(m.cargando ? 1 : 0)
                Button { m.cargar() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Volver a leer el monitor")
            }
            Picker("", selection: $m.tab) {
                Text("Brillo").tag(0); Text("Imagen").tag(1); Text("Color").tag(2); Text("Avanzado").tag(3); Text("Info").tag(4)
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)
            ScrollView {
                Group {
                    switch m.tab {
                    case 0: brillo
                    case 1: imagen
                    case 2: color
                    case 3: avanzado
                    default: infoView
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { g in Color.clear.preference(key: ContentHeight.self, value: g.size.height) })
            }
            .frame(height: min(contentHeight, Panel.maxContentHeight))
            .onPreferenceChange(ContentHeight.self) { contentHeight = $0 }
            Divider()
            footer
        }
    }

    private var footer: some View {
        HStack {
            Text(m.log).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Button { ui.showSettings = true } label: {
                Image(systemName: "gearshape")
                    .overlay(alignment: .topTrailing) {
                        if case .available = updater.status {
                            Circle().fill(.orange).frame(width: 6, height: 6).offset(x: 3, y: -3)
                        }
                    }
            }
            .keyboardShortcut(",")
            .help({ if case .available(let v) = updater.status { return "Configuración — nueva versión v\(v) disponible" }; return "Configuración (⌘,)" }())
            Button { Gamma.reset(); NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .keyboardShortcut("q")
                .help("Salir (⌘Q) — restaura la atenuación por software")
        }
        .controlSize(.small)
    }

    /// Pestaña principal: solo la barra combinada.
    private var brillo: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let b = m.ctrls[0x10], b.max > 0, m.ctrls[0x12] != nil {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Image(systemName: "sun.and.horizon.fill").frame(width: 18); Text("Brillo general"); Spacer()
                        Text("\(Int(m.general))%").monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                    Slider(value: Binding(get: { m.general }, set: { m.setGeneral($0.rounded(), send: false) }), in: 0...100) { editing in
                        if !editing { m.setGeneral(m.general) }
                    }
                    if let c = m.ctrls[0x12], c.max > 0 {
                        Text("Brillo \(Int((m.ctrls[0x10]?.cur ?? 0) / Double(b.max) * 100))% · Contraste \(Int(c.cur / Double(c.max) * 100))%")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Image(systemName: "sun.and.horizon.fill").frame(width: 18); Text("Brillo general"); Spacer(); Text("—").foregroundStyle(.secondary) }
                    Slider(value: .constant(0), in: 0...1).disabled(true)
                }.opacity(0.4)
            }
        }
    }

    private var imagen: some View {
        VStack(alignment: .leading, spacing: 10) {
            Fila(m: m, code: 0x10, titulo: "Brillo (hardware)", icono: "sun.max.fill")
            Fila(m: m, code: 0x12, titulo: "Contraste", icono: "circle.lefthalf.filled")
            Fila(m: m, code: 0x62, titulo: "Volumen", icono: "speaker.wave.2.fill")
            VStack(alignment: .leading, spacing: 2) {
                HStack { Image(systemName: "moon.fill").frame(width: 18); Text("Atenuación extra (software)"); Spacer(); Text("\(Int(m.dim))%").foregroundStyle(.secondary) }
                Slider(value: $m.dim, in: 5...100) { e in if !e { Gamma.dim(m.dim / 100, warm: m.calido / 100) } }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack { Image(systemName: "flame.fill").frame(width: 18); Text("Tono cálido (software)"); Spacer(); Text("\(Int(m.calido))%").foregroundStyle(.secondary) }
                Slider(value: $m.calido, in: 0...100) { e in if !e { Gamma.dim(m.dim / 100, warm: m.calido / 100) } }
            }
            Text("Presets").font(.caption).foregroundStyle(.secondary)
            FlowButtons(m: m)
            HStack {
                TextField("Nombre del preset", text: $m.newPresetName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { m.saveCurrentAsPreset() }
                Button("Guardar actual") { m.saveCurrentAsPreset() }
                    .disabled(m.newPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .controlSize(.small)
        }
    }

    private var color: some View {
        VStack(alignment: .leading, spacing: 10) {
            Fila(m: m, code: 0x16, titulo: "Rojo", icono: "r.circle.fill")
            Fila(m: m, code: 0x18, titulo: "Verde", icono: "g.circle.fill")
            Fila(m: m, code: 0x1A, titulo: "Azul", icono: "b.circle.fill")
            Fila(m: m, code: 0x87, titulo: "Nitidez", icono: "triangle")
            Fila(m: m, code: 0x8A, titulo: "Saturación", icono: "drop.fill")
            Fila(m: m, code: 0x0C, titulo: "Temperatura", icono: "thermometer")
            if let p = m.ctrls[0x14] { Text("Preset color (0x14): \(Int(p.cur)) / max \(p.max)").font(.caption) }
            Button("Restaurar colores de fábrica (0x08)") {
                m.set(0x08, 1)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { m.cargar() }
            }
        }
    }

    private var avanzado: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Entrada:")
                ForEach([("DP", 15), ("HDMI1", 17), ("HDMI2", 18), ("USB-C", 27)], id: \.0) { n, v in
                    Button(n) { m.set(0x60, Double(v)) }
                }
            }
            HStack { Text("Energía:"); Button("Apagar pantalla") { m.set(0xD6, 4) } }
            Text("VCP manual (hex código, decimal valor)").font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("10", text: $m.rawCode).frame(width: 50)
                TextField("valor", text: $m.rawVal).frame(width: 60)
                Button("Leer") {
                    guard let c = UInt8(m.rawCode, radix: 16) else { return }
                    let code = m.rawCode
                    DispatchQueue.global().async {
                        let r = DDC.shared.get(c)
                        DispatchQueue.main.async { m.log = r.map { "0x\(code): \($0.0) / max \($0.1)" } ?? "0x\(code): no soportado" }
                    }
                }
                Button("Escribir") {
                    if let c = UInt8(m.rawCode, radix: 16), let v = Int(m.rawVal) { m.set(c, Double(v)); m.log = "Escrito 0x\(m.rawCode)=\(v)" }
                }
            }
            Button(m.escaneando ? "Escaneando… (~1 min)" : "Escanear todos los códigos VCP") { m.escanear() }.disabled(m.escaneando)
            if !m.scan.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(m.scan, id: \.0) { c, v, mx in
                            Text(String(format: "0x%02X  %@  = %d / %d", c, vcpNames[c] ?? "?", v, mx)).font(.system(size: 10, design: .monospaced))
                        }
                    }
                }
                .frame(height: 180)
            }
        }
    }

    private var infoView: some View {
            VStack(alignment: .leading, spacing: 6) {
                if m.report.isEmpty { Cargando(texto: "Leyendo la ficha del monitor…") }
                ForEach(m.report.indices, id: \.self) { i in
                    let sec = m.report[i]
                    Text(sec.title).font(.caption.bold()).padding(.top, i == 0 ? 0 : 4)
                    ForEach(sec.rows.indices, id: \.self) { j in
                        HStack(alignment: .top) {
                            Text(sec.rows[j].0).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                            Text(sec.rows[j].1).textSelection(.enabled)
                        }.font(.caption)
                    }
                }
                Button("Copiar informe") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(MonitorReport.text(m.report), forType: .string)
                }.controlSize(.small)
                Divider()
                Text("En modo HDR el monitor puede bloquear el brillo por DDC. Si el brillo no cambia, revisa en el OSD: Eco/Eye Saver/Brillo dinámico desactivados y DDC/CI activado.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
    }
}

/// Botones de presets en filas de 4; clic derecho para eliminar.
struct FlowButtons: View {
    @ObservedObject var m: Monitor
    var body: some View {
        let rows = stride(from: 0, to: m.presets.count, by: 4).map { Array(m.presets[$0..<min($0 + 4, m.presets.count)]) }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows.indices, id: \.self) { i in
                HStack {
                    ForEach(rows[i]) { p in
                        Button(p.name) { m.apply(p) }
                            .help("Brillo \(Int(p.brightness))% · Contraste \(Int(p.contrast))% · Atenuación \(Int(p.dim))% · Cálido \(Int(p.warm))%")
                            .contextMenu { Button("Eliminar «\(p.name)»", role: .destructive) { m.delete(p) } }
                    }
                }
            }
        }
    }
}

// MARK: - Configuración (⚙︎)

struct SettingsView: View {
    @ObservedObject var m: Monitor
    @ObservedObject var ui: UIState
    @ObservedObject var updater: Updater
    @AppStorage("icon") private var icon = AppIcon.odyssey.rawValue
    @AppStorage("autoCheckUpdates") private var autoCheckUpdates = true
    @AppStorage("brightnessKeys") private var brightnessKeys = true
    @AppStorage("linkContrast") private var linkContrast = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { ui.showSettings = false } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
                Text("Configuración").font(.headline)
                Spacer()
            }
            Divider()

            Text("Ícono").font(.subheadline.bold())
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(AppIcon.allCases) { option in
                    Button { select(option) } label: {
                        VStack(spacing: 4) {
                            Group {
                                if let image = option.image {
                                    Image(nsImage: image).resizable().scaledToFit()
                                } else {
                                    Image(systemName: "plus.square.dashed").resizable().scaledToFit().foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 30, height: 30)
                            Text(option.title).font(.caption2).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(6)
                        .background(icon == option.rawValue ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(icon == option.rawValue ? Color.accentColor : .secondary.opacity(0.3)))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Button("Elegir imagen…") { pickCustom() }
                if let e = ui.customError { Text(e).font(.caption).foregroundStyle(.red) }
            }
            .controlSize(.small)

            Divider()
            Text("General").font(.subheadline.bold())
            Toggle("Abrir al iniciar sesión", isOn: $m.launchAtLogin)
            Toggle("Teclas de brillo controlan el monitor externo", isOn: Binding(
                get: { brightnessKeys }, set: { brightnessKeys = $0; BrightnessKeys.enabled = $0 }))
            if brightnessKeys {
                Toggle("Bajar el contraste junto con el brillo", isOn: Binding(
                    get: { linkContrast }, set: { linkContrast = $0; BrightnessKeys.linkContrast = $0 })).padding(.leading, 16)
            }
            GeneralCurveEditor()
            if brightnessKeys && !BrightnessKeys.trusted {
                HStack {
                    Text("Necesita el permiso de Accesibilidad.").font(.caption).foregroundStyle(.orange)
                    Button("Dar permiso") { BrightnessKeys.requestPermission() }.controlSize(.small)
                }
            }

            Divider()
            Text("Actualizaciones").font(.subheadline.bold())
            updateRow
            Toggle("Buscar actualizaciones al abrir el panel", isOn: $autoCheckUpdates)

            Divider()
            Text("Presets").font(.subheadline.bold())
            HStack {
                Button("Restaurar presets de fábrica") { m.restoreDefaultPresets() }
                Button("Abrir presets.json") { NSWorkspace.shared.open(PresetStore.url) }
            }
            .controlSize(.small)
            Text("Para borrar un preset, haz clic derecho sobre él en la pestaña Imagen.")
                .font(.caption).foregroundStyle(.secondary)

            Divider()
            Text("Backup").font(.subheadline.bold())
            HStack {
                Button("Crear backup") { createBackup(choose: false) }
                Button("Guardar en…") { createBackup(choose: true) }
                Button("Restaurar…") { restoreBackup() }
                Button { NSWorkspace.shared.open(ConfigDir.root) } label: { Image(systemName: "folder") }
                    .help("Abrir ~/.odysseymenu")
            }
            .controlSize(.small)
            if let message = ui.backupMessage {
                Text(message).font(.caption).foregroundStyle(ui.backupError ? .red : .green).textSelection(.enabled)
            } else {
                Text(backupSummary).font(.caption).foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.checkbox)
    }

    private var updateRow: some View {
        HStack(spacing: 8) {
            Text("v\(Updater.currentVersion)").font(.caption).foregroundStyle(.secondary)
            switch updater.status {
            case .idle: EmptyView()
            case .checking: ProgressView().controlSize(.mini); Text("Buscando…").font(.caption)
            case .upToDate: Text("Estás en la última versión").font(.caption).foregroundStyle(.green)
            case .available(let v): Text("Nueva versión v\(v)").font(.caption).foregroundStyle(.orange)
            case .downloading: ProgressView().controlSize(.mini); Text("Actualizando…").font(.caption)
            case .failed(let msg): Text(msg).font(.caption).foregroundStyle(.red)
            }
            Spacer()
            if case .available = updater.status {
                Button("Actualizar ahora") { updater.install() }.buttonStyle(.borderedProminent)
            } else {
                Button("Buscar actualizaciones") { updater.check() }
                    .disabled(updater.status == .checking || updater.status == .downloading)
            }
        }
        .controlSize(.small)
    }

    private var backupSummary: String {
        let list = Backup.existing
        guard let last = list.first else { return "Incluye presets, íconos y preferencias. Aún no hay backups." }
        return "\(list.count) backup(s) en ~/.odysseymenu/backups · último: \(last.lastPathComponent)"
    }

    private func select(_ option: AppIcon) {
        if option == .custom && option.image == nil { return pickCustom() }
        icon = option.rawValue
        MenuBarIcon.clearCache()
    }

    /// Copia la imagen elegida a ~/.odysseymenu/icons para no depender del archivo original.
    private func pickCustom() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url),
              let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return }
        do {
            try FileManager.default.createDirectory(at: ConfigDir.icons, withIntermediateDirectories: true)
            try png.write(to: AppIcon.customURL)
            ConfigDir.secure()
            ui.customError = nil
            icon = AppIcon.custom.rawValue
            MenuBarIcon.clearCache()
        } catch {
            ui.customError = "No se pudo guardar la imagen"
        }
    }

    private func createBackup(choose: Bool) {
        var dest = ConfigDir.backups.appendingPathComponent(Backup.defaultName)
        if choose {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = Backup.defaultName
            panel.allowedContentTypes = [.zip]
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let url = panel.url else { return }
            dest = url
        }
        do {
            try Backup.create(at: dest)
            ui.backupError = false
            ui.backupMessage = "Backup creado: \(dest.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))"
        } catch {
            ui.backupError = true
            ui.backupMessage = "Error: \(error.localizedDescription)"
        }
    }

    private func restoreBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.directoryURL = ConfigDir.backups
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let safety = try Backup.restore(from: url)
            m.reloadPresets()
            ui.backupError = false
            ui.backupMessage = "Restaurado. Estado anterior guardado en \(safety.lastPathComponent)."
        } catch {
            ui.backupError = true
            ui.backupMessage = "Error: \(error.localizedDescription)"
        }
    }
}


/// Configuración de la barra «Brillo general»: mínimo, máximo y curva de brillo y contraste.
struct GeneralCurveEditor: View {
    @State private var v: [String: Double] = General.defaults.keys.reduce(into: [:]) { $0[$1] = General.value($1) }

    private func row(_ title: String, _ k: String) -> some View {
        HStack(spacing: 6) {
            Text(title).frame(width: 70, alignment: .leading)
            stepper("mín", "\(k)Min", 0...100, 5)
            stepper("máx", "\(k)Max", 0...100, 5)
            stepper("curva", "\(k)Curve", 0.3...3, 0.1)
        }.font(.caption)
    }

    private func stepper(_ label: String, _ key: String, _ range: ClosedRange<Double>, _ step: Double) -> some View {
        let full = "general." + key
        return Stepper(value: Binding(get: { v[full] ?? 0 }, set: { v[full] = $0; General.set(full, $0) }), in: range, step: step) {
            Text("\(label) \(step < 1 ? String(format: "%.1f", v[full] ?? 0) : "\(Int(v[full] ?? 0))")").monospacedDigit()
        }.controlSize(.mini)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Brillo general").font(.subheadline.bold())
            row("Brillo", "b")
            row("Contraste", "c")
            HStack {
                Text("Al 50 %: brillo \(Int(General.brightness.percent(50)))%, contraste \(Int(General.contrast.percent(50)))%")
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button("Restablecer") { General.reset(); v = General.defaults.keys.reduce(into: [:]) { $0[$1] = General.value($1) } }
                    .controlSize(.mini)
            }
        }
        .id(v)
    }
}
