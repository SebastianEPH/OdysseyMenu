import AppKit
import SwiftUI

// MARK: - Carpeta personal ~/.odysseymenu (como ~/.ssh o ~/.aws)
//
// ~/.odysseymenu/          (700)
//   presets.json           presets de brillo/contraste/atenuación (600)
//   icons/                 custom-icon.png
//   backups/               odysseymenu-backup-AAAAMMDD-HHMMSS.zip

enum ConfigDir {
    static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".odysseymenu", isDirectory: true)
    static let icons = root.appendingPathComponent("icons", isDirectory: true)
    static let backups = root.appendingPathComponent("backups", isDirectory: true)

    static func prepare() {
        for dir in [root, icons, backups] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if !FileManager.default.fileExists(atPath: PresetStore.url.path) { PresetStore.save(Preset.defaults) }
        secure()
    }

    /// Permisos estilo ~/.ssh: carpetas 700, archivos 600.
    static func secure() {
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return }
        for case let url as URL in walker {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            try? fm.setAttributes([.posixPermissions: isDir ? 0o700 : 0o600], ofItemAtPath: url.path)
        }
    }
}

// MARK: - Backup

@MainActor
enum Backup {
    static let keys = ["icon", "autoCheckUpdates", "tab"]

    private static func ditto(_ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = args
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus == 0 } catch { return false }
    }

    private static var stamp: String {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

    static var defaultName: String { "odysseymenu-backup-\(stamp).zip" }

    /// Crea un .zip con presets.json, icons/ y settings.json.
    static func create(at destination: URL) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("odysseymenu-backup-\(UUID().uuidString)/odysseymenu", isDirectory: true)
        defer { try? fm.removeItem(at: staging.deletingLastPathComponent()) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        if fm.fileExists(atPath: PresetStore.url.path) {
            try fm.copyItem(at: PresetStore.url, to: staging.appendingPathComponent("presets.json"))
        }
        if fm.fileExists(atPath: ConfigDir.icons.path) {
            try fm.copyItem(at: ConfigDir.icons, to: staging.appendingPathComponent("icons"))
        }
        var prefs: [String: Any] = [:]
        for key in keys { if let v = UserDefaults.standard.object(forKey: key) { prefs[key] = v } }
        let settings: [String: Any] = ["app": "Odyssey Menu", "version": Updater.currentVersion,
                                       "created": ISO8601DateFormatter().string(from: Date()), "preferences": prefs]
        try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys])
            .write(to: staging.appendingPathComponent("settings.json"))
        try? fm.removeItem(at: destination)
        guard ditto(["-c", "-k", "--keepParent", staging.path, destination.path]) else {
            throw NSError(domain: "Backup", code: 1, userInfo: [NSLocalizedDescriptionKey: "No se pudo crear el .zip"])
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }

    /// Restaura un backup. Antes guarda el estado actual en ~/.odysseymenu/backups/antes-de-restaurar-….zip
    static func restore(from zip: URL) throws -> URL {
        let fm = FileManager.default
        let safety = ConfigDir.backups.appendingPathComponent("antes-de-restaurar-\(stamp).zip")
        try create(at: safety)
        let tmp = fm.temporaryDirectory.appendingPathComponent("odysseymenu-restore-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        guard ditto(["-x", "-k", zip.path, tmp.path]) else {
            throw NSError(domain: "Backup", code: 2, userInfo: [NSLocalizedDescriptionKey: "El archivo no es un .zip válido"])
        }
        let base = tmp.appendingPathComponent("odysseymenu", isDirectory: true)
        let settingsURL = base.appendingPathComponent("settings.json")
        guard fm.fileExists(atPath: settingsURL.path) else {
            throw NSError(domain: "Backup", code: 3, userInfo: [NSLocalizedDescriptionKey: "No es un backup de Odyssey Menu"])
        }
        let presets = base.appendingPathComponent("presets.json")
        if fm.fileExists(atPath: presets.path) {
            try? fm.removeItem(at: PresetStore.url)
            try fm.copyItem(at: presets, to: PresetStore.url)
        }
        let icons = base.appendingPathComponent("icons")
        if fm.fileExists(atPath: icons.path) {
            try? fm.removeItem(at: ConfigDir.icons)
            try fm.copyItem(at: icons, to: ConfigDir.icons)
        }
        if let data = try? Data(contentsOf: settingsURL),
           let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
           let prefs = json["preferences"] as? [String: Any] {
            for (key, value) in prefs where keys.contains(key) { UserDefaults.standard.set(value, forKey: key) }
        }
        ConfigDir.secure()
        MenuBarIcon.clearCache()
        return safety
    }

    static var existing: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: ConfigDir.backups, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "zip" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}

// MARK: - Actualizaciones (último release de GitHub)

@MainActor
final class Updater: ObservableObject {
    static let repo = "SebastianEPH/OdysseyMenu"
    static let appName = "OdysseyMenu.app"
    enum Status: Equatable { case idle, checking, upToDate, available(String), downloading, failed(String) }

