import Foundation

@main
@MainActor
enum CoreTests {
    static var tests = 0

    static func check(_ result: Bool, _ label: String, line: Int = #line) throws {
        guard result else { throw Failure(label: "\(label) at line \(line)") }
        tests += 1
    }

    struct Failure: Error { let label: String }

    static func expectError(_ expected: UsageError, _ block: () throws -> Reading) throws {
        do {
            _ = try block()
            throw Failure(label: "Expected \(expected)")
        } catch let error as UsageError { try check(error == expected, "Got \(error), expected \(expected)") }
    }

    static func main() throws {
        if CommandLine.arguments.contains("--live") {
            try liveCheck()
            return
        }
        try forecasts()
        try providers()
        try widgets()
        try protocolChecks()
        print("Passed \(tests) checks")
    }

    static func forecasts() throws {
        let end = try Date("2028-03-01T00:00:00Z", strategy: .iso8601)
        let middle = end.addingTimeInterval(-14.5 * 86400)
        func sample(_ used: Double) -> Allowance {
            Allowance(name: "Monthly", used: used, limit: 580, unit: .credits, reset: end, monthly: true)
        }
        let budget = sample(145)
        let projection = Forecast(budget, at: middle)!
        try check(projection.projected == 290, "Leap February")
        try check(projection.target == 30 && projection.pace == 10, "Target and rate include half-days")
        try check(projection.unused == 290 && !projection.roomToSpare, "Only nudge late in month")
        let weekLeft = end.addingTimeInterval(-7 * 86400)
        try check(!Forecast(sample(396), at: weekLeft)!.roomToSpare, "No nudge at exactly 90% projected usage")
        try check(Forecast(sample(395), at: weekLeft)!.roomToSpare, "Nudge below 90% in the last week")
        try check(!Forecast(sample(395), at: weekLeft.addingTimeInterval(-1))!.roomToSpare, "No early nudge")
        let onTrack = Forecast(sample(290), at: middle)!
        try check(onTrack.fraction == 1 && !onTrack.runsOut && onTrack.target == onTrack.pace, "On target")
        try check(Forecast(budget, at: end.addingTimeInterval(-86400))!.roomToSpare, "Underuse nudge")
        try check(Forecast(budget, at: end.addingTimeInterval(-3600))!.target == 435, "Last hour")
        try check(Forecast(budget, at: end.addingTimeInterval(-60))!.interval == .minute, "Last minute")
        try check(Forecast(budget, at: end) == nil && Forecast(budget, at: end.addingTimeInterval(1)) == nil, "Expired")
        try check(Forecast(budget, at: end.addingTimeInterval(-29 * 86400 + 10)) == nil, "Start of cycle")
        try check(Forecast(sample(0), at: middle)!.projected == 0, "No spend")
        let fast = Forecast(sample(500), at: middle)!
        try check(fast.runsOut && fast.unused == 0 && fast.summary.hasPrefix("Out in"), "Early exhaustion")
        let overage = sample(610)
        try check(overage.left == 0 && Forecast(overage, at: middle)!.target == 0, "Overage")
        try check(percent(0.003) == "<1%" && percent(0.999) == ">99%", "Don't round to empty or full")
    }

