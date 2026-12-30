import Combine
import Foundation
import ServiceManagement
import UserNotifications

enum PanelLayout: String, CaseIterable {
    case forecast = "Forecast"
    case dials = "Dials"
    case compact = "Compact"
}

enum BarStyle: String, CaseIterable {
    case remaining = "Remaining now"
    case projected = "Remaining at reset"
    case rings = "Compact rings"
}

struct ProviderState: Sendable {
    var reading: Reading?
    var problem: UsageError?
    var lastAttempt: Date?
    var fetching = false

    var needsSetup: Bool { problem == .missing || problem == .signedOut }

    var failed: Bool {
        guard let problem, !needsSetup else { return false }
        if case .noLimit = problem { return false }
        return true
    }

    func shouldRefresh(at now: Date, reason: UsageStore.Reason) -> Bool {
        guard !fetching else { return false }
        guard let lastAttempt else { return true }
        let age = now.timeIntervalSince(lastAttempt)
        if age < 0 { return true }
        if problem == .busy { return age >= 900 }
        if reading?.isExpired(at: now) == true || problem == .resetting { return age >= 30 }
        switch reason {
        case .manual: return true
        case .opened: return age >= (needsSetup ? 10 : 120)
        case .timer: return age >= 300
        }
    }

    mutating func receive(_ result: Result<Reading, UsageError>) {
        fetching = false
        switch result {
        case .success(let reading):
            self.reading = reading
            problem = nil
        case .failure(let problem):
            self.problem = problem
            switch problem {
            case .signedOut, .noLimit, .resetting, .missing: reading = nil
            case .busy, .unavailable, .timedOut, .invalid: break
            }
        }
    }
}

@MainActor
final class UsageStore: ObservableObject {
    enum Reason { case timer, opened, manual }

