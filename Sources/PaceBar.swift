import SwiftUI

@main
@MainActor
enum PaceBar {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store = UsageStore()
    private let popover = NSPopover()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var desktop: DesktopWidgetPanel?
    private var pendingDestination: WidgetDestination?
    private var screensAsleep = false
    private var reportLaunch = CommandLine.arguments.contains("--report-launch")

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.autosaveName = "PaceBar"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageOnly
        item.button?.imageScaling = .scaleNone
        popover.behavior = .transient
        popover.delegate = self
        popover.installPanel(store)
        desktop = DesktopWidgetPanel(store: store) { [weak self] destination in
            self?.show(destination)
        }
        store.updateBar = { [weak self] in
            guard let self else { return }
            let icon = StatusIcon(store)
            item.button?.image = icon.image()
            item.button?.toolTip = icon.description
            item.button?.setAccessibilityLabel(icon.description)
            if reportLaunch && !store.fetching {
                reportLaunch = false
                reportStatus()
            }
        }

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        let timer = Timer(timeInterval: 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 4
        RunLoop.main.add(timer, forMode: .common)
        store.refresh(.timer)
        if let destination = pendingDestination {
            pendingDestination = nil
            show(destination)
        }
    }

    private func reportStatus() {
        let inMenuBar = item.isVisible && item.button?.window?.screen != nil
        let sources = Provider.allCases.map { provider in
            let outcome = store.reading(provider) != nil ? "ready" : "unavailable"
            return "\(provider.name): \(outcome)"
        }
        var lines = ["Menu bar item attached: \(inMenuBar)"] + sources
        lines.append("Extra desktop panel: \(store.desktopSize.rawValue), visible: \(desktop?.isVisible == true)")
        let cached = try? WidgetCache.local().read()
        lines.append("Widget snapshot matches: \(cached == store.widgetSnapshot)")
        let report = lines.joined(separator: "\n")
        FileHandle.standardOutput.write(Data((report + "\n").utf8))
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { toggle() }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let destination = urls.compactMap(WidgetDestination.init(url:)).first else { return }
        show(destination)
        // A widget tap can recover a missing cache even when the CLI readings are still fresh.
        if !store.fetching && !store.states.isEmpty { store.publishWidgets() }
    }

    private func show(_ destination: WidgetDestination) {
        // Launch Services can deliver a widget link before the popover has a controller.
        guard popover.contentViewController != nil else {
            pendingDestination = destination
            return
        }
        switch destination {
        case .overview: store.detail = nil
        case .detail(let provider): store.detail = provider
        }
        if !popover.isShown { toggle() }
    }

    @objc private func tick() {
        if !screensAsleep { store.refresh(.timer) }
    }

    @objc private func sleep() { screensAsleep = true }

    @objc private func wake() {
        screensAsleep = false
        store.refresh(.opened)
    }

    @objc private func toggle() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        store.refresh(.opened)
        button.highlight(true)
        NSApp.activate()
        popover.preparePanelSize()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        item.button?.highlight(false)
        store.detail = nil
        store.message = nil
    }
}
