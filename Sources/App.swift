import AppKit
import Combine
import SwiftUI

// MARK: - Ícono en la barra + popover
//
// NSStatusItem + NSPopover en lugar de MenuBarExtra: el popover ajusta su tamaño al
// contenido SwiftUI automáticamente (preferredContentSize), sin estirarse ni dejar huecos.

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let monitor = Monitor()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var observers: [Any] = []
    private var host: NSHostingController<Panel>?
    private var tabObserver: AnyCancellable?
    private var reportObserver: AnyCancellable?
    private var loadObserver: AnyCancellable?

    func fitPopover() {
        guard let host else { return }
        let size = host.sizeThatFits(in: NSSize(width: 4000, height: 4000))
        let rounded = NSSize(width: ceil(size.width), height: ceil(size.height))
        if popover.contentSize != rounded { popover.contentSize = rounded }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        ConfigDir.prepare()
        monitor.reloadPresets()
        Resolution.startWatching()
        BrightnessKeys.monitor = monitor
        BrightnessKeys.start()

        let env = ProcessInfo.processInfo.environment
        // QA: ODYSSEYMENU_QA_BACKUP=1 crea un backup, lo restaura, imprime el resultado y sale.
        if env["ODYSSEYMENU_QA_BACKUP"] == "1" {
            let dest = ConfigDir.backups.appendingPathComponent("qa-" + Backup.defaultName)
            do {
                try Backup.create(at: dest)
                print("CREADO \(dest.path)")
                let safety = try Backup.restore(from: dest)
                print("RESTAURADO; respaldo previo \(safety.path)")
                try? FileManager.default.removeItem(at: dest)
                try? FileManager.default.removeItem(at: safety)
            } catch { print("ERROR \(error.localizedDescription)") }
            exit(0)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.toolTip = "Odyssey Menu"
        statusItem = item

        let host = NSHostingController(rootView: Panel(m: monitor))
        // Tamaño fijo mientras está abierta: solo se recalcula al abrir o al cambiar de pestaña.
        // (Con .preferredContentSize, cada cambio de texto al arrastrar una barra recolocaba la ventana.)
        host.sizingOptions = []
        self.host = host
        popover.contentViewController = host
        tabObserver = monitor.$tab.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.fitPopover() } }
        }
        loadObserver = monitor.$cargando.dropFirst().filter { !$0 }.receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.fitPopover() } }
        }
        reportObserver = monitor.$report.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { if self?.monitor.tab == 4 { self?.fitPopover() } } }
        }
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self

        refreshIcon()
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.monitor.refreshReport() }
        })
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: RemoteCommand.name, object: nil, queue: .main) { [weak self] note in
            let info = note.userInfo as? [String: String] ?? [:]
            MainActor.assumeIsolated { self?.handleRemote(info) }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshIcon() }
        })

        // QA: ODYSSEYMENU_QA=1 recorre pestañas y configuración (3 s por paso).
        if env["ODYSSEYMENU_QA"] == "1" {
            let steps: [() -> Void] = [
                { self.toggle() },
                { self.monitor.tab = 1 },
                { self.monitor.tab = 2 },
                { self.monitor.tab = 3 },
                { self.monitor.tab = 4 },
                { self.monitor.tab = 0 },
                { NotificationCenter.default.post(name: .qaSettings, object: true) },
                { NotificationCenter.default.post(name: .qaSettings, object: false) },
            ]
            for (i, step) in steps.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1 + Double(i) * 3, execute: step)
            }
        }
    }

    /// Órdenes que llegan desde `odysseymenu` en la terminal.
    func handleRemote(_ info: [String: String]) {
        switch info["cmd"] {
        case "software":
            if let d = info["dim"].flatMap(Double.init) { monitor.dim = d }
            if let w = info["warm"].flatMap(Double.init) { monitor.calido = w }
            Gamma.dim(monitor.dim / 100, warm: monitor.calido / 100)
        case "brightnessKeys":
            BrightnessKeys.enabled = info["on"] == "1"
            if info["on"] == "1" && !BrightnessKeys.trusted { BrightnessKeys.requestPermission() }
        case "reload":
            BrightnessKeys.invalidate()
            MenuBarIcon.clearCache(); refreshIcon(); monitor.reloadPresets(); monitor.cargar()
        case "panel":
            toggle()
        case "update":
            let updater = Updater()
            updater.check()
            Task { @MainActor in
                while updater.status == .checking { try? await Task.sleep(for: .milliseconds(200)) }
                if case .available = updater.status { updater.install() }
            }
            remoteUpdater = updater
        case "quit":
            Gamma.reset(); NSApp.terminate(nil)
        default: break
        }
    }

    private var remoteUpdater: Updater?

    func refreshIcon() {
        let image = MenuBarIcon.image(for: AppIcon.current)
        if statusItem?.button?.image !== image { statusItem?.button?.image = image }
    }

    @objc func toggle() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            monitor.refreshReport()
            fitPopover()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        NotificationCenter.default.post(name: .panelDidClose, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        Gamma.reset()
    }
}

/// Punto de entrada: con argumentos funciona como comando de terminal; sin ellos, abre la app.
@main
enum Entry {
    static func main() {
        if CLI.shouldRun { CLI.run() }
        OdysseyMenuApp.main()
    }
}

struct OdysseyMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}