    @Published var status: Status = .idle
    private var assetURL: URL?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        let tag_name: String
        let assets: [Asset]
    }

    /// Compara versiones "1.2.0" numéricamente; las de desarrollo cuentan como antiguas.
    static func isNewer(_ remote: String, than local: String) -> Bool {
        let parse = { (v: String) in v.split(separator: "-").first.map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? [] }
        let (r, l) = (parse(remote), parse(local))
        for i in 0..<max(r.count, l.count) {
            let (a, b) = (i < r.count ? r[i] : 0, i < l.count ? l[i] : 0)
            if a != b { return a > b }
        }
        return local.contains("-")
    }

    func check() {
        status = .checking
        Task {
            do {
                var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest")!)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                let (data, _) = try await URLSession.shared.data(for: request)
                let release = try JSONDecoder().decode(Release.self, from: data)
                let version = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
                assetURL = release.assets.first { $0.name.hasSuffix(".zip") }?.browser_download_url
                status = Self.isNewer(version, than: Self.currentVersion) && assetURL != nil ? .available(version) : .upToDate
            } catch {
                status = .failed("No se pudo consultar GitHub")
            }
        }
    }

    /// Descarga el .zip, lo descomprime y reemplaza la app actual; luego la reabre.
    func install() {
        guard let assetURL else { return }
        status = .downloading
        Task {
            do {
                let (zip, _) = try await URLSession.shared.download(from: assetURL)
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent("odysseymenu-update-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let unzip = Process()
                unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                unzip.arguments = ["-x", "-k", zip.path, dir.path]
                try unzip.run(); unzip.waitUntilExit()
                let newApp = dir.appendingPathComponent(Self.appName)
                guard unzip.terminationStatus == 0, FileManager.default.fileExists(atPath: newApp.path) else {
                    status = .failed("El paquete descargado no es válido"); return
                }
                let target = Bundle.main.bundleURL.path
                let script = """
                while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.3; done
                rm -rf "\(target)" && ditto "\(newApp.path)" "\(target)"
                xattr -dr com.apple.quarantine "\(target)" 2>/dev/null
                open "\(target)"; rm -rf "\(dir.path)"
                """
                let relauncher = Process()
                relauncher.executableURL = URL(fileURLWithPath: "/bin/zsh")
                relauncher.arguments = ["-c", script]
                try relauncher.run()
                Gamma.reset()
                NSApp.terminate(nil)
            } catch {
                status = .failed("Error al descargar: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - Inicio de sesión (LaunchAgent)

enum LoginItem {
    static let label = "io.github.sebastianeph.odysseymenu"
    static let plist = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/\(label).plist")

    static var isEnabled: Bool { FileManager.default.fileExists(atPath: plist.path) }

    static func set(_ enabled: Bool) {
        guard enabled else {
            try? FileManager.default.removeItem(at: plist)
            return
        }
        let dict: [String: Any] = [
            "Label": label,
            "ProgramArguments": [Bundle.main.executablePath ?? ""],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
        ]
        if let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
            try? data.write(to: plist)
        }
    }
}

// MARK: - Íconos (configurables desde ⚙︎)

enum AppIcon: String, CaseIterable, Identifiable {
    case odyssey, sun, display, sparkle, moon, dial, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .odyssey: "Odyssey"
        case .sun: "Sol"
        case .display: "Monitor"
        case .sparkle: "Destello"
        case .moon: "Luna"
        case .dial: "Perilla"
        case .custom: "Personalizado"
        }
    }

    private var symbol: String? {
        switch self {
        case .sun: "sun.max.fill"
        case .display: "display"
        case .sparkle: "sun.and.horizon.fill"
        case .moon: "moon.stars.fill"
        case .dial: "dial.medium.fill"
        default: nil
        }
    }

    var isSymbol: Bool { symbol != nil }

    static var customURL: URL { ConfigDir.icons.appendingPathComponent("custom-icon.png") }

    var image: NSImage? {
        if self == .odyssey { return Bundle.main.url(forResource: "odysseymenu-logo", withExtension: "png").flatMap(NSImage.init(contentsOf:)) }
        if let symbol {
            let config = NSImage.SymbolConfiguration(pointSize: 64, weight: .regular)
            return NSImage(systemSymbolName: symbol, accessibilityDescription: title)?.withSymbolConfiguration(config)
        }
        return NSImage(contentsOf: Self.customURL)
    }

    static var current: AppIcon {
        AppIcon(rawValue: UserDefaults.standard.string(forKey: "icon") ?? "") ?? .odyssey
    }
}

@MainActor
enum MenuBarIcon {
    private static var cache: [String: NSImage] = [:]

    static func clearCache() { cache.removeAll() }

    static func image(for icon: AppIcon) -> NSImage {
        if let cached = cache[icon.rawValue] { return cached }
        let logo = icon.image
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let rect = NSRect(x: 1, y: 1, width: 16, height: 16)
            if icon.isSymbol, let logo {
                // Los símbolos se pintan con el color del texto de la barra (claro u oscuro).
                let tinted = NSImage(size: logo.size, flipped: false) { r in
                    logo.draw(in: r)
                    NSColor.labelColor.set()
                    r.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: rect)
            } else {
                logo?.draw(in: rect)
            }
            return true
        }
        cache[icon.rawValue] = image
        return image
    }
}

// MARK: - Estado de la UI (se evita @State: con swiftc directo requiere el plugin de macros)

@MainActor
final class UIState: ObservableObject {
    @Published var showSettings = false
    @Published var customError: String?
    @Published var backupMessage: String?
    @Published var backupError = false
    private var observers: [Any] = []

    init() {
        observers.append(NotificationCenter.default.addObserver(forName: .panelDidClose, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.showSettings = false; self?.backupMessage = nil }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .qaSettings, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.showSettings = note.object as? Bool ?? false }
        })
    }
}

extension Notification.Name {
    static let panelDidClose = Notification.Name("OdysseyMenuPanelDidClose")
    static let qaSettings = Notification.Name("OdysseyMenuQASettings")
}
