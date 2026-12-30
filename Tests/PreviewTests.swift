import SwiftUI
import WidgetKit

@main
@MainActor
enum PreviewTests {
    static let destination = URL(fileURLWithPath: ".build/previews", isDirectory: true)

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let suite = "PaceBarTests.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let store = UsageStore(defaults: prefs)
        let end = try Date("2027-01-01T00:00:00Z", strategy: .iso8601)
        store.now = end.addingTimeInterval(-30 * 3600)
        func load(_ provider: Provider, _ used: Double, _ total: Double) {
            let budget = Allowance(
                name: "Monthly", used: used, limit: total, unit: .credits, reset: end,
                monthly: true, estimatedReset: provider == .claude)
            let plan = provider == .claude ? "Enterprise" : "Business"
            let reading = Reading(plan: plan, primary: budget, observed: store.now)
            store.states[provider] = ProviderState(reading: reading, lastAttempt: store.now)
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        try render(store, "loading", .light)
        try widgets(store, scenario: "empty")
        load(.codex, 14570, 40000)
        load(.claude, 300, 2000)
        precondition(store.signal?.contains("both") == true)
        try widgets(store, scenario: "usage")
        try widgetHandoff(store)
        try menuBarSetup(store)
        try setupPanels(store)
        try desktopWidget(store, preferences: prefs)
        checkSwitchingLayouts(store, preferences: prefs)
        for layout in PanelLayout.allCases {
            store.layout = layout
            try render(store, layout.rawValue, .light)
            try render(store, layout.rawValue, .dark)
        }
        for style in BarStyle.allCases {
            store.barStyle = style
            let icon = StatusIcon(store)
            let image = icon.image()
            precondition(image.isTemplate && image.size.width < 175 && image.size.height == 18)
            precondition(icon.description.contains("Codex: 64%") && icon.description.contains("Claude Code: 85%"))
            let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
            try save(bitmap, "bar-\(style.rawValue)")
        }
        store.layout = .forecast
        store.detail = .claude
        try render(store, "detail", .dark)
        store.detail = nil
        load(.codex, 39880, 40000)
        load(.claude, 1965, 2000)
        precondition(store.signal?.contains("run out") == true)
        try render(store, "low", .light)
        try widgets(store, scenario: "low")
        store.states[.codex]?.receive(.failure(.timedOut))
        precondition(store.reading(.codex) != nil && store.failed)
        store.states[.claude]?.receive(.failure(.signedOut))
        precondition(store.reading(.claude) == nil)
        precondition(store.widgetSnapshot.codex?.lastKnown == true && store.widgetSnapshot.claude == nil)
        try widgets(store, scenario: "offline")
        try render(store, "offline", .dark)
        refreshRules(store)
        store.now = end
        precondition(store.reading(.codex) == nil)
        precondition(store.widgetSnapshot.balances.isEmpty)
        print("Native view and refresh checks passed")
    }

    static func setupPanels(_ store: UsageStore) throws {
        let both = store.states
        let originalLayout = store.layout
        let originalStyle = store.barStyle
        defer {
            store.states = both
            store.layout = originalLayout
            store.barStyle = originalStyle
        }
        for provider in Provider.allCases {
            store.states = both
            store.states[provider]?.receive(.failure(provider == .codex ? .signedOut : .missing))
            precondition(store.widgetSnapshot.needsSetup(provider))
            precondition(store.signal?.contains(provider.name) == false)
            for layout in PanelLayout.allCases {
                store.layout = layout
                try render(store, "setup-\(provider.rawValue)-\(layout.rawValue)", provider == .codex ? .dark : .light)
            }
        }
        store.states[.codex]?.receive(.failure(.missing))
        precondition(store.setupOnly && store.heading == "Set up PaceBar" && store.updated == "Waiting for setup")
        precondition(store.widgetSnapshot.balances.isEmpty && store.widgetSnapshot.setup == Provider.allCases)
        try widgets(store, scenario: "setup")
        try render(store, "setup-compact", .dark)
        store.layout = .forecast
        try render(store, "setup", .light)
        store.states[.claude]?.receive(.failure(.noLimit("No personal limit reported.")))
        precondition(!store.setupOnly && store.setupProviders == [.codex] && !store.failed)
        precondition(!store.widgetSnapshot.needsSetup(.claude))
        precondition(!StatusIcon(store).description.contains("%"))
        store.states = both
        store.states[.codex]?.receive(.failure(.unavailable))
        precondition(store.failed && store.setupProviders.isEmpty)
        precondition(StatusIcon(store).description.contains("Codex: 64%") && store.updated.contains("failed"))
        store.states[.codex] = ProviderState(problem: .timedOut)
        precondition(StatusIcon(store).description.contains("timed out"))
        precondition(!StatusIcon(store).description.contains("64%"))
    }

