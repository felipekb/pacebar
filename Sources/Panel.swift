import SwiftUI

extension NSPopover {
    func installPanel(_ store: UsageStore) {
        let content = Panel(
            store: store,
            onResize: { [weak self] size in
                self?.resizePanel(to: size)
            })
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = [.preferredContentSize, .intrinsicContentSize]
        contentViewController = controller
        preparePanelSize()
    }

    // A hidden hosting view can retain its previous fittingSize until the next layout pass.
    func preparePanelSize() {
        guard let controller = contentViewController as? NSHostingController<Panel> else { return }
        controller.view.layoutSubtreeIfNeeded()
        resizePanel(to: controller.sizeThatFits(in: NSScreen.main?.visibleFrame.size ?? .zero))
    }

    private func resizePanel(to size: CGSize) {
        guard size.width > 0, size.height > 0, contentSize != size else { return }
        contentSize = size
    }
}

struct Panel: View {
    @ObservedObject var store: UsageStore
    var onResize: ((CGSize) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let provider = store.detail, let reading = store.reading(provider) {
                detail(provider, reading)
            } else {
                overview
            }
            if let message = store.message {
                HStack {
                    Text(message).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark.circle.fill") { store.message = nil }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
            }
            footer
        }
        .monospacedDigit()
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .frame(width: store.layout == .compact && store.detail == nil ? 310 : 356)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            onResize?($0)
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(store.heading)
                        .font(.system(size: store.layout == .compact ? 14 : 16, weight: .semibold))
                    Spacer(minLength: 4)
                    if let reset = store.reset {
                        let approximate = Provider.allCases.contains {
                            store.reading($0)?.primary.estimatedReset == true
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                            Text("\(approximate ? "≈" : "")\(duration(reset.timeIntervalSince(store.now))) left")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .help(
                            "\(reset.formatted(date: .abbreviated, time: .shortened))\(approximate ? " · Claude reset estimated" : "")"
                        )
                    }
                }
                if store.setupOnly {
                    Text("Connect either account or both.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                } else if let signal = store.signal, store.layout != .compact {
                    let risk = Provider.allCases.contains { store.reading($0)?.forecast?.runsOut == true }
                    HStack(spacing: 5) {
                        Image(systemName: risk ? "exclamationmark.triangle" : "arrow.up.right.circle")
                        Text(signal)
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(risk ? Color.red : .secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 2)
            let setup = store.setupProviders
            let stack =
                store.layout == .dials && setup.isEmpty
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 9))
                : AnyLayout(VStackLayout(spacing: 9))
            stack {
                ForEach(Provider.allCases.filter { !setup.contains($0) }, id: \.self) { provider in
                    ProviderCard(store: store, provider: provider, wideDial: !setup.isEmpty)
                }
                ForEach(setup, id: \.self) { provider in
                    ProviderSetupCard(store: store, provider: provider)
                }
            }
        }
    }