    static func providers() throws {
        let now = try Date("2026-12-30T18:00:00Z", strategy: .iso8601)
        let end = try Date("2027-01-01T00:00:00Z", strategy: .iso8601)
        let individual: JSON = [
            "limit": "40000", "used": "14570.5", "remainingPercent": 64, "resetsAt": end.timeIntervalSince1970,
        ]
        let codex: JSON = ["rateLimitsByLimitId": ["codex": ["individualLimit": individual, "planType": "business"]]]
        let business = try UsageDecoder.read(.codex, payload: codex, at: now)
        try check(
            business.primary.left == 25429.5 && !business.primary.estimatedReset, "String credits and exact reset")
        try check(business.forecast!.target == 20343.6, "December target")
        try check(business.forecast!.summary == "38% used", "Partial December forecast")
        try expectError(.resetting) { try UsageDecoder.read(.codex, payload: codex, at: end) }
        let fallback = try UsageDecoder.read(
            .codex, payload: ["rateLimits": ["individualLimit": ["remainingPercent": 43]]], at: now)
        try check(fallback.primary.used == 57 && fallback.forecast == nil, "Missing reset")
        let window: JSON = ["usedPercent": 75, "windowDurationMins": 300, "resetsAt": end.timeIntervalSince1970]
        let rolling = try UsageDecoder.read(
            .codex, payload: ["rateLimits": ["primary": window, "secondary": window]], at: now)
        try check(
            rolling.primary.left == 25 && rolling.otherWindows.count == 1 && rolling.forecast == nil, "Rolling windows")
        let legacy: JSON = [
            "extra_usage": ["is_enabled": true, "used_credits": 1025, "monthly_limit": 25000, "currency": "USD"]
        ]
        var limits = legacy
        let spend: JSON = [
            "cap": ["credits": ["exponent": 2, "amount_minor": 200000]],
            "spent": ["credits": ["exponent": 2, "amount_minor": 30025]],
        ]
        limits["spend"] = spend
        limits["five_hour"] = ["utilization": 23, "utilization_precise": 23.1, "resets_at": "2026-12-30T19:12:34.000Z"]
        let enterprise = try UsageDecoder.read(
            .claude, payload: ["subscription_type": "enterprise", "rate_limits": limits], at: now)
        try check(
            enterprise.primary.left == 1699.75 && enterprise.primary.unit == .credits,
            "Credit plan takes precedence over legacy USD")
        try check(enterprise.primary.reset == end && enterprise.primary.estimatedReset, "Estimated UTC reset")
        let reported: JSON = [
            "rate_limits": [
                "extra_usage": [
                    "is_enabled": true, "monthly_limit": 500, "used_credits": 50, "decimal_places": 0,
                    "resets_at": "2026-12-31T21:00:00Z",
                ]
            ]
        ]
        let exact = try UsageDecoder.read(.claude, payload: reported, at: now)
        try check(
            exact.primary.reset == end.addingTimeInterval(-10800) && !exact.primary.estimatedReset, "Reported reset")
        try check(exact.primary.left == 450, "Zero exponent")
        try check(
            enterprise.otherWindows.first?.used == 23.1 && enterprise.otherWindows.first?.reset != nil,
            "Fractional ISO date")
        let money = try UsageDecoder.read(.claude, payload: ["rate_limits": legacy], at: now)
        try check(
            money.primary.used == 10.25 && money.primary.limit == 250 && money.primary.unit == .currency("USD"),
            "Minor currency units")
        let claudeWindows = try UsageDecoder.read(
            .claude,
            payload: [
                "rate_limits": [
                    "extra_usage": ["is_enabled": false],
                    "seven_day": ["utilization": 100, "utilization_precise": 99.9],
                ]
            ], at: now)
        try check(claudeWindows.primary.left == 0 && claudeWindows.forecast == nil, "Full window when blocked")
        try expectError(.invalid) { try UsageDecoder.read(.codex, payload: [:], at: now) }
        try expectError(.unavailable) { try UsageDecoder.read(.claude, payload: [:], at: now) }
        try check(UsageError.from("429 Too Many Requests") == .busy, "Backoff message")
        try check(UsageError.from("Rate limit exceeded") == .busy, "Explicit rate limiting")
        try check(UsageError.from("Could not fetch rate limits: offline") == .unavailable, "Offline is not a 429")
        try check(UsageError.from("please log in") == .signedOut, "Sign-in message")
        try check(UsageError.from("Not logged in") == .signedOut, "Signed out message")
        try check(UsageError.from("Not signed in") == .signedOut, "Missing account message")
        try check(Provider.codex.install == "brew install --cask codex", "Codex install command")
        try check(Provider.claude.install == "brew install --cask claude-code", "Claude install command")
        try check(Provider.codex.signIn == "codex login", "Codex sign-in command")
        try check(Provider.claude.signIn == "claude auth login", "Claude sign-in command")
    }

