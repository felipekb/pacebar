import SwiftUI
import WidgetKit

@main
struct PaceBarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: UsageTimeline()) { entry in
            WidgetRoot(entry: entry)
        }
        .configurationDisplayName("Usage & Forecast")
        .description("See what’s left in Codex and Claude Code, projected usage at reset, and your target pace.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct WidgetRoot: View {
    let entry: UsageEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        WidgetFace(snapshot: entry.snapshot, family: family)
            .containerBackground(for: .widget) { WidgetBackground() }
            .widgetURL(WidgetDestination.overview.url)
    }
}
