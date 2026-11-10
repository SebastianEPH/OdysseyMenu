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

    func applicationDidFinishLaunching(_ notification: Notification) {
        ConfigDir.prepare()
        monitor.reloadPresets()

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
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self

        refreshIcon()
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
                { self.monitor.tab = 0 },
                { NotificationCenter.default.post(name: .qaSettings, object: true) },
                { NotificationCenter.default.post(name: .qaSettings, object: false) },
            ]
            for (i, step) in steps.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1 + Double(i) * 3, execute: step)
            }
        }
    }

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

@main
struct OdysseyMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}
