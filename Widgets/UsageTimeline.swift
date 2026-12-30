import Foundation
import OSLog
import WidgetKit

struct UsageEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot

    // Keep the gallery independent of the user's cached balances.
    static var example: Self {
        let end = Allowance.calendar.dateInterval(of: .month, for: Date())!.end
        let observed = end.addingTimeInterval(-30 * 3600)
        func sample(_ used: Double, _ limit: Double, estimated: Bool = false) -> WidgetBalance {
            let allowance = Allowance(
                name: "Monthly", used: used, limit: limit, unit: .credits, reset: end,
                monthly: true, estimatedReset: estimated)
            return WidgetBalance(Reading(plan: "", primary: allowance, observed: observed))
        }
        return Self(
            date: observed,
            snapshot: WidgetSnapshot(codex: sample(14570, 40000), claude: sample(300, 2000, estimated: true)))
    }
}

struct UsageTimeline: TimelineProvider {
    private static let logger = Logger(subsystem: "local.pacebar.PaceBar", category: "WidgetTimeline")

    func placeholder(in context: Context) -> UsageEntry { .example }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (UsageEntry) -> Void) {
        let now = Date()
        completion(context.isPreview ? .example : UsageEntry(date: now, snapshot: load().visible(at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<UsageEntry>) -> Void) {
        let result = timeline(for: load(), at: Date())
        let count = result.entries.first?.snapshot.balances.count ?? 0
        Self.logger.notice(
            "Prepared \(context.family.description, privacy: .public) with \(count, privacy: .public) balances")
        completion(result)
    }

    func timeline(for snapshot: WidgetSnapshot, at now: Date) -> Timeline<UsageEntry> {
        let entries = snapshot.entryDates(from: now).map {
            UsageEntry(date: $0, snapshot: snapshot.visible(at: $0))
        }
        let nextCheck = now.addingTimeInterval(15 * 60)
        let nextReset = snapshot.visible(at: now).balances.compactMap(\.allowance.reset).min()
        return Timeline(entries: entries, policy: .after(min(nextReset ?? nextCheck, nextCheck)))
    }

    func load() -> WidgetSnapshot {
        do {
            return try WidgetCache.local().read()
        } catch {
            Self.logger.error("Snapshot unavailable, error code: \((error as NSError).code, privacy: .public)")
            return WidgetSnapshot()
        }
    }
}