    static func widgets() throws {
        let now = try Date("2026-12-30T18:00:00Z", strategy: .iso8601)
        let end = now.addingTimeInterval(30 * 3600)
        let quota = Allowance(
            name: "Monthly", used: 300, limit: 2000, unit: .credits, reset: end,
            monthly: true, estimatedReset: true)
        let short = Allowance(
            name: "5-hour", used: 30, limit: 100, unit: .percentage,
            reset: now.addingTimeInterval(600))
        let claude = Reading(plan: "omitted-plan", primary: quota, otherWindows: [short], observed: now)
        let codex = Reading(plan: "other-plan", primary: short, observed: now)
        let snapshot = WidgetSnapshot(codex: WidgetBalance(codex), claude: WidgetBalance(claude))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = WidgetCache(file: directory.appendingPathComponent("test.json"))
        try check((try? cache.read()) == nil, "First launch without saved usage")
        try cache.write(snapshot)
        let saved = try cache.read()
        try check(saved == snapshot, "Widget cache round trip")
        let permissions = try FileManager.default.attributesOfItem(atPath: cache.file.path)[.posixPermissions] as? Int
        try check(permissions == 0o600, "Snapshot is owner-only")
        let contents = try String(contentsOf: cache.file, encoding: .utf8)
        try check(!contents.contains("plan") && !contents.contains("otherWindows"), "No account or other window data")
        try check(saved[.claude]?.forecast?.target == claude.forecast?.target, "Shared forecast math")
        try check(saved[.codex]?.forecast == nil, "No forecast for a rolling window")
        try check(saved.visible(at: now).claude?.allowance.estimatedReset == true, "Estimated reset retained")
        try check(saved.visible(at: now.addingTimeInterval(600)).codex == nil, "Remove each balance on reset")
        let stale = saved.visible(at: now.addingTimeInterval(1800))
        try check(stale.claude?.lastKnown == true && stale.claude?.forecast == nil, "Stale until refresh")
        try check(saved.visible(at: now.addingTimeInterval(86400)).balances.isEmpty, "Hide day-old readings")
        try check(saved.visible(at: now.addingTimeInterval(-600)).balances.isEmpty, "Ignore future data")
        try check(
            saved.entryDates(from: now) == [
                now, now.addingTimeInterval(600),
                now.addingTimeInterval(1800), now.addingTimeInterval(86400),
            ], "Order and deduplicate timeline changes")
        try cache.write(WidgetSnapshot())
        try check(try cache.read().balances.isEmpty, "Clear old data on sign-out")
        let legacy = try JSONDecoder().decode(WidgetSnapshot.self, from: Data("{}".utf8))
        try check(legacy.setup == nil, "Older snapshots have no setup hints")
        try cache.write(WidgetSnapshot(claude: WidgetBalance(claude), setup: [.codex]))
        let single = try cache.read().visible(at: now)
        try check(single.needsSetup(.codex) && !single.needsSetup(.claude), "Provider-specific setup hint")
        let expired = single.visible(at: now.addingTimeInterval(86400))
        try check(expired.needsSetup(.codex) && !expired.needsSetup(.claude), "Expiry does not imply sign-out")
        try Data("invalid".utf8).write(to: cache.file)
        try check((try? cache.read()) == nil, "Unreadable snapshots are rejected")
        for link in [WidgetDestination.overview, .detail(.codex), .detail(.claude)] {
            try check(WidgetDestination(url: link.url) == link, "Widget link \(link)")
        }
        for url in ["pacebar://usage/unknown", "pacebar://usage/codex?run=true", "https://usage/claude"] {
            try check(WidgetDestination(url: URL(string: url)!) == nil, "Reject unexpected link \(url)")
        }
    }

