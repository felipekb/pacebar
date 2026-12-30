import Foundation

enum Provider: String, CaseIterable, Codable, Sendable {
    case codex, claude

    var name: String { self == .codex ? "Codex" : "Claude Code" }
    var signIn: String { self == .codex ? "codex login" : "claude auth login" }
}

enum Unit: Codable, Equatable, Sendable {
    case credits
    case currency(String)
    case percentage

    func format(_ amount: Double, precise: Bool = false, includeUnit: Bool = true) -> String {
        let digits = precise || (amount > 0 && amount < 10) ? 2 : 0
        let number = amount.formatted(.number.precision(.fractionLength(0...digits)))
        switch self {
        case .credits: return includeUnit ? "\(number) credits" : number
        case .currency(let code):
            return amount.formatted(.currency(code: code).precision(.fractionLength(digits)))
        case .percentage: return "\(number)%"
        }
    }
}

func percent(_ fraction: Double) -> String {
    if fraction > 0 && fraction < 0.01 { return "<1%" }
    if fraction > 0.99 && fraction < 1 { return ">99%" }
    return fraction.formatted(.percent.precision(.fractionLength(0)))
}

func duration(_ seconds: TimeInterval) -> String {
    if seconds < 60 { return "<1m" }
    let minutes = Int(seconds / 60)
    if minutes >= 1440 { return "\(minutes / 1440)d \(minutes / 60 % 24)h" }
    if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m" }
    return "\(minutes)m"
}

struct Allowance: Codable, Sendable, Equatable {
    let name: String
    let used: Double
    let limit: Double
    let unit: Unit
    let reset: Date?
    var monthly = false
    var estimatedReset = false

    var left: Double { max(0, limit - used) }
    var fractionLeft: Double { left / limit }
    var balance: String {
        if unit == .percentage { return name }
        return "\(unit.format(left, includeUnit: false)) of \(unit.format(limit)) left"
    }

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
}

struct Reading: Sendable, Equatable {
    let plan: String
    let primary: Allowance
    var otherWindows: [Allowance] = []
    let observed: Date

    func isExpired(at now: Date) -> Bool {
        primary.reset.map { $0 <= now } ?? false
    }

    var forecast: Forecast? { Forecast(primary, at: observed) }
}

struct Forecast: Sendable {
    let projected: Double
    let target: Double
    let pace: Double
    let timeLeft: TimeInterval
    let interval: RateInterval
    let allowance: Allowance

    enum RateInterval: Double, Sendable {
        case day = 86400
        case hour = 3600
        case minute = 60
        var name: String {
            switch self {
            case .day: "Daily"
            case .hour: "Hourly"
            case .minute: "Per-minute"
            }
        }
        var suffix: String {
            switch self {
            case .day: "day"
            case .hour: "hr"
            case .minute: "min"
            }
        }
    }

    init?(_ allowance: Allowance, at now: Date) {
        guard allowance.monthly, let end = allowance.reset,
            let start = Allowance.calendar.date(byAdding: .month, value: -1, to: end)
        else { return nil }
        let elapsed = now.timeIntervalSince(start)
        let remaining = end.timeIntervalSince(now)
        // A handful of minutes at the beginning of a cycle makes a poor monthly forecast.
        guard elapsed >= 3600, remaining > 0 else { return nil }
        self.allowance = allowance
        timeLeft = remaining
        interval = remaining >= 86400 ? .day : remaining >= 3600 ? .hour : .minute
        projected = allowance.used * end.timeIntervalSince(start) / elapsed
        target = allowance.left * interval.rawValue / max(remaining, 60)
        pace = allowance.used * interval.rawValue / elapsed
    }

    var fraction: Double { projected / allowance.limit }
    var shortfall: Double { projected - allowance.limit }
    var unused: Double { max(0, -shortfall) }
    var runsOut: Bool { shortfall > 0.000001 }
    var roomToSpare: Bool { fraction < 0.9 && timeLeft <= 7 * 86400 }
    var summary: String {
        if allowance.left == 0 { return "Limit reached" }
        if runsOut {
            return "Out in \(duration(allowance.left / pace * interval.rawValue))"
        }
        return "\(percent(min(1, fraction))) used"
    }
    var difference: String {
        let value = allowance.unit.format(abs(shortfall), includeUnit: false)
        return runsOut ? "\(value) over limit" : "\(value) unused"
    }
    func rate(_ value: Double) -> String {
        "\(allowance.unit.format(value, includeUnit: false)) / \(interval.suffix)"
    }
}