    static func menuBarSetup(_ store: UsageStore) throws {
        let both = store.states
        let originalStyle = store.barStyle
        defer {
            store.states = both
            store.barStyle = originalStyle
        }
        for style in BarStyle.allCases {
            store.barStyle = style
            store.states = both
            let fullWidth = StatusIcon(store).image().size.width
            for provider in Provider.allCases {
                let other: Provider = provider == .codex ? .claude : .codex
                for problem in [UsageError.missing, .signedOut] {
                    store.states = both
                    store.states[other]?.receive(.failure(problem))
                    let icon = StatusIcon(store)
                    let image = icon.image()
                    precondition(!store.failed && store.setupProviders == [other])
                    precondition(store.updated.hasPrefix("Updated") && store.widgetSnapshot[other] == nil)
                    precondition(icon.description.contains(provider.name) && !icon.description.contains(other.name))
                    precondition(image.size.width < fullWidth && image.size.height == 18 && image.isTemplate)
                    if style == .rings { precondition(image.size.width == 17) }
                    if problem == .missing {
                        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
                        try save(bitmap, "bar-\(style.rawValue)-\(provider.rawValue)")
                    }
                    store.states[other]?.receive(.success(both[other]!.reading!))
                    precondition(StatusIcon(store).image().size.width == fullWidth && store.setupProviders.isEmpty)
                }
            }
            store.states[.codex]?.receive(.failure(.missing))
            store.states[.claude]?.receive(.failure(.signedOut))
            let icon = StatusIcon(store)
            precondition(store.setupOnly && !store.failed && store.signal == nil && store.reset == nil)
            precondition(!icon.description.contains("%") && icon.description.contains("set up"))
            let image = icon.image()
            precondition(image.size == NSSize(width: 18, height: 18) && image.isTemplate)
            let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
            precondition(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)!.alphaComponent > 0)
            try save(bitmap, "bar-\(style.rawValue)-empty")
        }
        print("Menu bar: Codex only, Claude Code only, setup and reconnection passed for all styles")
    }

    static func widgetHandoff(_ store: UsageStore) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = WidgetCache(file: folder.appendingPathComponent("widget-v1.json"))
        let original = store.states
        defer { store.states = original }
        var reloads = 0
        func publish() {
            store.publishWidgets(cache: cache) { kind in
                precondition(kind == WidgetSnapshot.kind)
                // Read at the instant WidgetCenter would request a reload.
                let saved = try! cache.read()
                let timeline = UsageTimeline().timeline(for: saved, at: store.now)
                precondition(timeline.entries.first?.snapshot == store.widgetSnapshot)
                precondition(timeline.entries.last?.snapshot.balances.isEmpty == true)
                if reloads == 0 {
                    precondition(timeline.entries.count == 3 && saved.balances.count == 2)
                    precondition(timeline.entries[1].snapshot.balances.allSatisfy(\.lastKnown))
                }
                reloads += 1
            }
        }
        publish()
        try FileManager.default.removeItem(at: cache.file)
        publish()
        store.states[.codex]?.receive(.failure(.signedOut))
        publish()
        store.states[.claude]?.receive(.failure(.signedOut))
        publish()
        precondition(reloads == 4 && store.message == nil, "Every completed refresh must reach WidgetKit")
        print("App to WidgetKit handoff, cache recovery and sign-out passed")
    }

    static func desktopWidget(_ store: UsageStore, preferences: UserDefaults) throws {
        var links: [WidgetDestination] = []
        let panel = DesktopWidgetPanel(store: store) { links.append($0) }
        defer { panel.orderOut(nil) }
        precondition(!panel.isVisible && store.desktopSize == .off)
        precondition(!panel.canBecomeKey && !panel.canBecomeMain && !panel.hidesOnDeactivate)
        precondition(panel.level.rawValue > Int(CGWindowLevelForKey(.desktopIconWindow)))
        precondition(panel.level.rawValue < NSWindow.Level.normal.rawValue)
        precondition(panel.collectionBehavior.contains([.canJoinAllSpaces, .stationary, .ignoresCycle]))
        func mouse(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) {
            let event = NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            panel.sendEvent(event)
        }
        func click(_ x: CGFloat, _ y: CGFloat) {
            mouse(.leftMouseDown, x: x, y: y)
            mouse(.leftMouseUp, x: x, y: y)
        }
        func choose(_ title: String) {
            let menu = panel.widgetMenu()
            let index = menu.indexOfItem(withTitle: title)
            precondition(index >= 0, "Missing desktop widget action \(title)")
            menu.performActionForItem(at: index)
        }
        store.desktopSize = .medium
        precondition(panel.isVisible && panel.frame.size == DesktopWidgetSize.medium.dimensions)
        precondition(panel.screen?.visibleFrame.contains(panel.frame) == true)
        if let view = panel.contentView {
            view.layoutSubtreeIfNeeded()
            precondition(view.bounds.size == panel.frame.size)
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try save(bitmap, "desktop-panel")
        }
        click(70, 80)
        click(240, 100)
        click(160, 18)
        precondition(links == [.detail(.codex), .detail(.claude), .overview])
        let initial = panel.frame
        mouse(.leftMouseDown, x: 60, y: 90)
        mouse(.leftMouseDragged, x: 110, y: 50)
        mouse(.leftMouseUp, x: 60, y: 90)
        precondition(links.count == 3 && panel.frame == initial.offsetBy(dx: 50, dy: -40))
        let dragged = panel.frame
        choose(DesktopWidgetSize.large.label)
        precondition(panel.frame.size == DesktopWidgetSize.large.dimensions && panel.frame.maxY == dragged.maxY)
        click(100, 257)
        click(100, 100)
        precondition(links.suffix(2) == [.detail(.codex), .detail(.claude)])
        let restored = UsageStore(defaults: preferences)
        precondition(restored.desktopSize == .large)
        precondition(restored.desktopAnchor == NSPoint(x: dragged.minX, y: dragged.maxY))
        choose(DesktopWidgetSize.small.label)
        precondition(panel.frame.size == DesktopWidgetSize.small.dimensions)
        click(70, 90)
        precondition(links.last == .overview)
        store.desktopAnchor = NSPoint(x: -99999, y: 99999)
        store.updateDesktop?()
        precondition(panel.screen?.visibleFrame.contains(panel.frame) == true)
        choose("Remove Widget")
        precondition(!panel.isVisible && store.desktopSize == .off)
        let screen = NSRect(x: -1600, y: 80, width: 1600, height: 900)
        let clamped = DesktopWidgetPanel.placement(
            size: DesktopWidgetSize.large.dimensions, anchor: NSPoint(x: -5, y: 82), within: screen)
        precondition(screen.contains(clamped))
        print("Desktop widget placement, click, drag, resize, restore and removal passed")
    }

    static func checkSwitchingLayouts(_ store: UsageStore, preferences: UserDefaults) {
        let popover = NSPopover()
        popover.installPanel(store)
        func measure() -> NSSize {
            popover.preparePanelSize()
            let size = popover.contentSize
            let expected = NSHostingView(rootView: Panel(store: store)).fittingSize
            precondition(size == expected, "Popover \(size) vs. layout \(expected) for \(store.layout)")
            return size
        }
        let initial = measure()
        store.layout = .compact
        let small = measure()
        precondition(
            initial.width == 356 && small.width == 310 && small.height < initial.height,
            "Initial \(initial), compact \(small)")
        precondition(store.barStyle == .rings)
        store.detail = .claude
        precondition(measure().width == 356)
        store.detail = nil
        precondition(measure() == small)
        store.layout = .forecast
        store.barStyle = .projected
        let restored = UsageStore(defaults: preferences)
        precondition(restored.layout == .forecast && restored.barStyle == .projected && !restored.reminders)
    }

    static func refreshRules(_ store: UsageStore) {
        var state = store.states[.codex]!
        precondition(!state.shouldRefresh(at: store.now, reason: .timer))
        precondition(!state.shouldRefresh(at: store.now.addingTimeInterval(119), reason: .opened))
        precondition(state.shouldRefresh(at: store.now.addingTimeInterval(120), reason: .opened))
        precondition(state.shouldRefresh(at: store.now, reason: .manual))
        precondition(state.shouldRefresh(at: store.now.addingTimeInterval(300), reason: .timer))
        state.fetching = true
        precondition(!state.shouldRefresh(at: store.now, reason: .manual))
        state.receive(.failure(.busy))
        precondition(!state.shouldRefresh(at: store.now.addingTimeInterval(300), reason: .manual))
        precondition(state.shouldRefresh(at: store.now.addingTimeInterval(900), reason: .timer))
        for problem in [UsageError.missing, .signedOut] {
            state.receive(.failure(problem))
            precondition(state.shouldRefresh(at: store.now, reason: .manual))
            precondition(!state.shouldRefresh(at: store.now.addingTimeInterval(9), reason: .opened))
            precondition(state.shouldRefresh(at: store.now.addingTimeInterval(10), reason: .opened))
        }
    }

    static func render(_ store: UsageStore, _ title: String, _ scheme: ColorScheme) throws {
        let content = Panel(store: store)
            .background(scheme == .dark ? Color(white: 0.135) : Color(white: 0.955))
            .environment(\.colorScheme, scheme)
            .environment(\.locale, Locale(identifier: "en_US"))
        let name = title.lowercased() + (scheme == .dark ? "-dark" : "-light")
        let bounds = try capture(content, name, scheme)
        let expectedWidth = store.layout == .compact && store.detail == nil ? 310 : 356
        precondition(Int(bounds.width) == expectedWidth && bounds.height > 150 && bounds.height < 600)
        print("\(name): \(Int(bounds.width)) × \(Int(bounds.height)) pt")
    }

    static func widgets(_ store: UsageStore, scenario: String) throws {
        let sizes: [(WidgetFamily, String, CGFloat, CGFloat)] = [
            (.systemSmall, "small", 164, 164), (.systemMedium, "medium", 344, 164), (.systemLarge, "large", 344, 344),
        ]
        for (family, label, width, height) in sizes {
            for scheme in [ColorScheme.light, .dark] {
                let name = "widget-\(scenario)-\(label)-\(scheme == .dark ? "dark" : "light")"
                let content = WidgetFace(snapshot: store.widgetSnapshot, family: family)
                    .frame(width: width, height: height)
                    .background(WidgetBackground())
                    .clipShape(RoundedRectangle(cornerRadius: 27.88, style: .continuous))
                    .environment(\.colorScheme, scheme)
                    .environment(\.locale, Locale(identifier: "en_US"))
                let bounds = try capture(content, name, scheme)
                precondition(bounds.width == width && bounds.height == height)
            }
        }
        print("Widget renders: \(scenario) • 3 sizes, light and dark")
    }

    static func capture(_ content: some View, _ name: String, _ scheme: ColorScheme) throws -> NSRect {
        // A hosting view also renders the native macOS controls (notably the options menu).
        let view = NSHostingView(rootView: content)
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: bounds) else {
            fatalError("Unable to render \(name)")
        }
        view.cacheDisplay(in: bounds, to: bitmap)
        try save(bitmap, name)
        return bounds
    }

    static func save(_ bitmap: NSBitmapImageRep, _ name: String) throws {
        let png = bitmap.representation(using: .png, properties: [:])!
        try png.write(to: destination.appendingPathComponent(name + ".png"))
    }
}