    static func protocolChecks() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bin = home.appendingPathComponent(".local/bin")
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        func mock(_ provider: Provider, _ script: String) throws {
            let url = bin.appendingPathComponent(provider.rawValue)
            try ("#!/bin/sh\nset -eu\n" + script + "\n").write(to: url, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
        let codex = UsageClient(provider: .codex, timeout: 1, home: home)
        let claude = UsageClient(provider: .claude, timeout: 1, home: home)
        try mock(
            .codex,
            #"""
            read -r init
            echo '{"id":1,"result":{}}'
            read -r ack
            read -r usage
            case "$usage" in *account/rateLimits/read*) ;; *) exit 2 ;; esac
            echo '{"method":"unrelated"}'
            printf '%s' '{"id":2,"result":{"rateLimits":'
            echo '{"individualLimit":{"used":"2.5","limit":"10"}}}}'
            """#)
        try check(try codex.fetch().primary.left == 7.5, "Codex handshake and chunked data")
        try mock(
            .codex,
            #"""
            read -r init
            echo '{"id":1,"result":{}}'
            read -r ack
            read -r usage
            echo '{"id":2,"error":{"code":-32600,"message":"codex account authentication required to read rate limits"}}'
            """#)
        try expectError(.signedOut) { try codex.fetch() }
        try mock(
            .claude,
            #"""
            read -r init
            echo '{"type":"control_response","response":{"subtype":"success","request_id":"init","response":{}}}'
            read -r usage
            case "$usage" in *get_usage*'"skip_behaviors":true'*) ;; *) exit 2 ;; esac
            echo '{"type":"control_response","response":{"subtype":"success","request_id":"limits","response":{"rate_limits":{"five_hour":{"utilization":24}}}}}'
            """#)
        try check(try claude.fetch().primary.left == 76, "Claude control requests only")
        func claudeWithoutLimits(_ account: String, subscription: String = "null") throws {
            try mock(
                .claude,
                #"""
                read -r init
                echo '{"type":"control_response","response":{"subtype":"success","request_id":"init","response":{"account":\#(account)}}}'
                read -r usage
                echo '{"type":"control_response","response":{"subtype":"success","request_id":"limits","response":{"subscription_type":\#(subscription),"rate_limits_available":false,"rate_limits":null}}}'
                """#)
        }
        let noLimits = UsageError.noLimit("This sign-in doesn’t report plan limits.")
        let noToken = #"{"tokenSource":"none","apiProvider":"firstParty"}"#
        try claudeWithoutLimits(noToken)
        try expectError(.signedOut) { try claude.fetch() }
        try claudeWithoutLimits(noToken, subscription: #""pro""#)
        try expectError(noLimits) { try claude.fetch() }
        try claudeWithoutLimits(#"{"tokenSource":"none","apiProvider":"firstParty","subscriptionType":"pro"}"#)
        try expectError(noLimits) { try claude.fetch() }
        try claudeWithoutLimits(#"{"tokenSource":"none","apiProvider":"firstParty","apiKeySource":"config"}"#)
        try expectError(noLimits) { try claude.fetch() }
        try claudeWithoutLimits(#"{"tokenSource":"none","apiProvider":"bedrock"}"#)
        try expectError(noLimits) { try claude.fetch() }
        try mock(
            .claude,
            #"echo '{"type":"control_response","response":{"subtype":"error","request_id":"init","error":"please log in"}}'"#
        )
        try expectError(.signedOut) { try claude.fetch() }
        try mock(.codex, "read -r init\nread -r more")
        try expectError(.timedOut) { try UsageClient(provider: .codex, timeout: 0.15, home: home).fetch() }
        try mock(.codex, "exit 1")
        try expectError(.unavailable) { try codex.fetch() }
    }

    static func liveCheck() throws {
        var failed = false
        for provider in Provider.allCases {
            do {
                let reading = try UsageClient(provider: provider).fetch()
                let quota = reading.primary
                print("\(provider.name) · \(reading.plan) · \(percent(quota.fractionLeft)) left · \(quota.balance)")
                if let f = reading.forecast {
                    print("  Forecast: \(f.summary), \(f.difference). Target: \(f.rate(f.target)).")
                }
            } catch let error as UsageError {
                print("\(provider.name): \(error.message(for: provider))")
                failed = true
            }
        }
        if failed { exit(1) }
    }
}
