import SwiftUI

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
        load(.codex, 14570, 40000)
        load(.claude, 300, 2000)
        precondition(store.signal?.contains("both") == true)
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
        store.states[.codex]?.receive(.failure(.timedOut))
        precondition(store.reading(.codex) != nil && store.failed)
        store.states[.claude]?.receive(.failure(.signedOut))
        precondition(store.reading(.claude) == nil)
        try render(store, "offline", .dark)
        refreshRules(store)
        store.now = end
        precondition(store.reading(.codex) == nil)
        print("Native view and refresh checks passed")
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
    }

    static func render(_ store: UsageStore, _ title: String, _ scheme: ColorScheme) throws {
        let content = Panel(store: store)
            .background(scheme == .dark ? Color(white: 0.135) : Color(white: 0.955))
            .environment(\.colorScheme, scheme)
            .environment(\.locale, Locale(identifier: "en_US"))
        // A hosting view also renders the native macOS controls (notably the options menu).
        let view = NSHostingView(rootView: content)
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: bounds) else {
            fatalError("Unable to render \(title)")
        }
        view.cacheDisplay(in: bounds, to: bitmap)
        let expectedWidth = store.layout == .compact && store.detail == nil ? 310 : 356
        precondition(Int(bounds.width) == expectedWidth && bounds.height > 150 && bounds.height < 600)
        let name = title.lowercased() + (scheme == .dark ? "-dark" : "-light")
        try save(bitmap, name)
        print("\(name): \(Int(bounds.width)) × \(Int(bounds.height)) pt")
    }

    static func save(_ bitmap: NSBitmapImageRep, _ name: String) throws {
        let png = bitmap.representation(using: .png, properties: [:])!
        try png.write(to: destination.appendingPathComponent(name + ".png"))
    }
}
