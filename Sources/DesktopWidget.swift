import SwiftUI
import WidgetKit

enum DesktopWidgetSize: String, CaseIterable {
    case off = "Off"
    case small = "Small"
    case medium = "Medium"
    case large = "Large"

    var label: String {
        switch self {
        case .off: "Off"
        case .small: "Small · Balances"
        case .medium: "Medium · Forecast"
        case .large: "Large · Targets"
        }
    }

    var dimensions: NSSize {
        switch self {
        case .off: .zero
        case .small: NSSize(width: 155, height: 155)
        case .medium: NSSize(width: 329, height: 155)
        case .large: NSSize(width: 329, height: 345)
        }
    }

    var family: WidgetFamily {
        switch self {
        case .small: .systemSmall
        case .large: .systemLarge
        case .off, .medium: .systemMedium
        }
    }
}

private struct DesktopFace: View {
    @ObservedObject var store: UsageStore
    let size: DesktopWidgetSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        WidgetFace(snapshot: store.widgetSnapshot.visible(at: store.now), family: size.family)
            .background(WidgetBackground())
            .clipShape(shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.10), lineWidth: 0.75))
    }
}

/// A nonactivating desktop-level window for local builds and immediate updates.
@MainActor
final class DesktopWidgetPanel: NSPanel {
    private let store: UsageStore
    private let open: (WidgetDestination) -> Void
    private var press: (screenPoint: NSPoint, origin: NSPoint)?
    private var moved = false

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(store: UsageStore, open: @escaping (WidgetDestination) -> Void) {
        self.store = store
        self.open = open
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)
        title = "PaceBar desktop widget"
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isExcludedFromWindowsMenu = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        store.updateDesktop = { [weak self] in self?.applySize() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(reposition), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
        applySize()
    }

    private func applySize() {
        press = nil
        guard store.desktopSize != .off else {
            orderOut(nil)
            contentView = nil
            return
        }
        let host = NSHostingView(rootView: DesktopFace(store: store, size: store.desktopSize))
        host.sizingOptions = []
        contentView = host
        reposition()
        orderFrontRegardless()
    }

    // Anchor at the top left so adding detail grows the widget downwards.
    static func placement(size: NSSize, anchor: NSPoint?, within screen: NSRect) -> NSRect {
        let desired = anchor ?? NSPoint(x: screen.minX + 24, y: screen.maxY - 24)
        let area = screen.insetBy(dx: 8, dy: 8)
        let x = max(area.minX, min(desired.x, area.maxX - size.width))
        let y = max(area.minY, min(desired.y - size.height, area.maxY - size.height))
        return NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: size)
    }

    @objc private func reposition() {
        guard store.desktopSize != .off else { return }
        let anchor = store.desktopAnchor
        let previous = anchor.flatMap { point in NSScreen.screens.first { $0.frame.contains(point) } }
        guard let screen = previous ?? NSScreen.main else { return }
        let target = Self.placement(
            size: store.desktopSize.dimensions, anchor: previous == nil ? nil : anchor,
            within: screen.visibleFrame)
        setFrame(target, display: true)
    }

    // Handle clicks and drags together so even the provider links can be used as drag handles.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .rightMouseDown,
            .leftMouseDown where event.modifierFlags.contains(.control):
            if let contentView { NSMenu.popUpContextMenu(widgetMenu(), with: event, for: contentView) }
        case .leftMouseDown:
            press = (convertPoint(toScreen: event.locationInWindow), frame.origin)
            moved = false
        case .leftMouseDragged:
            guard let press else { return }
            let point = convertPoint(toScreen: event.locationInWindow)
            let dx = point.x - press.screenPoint.x
            let dy = point.y - press.screenPoint.y
            guard moved || hypot(dx, dy) >= 3 else { return }
            moved = true
            setFrameOrigin(NSPoint(x: press.origin.x + dx, y: press.origin.y + dy))
        case .leftMouseUp:
            guard press != nil else { return }
            press = nil
            if moved, let screen = screen ?? NSScreen.main {
                let target = Self.placement(
                    size: frame.size, anchor: NSPoint(x: frame.minX, y: frame.maxY),
                    within: screen.visibleFrame)
                setFrame(target, display: true)
                store.desktopAnchor = NSPoint(x: target.minX, y: target.maxY)
            } else if !moved {
                open(destination(at: event.locationInWindow))
            }
        default:
            super.sendEvent(event)
        }
    }

    private func destination(at point: NSPoint) -> WidgetDestination {
        let provider: Provider
        switch store.desktopSize {
        case .medium:
            guard point.y > 32 else { return .overview }
            provider = point.x < frame.width / 2 ? .codex : .claude
        case .large:
            guard point.y > 34, point.y < frame.height - 40 else { return .overview }
            provider = point.y > frame.height / 2 ? .codex : .claude
        case .small, .off:
            return .overview
        }
        return store.reading(provider) == nil ? .overview : .detail(provider)
    }

    func widgetMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        _ = add("Open PaceBar", #selector(showOverview))
        add("Refresh Usage", #selector(refresh)).isEnabled = !store.fetching
        menu.addItem(.separator())
        for size in DesktopWidgetSize.allCases where size != .off {
            let item = add(size.label, #selector(chooseSize(_:)))
            item.representedObject = size.rawValue
            item.state = size == store.desktopSize ? .on : .off
        }
        menu.addItem(.separator())
        _ = add("Remove Widget", #selector(removeWidget))
        return menu
    }

    @objc private func showOverview() { open(.overview) }
    @objc private func refresh() { store.refresh(.manual) }
    @objc private func removeWidget() { store.desktopSize = .off }
    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String, let size = DesktopWidgetSize(rawValue: name) else {
            return
        }
        store.desktopSize = size
    }
}