    @ViewBuilder
    private func detail(_ provider: Provider, _ reading: Reading) -> some View {
        HStack {
            Button {
                store.detail = nil
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").fontWeight(.semibold)
                    BrandLabel(provider: provider, chevron: false)
                }
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.leftArrow, modifiers: [])
            .accessibilityLabel("Back to overview")
            Spacer()
            Text(reading.plan).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 5)
        DetailCard(provider: provider, reading: reading, problem: store.states[provider]?.problem)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Circle().fill(statusColor)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(store.updated)
                .font(.system(size: 11.5))
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Button {
                store.refresh(.manual)
            } label: {
                Image(systemName: "arrow.clockwise").frame(width: 26, height: 25)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("r", modifiers: .command)
            .disabled(store.fetching)
            .accessibilityLabel("Refresh usage")
            .help("Refresh both accounts (⌘R)")
            Menu {
                Picker("Layout", selection: $store.layout) {
                    ForEach(PanelLayout.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.menu)
                Picker("Menu bar", selection: $store.barStyle) {
                    ForEach(BarStyle.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.menu)
                Menu("Desktop widgets") {
                    Button("How to Add a Widget") {
                        store.message =
                            "Right-click your desktop, choose Edit Widgets, then search for PaceBar. Keep PaceBar running for fresh usage."
                    }
                    Button("Refresh Widgets") { store.refresh(.manual) }
                        .disabled(store.fetching)
                    Divider()
                    Menu("Pin an Extra Panel") {
                        Picker("Size", selection: desktopSelection) {
                            ForEach(DesktopWidgetSize.allCases, id: \.self) { Text($0.label) }
                        }
                        .pickerStyle(.inline)
                        if store.desktopSize != .off {
                            Divider()
                            Button("Reset Position") {
                                store.desktopAnchor = nil
                                store.updateDesktop?()
                            }
                        }
                    }
                }
                Divider()
                Toggle(
                    "Month-end reminder", isOn: Binding(get: { store.reminders }, set: { _ in store.changeReminders() })
                )
                if store.login == .requiresApproval {
                    Button("Allow in Login Items…") { store.changeLogin() }
                } else {
                    Toggle(
                        "Open at login",
                        isOn: Binding(get: { store.login == .enabled }, set: { _ in store.changeLogin() }))
                }
                Divider()
                Button("How forecasts work") {
                    store.message =
                        "The forecast uses this month’s average so far. The target spreads what’s left over the time until reset. Optional reminders flag more than 10% projected unused in the last 3 days."
                }
                Button("Quit PaceBar") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis").frame(width: 26, height: 25)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("PaceBar options")
            .help("Layout, desktop widget, reminders and settings")
        }
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
    }

    private var statusColor: Color {
        if store.failed { return .orange }
        if store.fetching || !Provider.allCases.contains(where: { store.reading($0) != nil }) { return .secondary }
        return .green
    }

    private var desktopSelection: Binding<DesktopWidgetSize> {
        Binding(
            get: { store.desktopSize },
            set: { size in
                store.desktopSize = size
                store.message =
                    size == .off
                    ? nil : "Panel added behind your windows. Drag to move it, or right-click to resize or remove it."
            })
    }
}

private struct DetailCard: View {
    let provider: Provider
    let reading: Reading
    let problem: UsageError?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let quota = reading.primary
        VStack(alignment: .leading, spacing: 11) {
            if let problem {
                Text(problem.message(for: provider))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("\(quota.unit.format(quota.left, precise: true)) left")
                .font(.system(size: 22, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
            Meter(fraction: quota.fractionLeft, tint: provider.tint(scheme))
            row(
                "Used",
                "\(quota.unit.format(quota.used, precise: true, includeUnit: false)) of \(quota.unit.format(quota.limit))"
            )
            if let forecast = reading.forecast {
                Divider()
                row("Average so far", forecast.rate(forecast.pace))
                row("Projected usage", "\(percent(forecast.fraction)) · \(forecast.difference)")
                row("\(forecast.interval.name) target", forecast.rate(forecast.target))
                Text(explanation(forecast))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let reset = quota.reset {
                Divider()
                row(
                    quota.estimatedReset ? "Estimated reset" : "Resets",
                    reset.formatted(date: .abbreviated, time: .shortened))
                if quota.estimatedReset {
                    Text("Claude reports a monthly cap. The reset assumes midnight UTC on the first of the month.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(reading.otherWindows, id: \.name) { window in
                row(window.name, "\(percent(window.fractionLeft)) left")
            }
        }
        .font(.system(size: 12))
        .padding(15)
        .modifier(CardBackground())
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.78)
        }
    }

    private func explanation(_ forecast: Forecast) -> String {
        if forecast.allowance.left == 0 { return "You’ve used this allowance." }
        if forecast.runsOut {
            return
                "At this month’s pace, you’ll reach the limit in \(duration(forecast.allowance.left / forecast.pace * forecast.interval.rawValue)). The target spreads your allowance through reset."
        }
        let unused = percent(1 - forecast.fraction)
        return
            "At this month’s pace, \(unused) will go unused. The target spreads the balance across the remaining \(duration(forecast.timeLeft))."
    }
}
