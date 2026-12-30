import Foundation

extension Provider {
    var install: String { "brew install --cask \(self == .codex ? "codex" : "claude-code")" }
    var account: String { self == .codex ? "ChatGPT" : "your Claude account" }
    var setupGuide: URL {
        switch self {
        case .codex: URL(string: "https://developers.openai.com/codex/cli/")!
        case .claude: URL(string: "https://code.claude.com/docs/en/quickstart")!
        }
    }
}

enum UsageError: Error, Sendable, Equatable {
    case missing, signedOut, busy, invalid, unavailable, timedOut, resetting
    case noLimit(String)

    func message(for provider: Provider) -> String {
        switch self {
        case .missing: "In Terminal, run “\(provider.install)” with Homebrew, then “\(provider.signIn)”."
        case .signedOut: "Sign in with “\(provider.signIn)” in Terminal."
        case .busy: "Usage checks are rate limited. PaceBar will retry."
        case .invalid: "The CLI returned an unfamiliar response. Check for updates."
        case .unavailable: "Can’t reach \(provider.name). Check your connection or sign-in."
        case .timedOut: "The usage check timed out. PaceBar will retry."
        case .resetting: "Waiting for the new allowance."
        case .noLimit(let message): message
        }
    }

    static func from(_ message: String) -> UsageError {
        let lower = message.lowercased()
        if ["429", "too many requests"].contains(where: lower.contains) { return .busy }
        // Codex says "authentication required to read rate limits" when signed out.
        if [
            "401", "authentication required", "authentication failed", "authentication_error", "authentication expired",
            "unauthenticated", "not authenticated", "unauthorized", "log in", "login", "not logged in",
            "sign in", "not signed in", "signed out", "invalid api key",
        ].contains(where: lower.contains) {
            return .signedOut
        }
        if lower == "rate limit"
            || ["rate limited", "rate limit exceeded", "rate limit reached", "hit your rate limit", "rate_limit_"]
                .contains(where: lower.contains)
        {
            return .busy
        }
        return .unavailable
    }
}

typealias JSON = [String: Any]

extension Dictionary where Key == String, Value == Any {
    fileprivate func object(_ key: String) -> JSON? { self[key] as? JSON }

    // Codex sends credit amounts as decimal strings. Claude uses minor units plus an exponent.
    fileprivate func amount(_ key: String) -> Double? {
        let value: Double?
        if let raw = self[key] as? String {
            value = Double(raw)
        } else if let raw = self[key] as? NSNumber, CFGetTypeID(raw) != CFBooleanGetTypeID() {
            value = raw.doubleValue
        } else {
            return nil
        }
        guard let value, value.isFinite, value >= 0, value < 1e15 else { return nil }
        return value
    }

    fileprivate func timestamp(_ key: String) -> Date? {
        if let seconds = amount(key), seconds < 32_503_680_000 {
            return Date(timeIntervalSince1970: seconds)
        }
        guard let iso = self[key] as? String else { return nil }
        return (try? Date(iso, strategy: .iso8601))
            ?? (try? Date(iso, strategy: .iso8601.time(includingFractionalSeconds: true)))
    }
}

enum UsageDecoder {
    static func read(_ provider: Provider, payload: JSON, at now: Date) throws -> Reading {
        let reading = try provider == .codex ? codex(payload, now) : claude(payload, now)
        guard !reading.isExpired(at: now) else { throw UsageError.resetting }
        return reading
    }

