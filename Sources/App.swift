import AppKit
import Combine
import SwiftUI

// MARK: - Ícono en la barra + panel
//
// NSStatusItem + PanelWindow (ventana propia de tamaño fijo). NSPopover se recolocaba y se
// cerraba solo al hacer clic dentro cuando cambiaba de tamaño.

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let monitor = Monitor()
    private var statusItem: NSStatusItem?
    private var panel: PanelWindow?
    private var clickMonitor: Any?
    private var observers: [Any] = []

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

        let window = PanelWindow(size: Panel.size, root: Panel(m: monitor))
        window.onClose = { [weak self] in self?.panelClosed() }
        panel = window
        Panel.onHeight = { [weak window] h in DispatchQueue.main.async { window?.setHeight(h) } }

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
        guard let button = statusItem?.button, let panel else { return }
        if panel.isVisible {
            closePanel()
        } else {
            monitor.refreshReport()
            NSApp.activate(ignoringOtherApps: true)
            panel.show(below: button)
            // Cerrar al hacer clic fuera de la ventana (en otra app o en el escritorio).
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.closePanel() }
            }
        }
    }

    func closePanel() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        panelClosed()
    }

    private func panelClosed() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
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