    @Published var states = [Provider: ProviderState]()
    @Published var now = Date()
    @Published var detail: Provider?
    @Published var message: String?
    @Published var login = SMAppService.mainApp.status
    @Published var desktopSize: DesktopWidgetSize {
        didSet {
            defaults.set(desktopSize.rawValue, forKey: "desktopSize")
            updateDesktop?()
        }
    }
    var desktopAnchor: CGPoint? {
        get {
            guard let point = defaults.array(forKey: "desktopAnchor") as? [Double], point.count == 2,
                point.allSatisfy(\.isFinite)
            else { return nil }
            return CGPoint(x: point[0], y: point[1])
        }
        set { defaults.set(newValue.map { [$0.x, $0.y] }, forKey: "desktopAnchor") }
    }
    @Published var layout: PanelLayout {
        didSet {
            defaults.set(layout.rawValue, forKey: "layout")
            if layout == .compact {
                barStyle = .rings
            } else if oldValue == .compact && barStyle == .rings {
                barStyle = .remaining
            }
        }
    }
    @Published var barStyle: BarStyle {
        didSet {
            defaults.set(barStyle.rawValue, forKey: "barStyle")
            updateBar?()
        }
    }
    @Published private(set) var reminders: Bool {
        didSet { defaults.set(reminders, forKey: "reminders") }
    }
    private let defaults: UserDefaults
    var updateBar: (() -> Void)?
    var updateDesktop: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        desktopSize = DesktopWidgetSize(rawValue: defaults.string(forKey: "desktopSize") ?? "") ?? .off
        layout = PanelLayout(rawValue: defaults.string(forKey: "layout") ?? "") ?? .forecast
        barStyle = BarStyle(rawValue: defaults.string(forKey: "barStyle") ?? "") ?? .remaining
        reminders = defaults.bool(forKey: "reminders")
    }

    var fetching: Bool { states.values.contains(where: \.fetching) }
    var failed: Bool { states.values.contains(where: \.failed) }
    var setupProviders: [Provider] { Provider.allCases.filter { states[$0]?.needsSetup == true } }
    var setupOnly: Bool { setupProviders.count == Provider.allCases.count }

    var updated: String {
        if fetching { return "Refreshing…" }
        if setupOnly { return "Waiting for setup" }
        let dates = Provider.allCases.compactMap { reading($0)?.observed }
        guard let oldest = dates.min() else {
            if failed { return "Check failed" }
            return states.isEmpty ? "Checking usage…" : "No allowance reported"
        }
        let age = now.timeIntervalSince(oldest)
        let when = age < 60 ? "just now" : "\(duration(age)) ago"
        return failed ? "Check failed · data from \(when)" : "Updated \(when)"
    }

    func reading(_ provider: Provider) -> Reading? {
        guard let state = states[provider], !state.needsSetup,
            let current = state.reading, !current.isExpired(at: now)
        else { return nil }
        return current
    }

    var reset: Date? {
        let dates = Provider.allCases.compactMap { reading($0)?.primary.reset }
        guard let first = dates.first, dates.allSatisfy({ abs($0.timeIntervalSince(first)) < 60 }) else { return nil }
        return first
    }

    var heading: String {
        if setupOnly { return "Set up PaceBar" }
        let monthly = Provider.allCases.compactMap { reading($0) }.filter(\.primary.monthly)
        guard !monthly.isEmpty else { return "Usage" }
        var style = Date.FormatStyle().month(.wide)
        style.timeZone = .gmt
        return "\(now.formatted(style)) forecast"
    }

    var signal: String? {
        let valid = Provider.allCases.filter { states[$0]?.problem == nil }
        let atRisk = valid.filter { reading($0)?.forecast?.runsOut == true }
        if !atRisk.isEmpty {
            return atRisk.count == 2 ? "Both may run out early" : "\(atRisk[0].name) may run out early"
        }
        let under = valid.filter { reading($0)?.forecast?.roomToSpare == true }
        if under.isEmpty { return nil }
        return under.count == 2 ? "Room to use more on both plans" : "Room to use more on \(under[0].name)"
    }

    func refresh(_ reason: Reason, only requested: Provider? = nil) {
        now = Date()
        if reason == .opened { login = SMAppService.mainApp.status }
        for provider in Provider.allCases where requested == nil || requested == provider {
            var state = states[provider] ?? ProviderState()
            guard state.shouldRefresh(at: now, reason: reason) else { continue }
            state.fetching = true
            state.lastAttempt = now
            states[provider] = state
            Task {
                let result = await Task.detached(priority: .utility) { () -> Result<Reading, UsageError> in
                    do { return .success(try UsageClient(provider: provider).fetch()) } catch let error as UsageError {
                        return .failure(error)
                    } catch { return .failure(.unavailable) }
                }.value
                now = Date()
                states[provider]?.receive(result)
                if detail == provider && reading(provider) == nil { detail = nil }
                if !fetching { publishWidgets() }
                updateBar?()
                if !fetching && reminders { await remindIfNeeded() }
            }
        }
        updateBar?()
    }

    func changeLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
            login = service.status
            if login == .requiresApproval { message = "Allow PaceBar in System Settings → Login Items." }
        } catch {
            message = "Couldn’t update Login Items. Check System Settings."
        }
    }

    func changeReminders() {
        if reminders {
            reminders = false
            return
        }
        Task {
            do {
                let center = UNUserNotificationCenter.current()
                reminders = try await center.requestAuthorization(options: [.alert, .sound])
                if reminders {
                    await remindIfNeeded()
                } else {
                    message = "Allow PaceBar in System Settings → Notifications."
                }
            } catch { message = "Couldn’t enable notifications." }
        }
    }

    private func remindIfNeeded() async {
        let candidates: [(Provider, Forecast, Date)] = Provider.allCases.compactMap { provider in
            guard states[provider]?.problem == nil, let reading = reading(provider),
                let end = reading.primary.reset, let forecast = reading.forecast,
                forecast.roomToSpare, end.timeIntervalSince(now) <= 3 * 86400,
                defaults.double(forKey: "reminded.\(provider.rawValue)") != end.timeIntervalSince1970
            else { return nil }
            return (provider, forecast, end)
        }
        guard !candidates.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "Room to use more before reset"
        content.body = candidates.map { provider, forecast, _ in
            "\(provider.name): \(percent(1 - forecast.fraction)) projected unused."
        }.joined(separator: " ")
        do {
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "month-end", content: content, trigger: nil)
            )
            for (provider, _, end) in candidates {
                defaults.set(end.timeIntervalSince1970, forKey: "reminded.\(provider.rawValue)")
            }
        } catch { message = "Couldn’t send the month-end reminder." }
    }
}