    private static func codex(_ payload: JSON, _ now: Date) throws -> Reading {
        guard let limits = payload.object("rateLimitsByLimitId")?.object("codex") ?? payload.object("rateLimits")
        else { throw UsageError.invalid }
        let plan = (limits["planType"] as? String)?.capitalized ?? "Codex"
        let windows = ["primary", "secondary"].compactMap { key -> Allowance? in
            guard let window = limits.object(key), let used = window.amount("usedPercent") else { return nil }
            let minutes = window.amount("windowDurationMins") ?? 0
            let name =
                minutes == 10080
                ? "Weekly" : minutes == 300 ? "5-hour" : minutes > 0 ? "\(Int(minutes)) min" : key.capitalized
            return Allowance(name: name, used: used, limit: 100, unit: .percentage, reset: window.timestamp("resetsAt"))
        }
        if let budget = limits.object("individualLimit") {
            let end = budget.timestamp("resetsAt")
            if let total = budget.amount("limit"), total > 0, let used = budget.amount("used") {
                let monthly = Allowance(
                    name: "Monthly", used: used, limit: total, unit: .credits,
                    reset: end, monthly: true)
                return Reading(plan: plan, primary: monthly, otherWindows: windows, observed: now)
            }
            if let left = budget.amount("remainingPercent"), left <= 100 {
                let monthly = Allowance(
                    name: "Monthly", used: 100 - left, limit: 100, unit: .percentage,
                    reset: end, monthly: true)
                return Reading(plan: plan, primary: monthly, otherWindows: windows, observed: now)
            }
        }
        if let first = windows.first {
            return Reading(plan: plan, primary: first, otherWindows: Array(windows.dropFirst()), observed: now)
        }
        if let balance = limits.object("credits")?.amount("balance") {
            throw UsageError.noLimit("\(Unit.credits.format(balance)) available. No monthly cap reported.")
        }
        throw UsageError.noLimit("This plan doesn’t report a personal limit.")
    }

    private static func claude(_ payload: JSON, _ now: Date) throws -> Reading {
        if payload["rate_limits_available"] as? Bool == false {
            throw UsageError.noLimit("This sign-in doesn’t report plan limits.")
        }
        guard let limits = payload.object("rate_limits") else { throw UsageError.unavailable }
        let plan = (payload["subscription_type"] as? String)?.capitalized ?? "Claude"
        let keys = [
            ("five_hour", "5-hour"), ("seven_day", "Weekly"),
            ("seven_day_opus", "Opus weekly"), ("seven_day_sonnet", "Sonnet weekly"),
        ]
        let windows = keys.compactMap { key, name -> Allowance? in
            guard let row = limits.object(key), let used = row.amount("utilization") else { return nil }
            return Allowance(
                name: name, used: used >= 100 ? used : row.amount("utilization_precise") ?? used,
                limit: 100, unit: .percentage, reset: row.timestamp("resets_at"))
        }
        if let budget = claudeBudget(limits, now) {
            return Reading(plan: plan, primary: budget, otherWindows: windows, observed: now)
        }
        if let first = windows.first {
            return Reading(plan: plan, primary: first, otherWindows: Array(windows.dropFirst()), observed: now)
        }
        throw UsageError.noLimit("No personal limit reported. Check /usage in Claude Code.")
    }

    private static func claudeBudget(_ limits: JSON, _ now: Date) -> Allowance? {
        let extra = limits.object("extra_usage") ?? [:]
        let spend = limits.object("spend") ?? [:]
        guard (extra["is_enabled"] as? Bool ?? spend["enabled"] as? Bool) == true else { return nil }
        let reportedEnd = extra.timestamp("resets_at") ?? spend.timestamp("resets_at")
        let end = reportedEnd ?? Allowance.calendar.dateInterval(of: .month, for: now)?.end
        func monthly(_ used: Double, _ limit: Double, _ unit: Unit) -> Allowance? {
            guard limit > 0 else { return nil }
            return Allowance(
                name: "Monthly", used: used, limit: limit, unit: unit, reset: end,
                monthly: true, estimatedReset: reportedEnd == nil)
        }
        // On credit-based plans the legacy USD fields can describe credits rather than money.
        for kind in ["credits", "money"] {
            guard let spent = spend.object("spent")?.object(kind), let cap = spend.object("cap")?.object(kind),
                let used = spent.amount("amount_minor"), let total = cap.amount("amount_minor"),
                let usedExponent = spent.amount("exponent"), let limitExponent = cap.amount("exponent"),
                usedExponent <= 6, limitExponent <= 6
            else { continue }
            let unit: Unit = kind == "credits" ? .credits : .currency(cap["currency"] as? String ?? "USD")
            return monthly(used / pow(10, usedExponent), total / pow(10, limitExponent), unit)
        }
        guard let total = extra.amount("monthly_limit"), let used = extra.amount("used_credits") else { return nil }
        let exponent = extra.amount("decimal_places") ?? 2
        guard exponent <= 6 else { return nil }
        let divisor = pow(10, exponent)
        let unit = (extra["currency"] as? String).map(Unit.currency) ?? .credits
        return monthly(used / divisor, total / divisor, unit)
    }
}
