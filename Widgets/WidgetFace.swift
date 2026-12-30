import SwiftUI
import WidgetKit

struct WidgetBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(red: 0.13, green: 0.15, blue: 0.19), Color(red: 0.09, green: 0.09, blue: 0.11)]
                : [.white, Color(red: 0.95, green: 0.96, blue: 0.98)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct WidgetFace: View {
    let snapshot: WidgetSnapshot
    let family: WidgetFamily
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        Group {
            if snapshot.balances.isEmpty {
                empty
            } else {
                switch family {
                case .systemSmall: small
                case .systemMedium: medium
                default: large
                }
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(family == .systemSmall ? 14 : family == .systemMedium ? 15 : 17)
    }

    private var empty: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                logo(.codex, size: 24)
                logo(.claude, size: 24)
            }
            Text("Open PaceBar").font(.system(size: 15, weight: .semibold))
            Text(emptyMessage)
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private var emptyMessage: String {
        guard let setup = snapshot.setup, let first = setup.first else { return "Refresh to see your allowances." }
        return setup.count == 1 ? "Set up \(first.name) to see usage." : "Set up Codex or Claude Code to see usage."
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Provider.allCases, id: \.self) { provider in
                let balance = snapshot[provider]
                HStack(spacing: 10) {
                    ZStack {
                        if !snapshot.needsSetup(provider) {
                            Circle().stroke(.primary.opacity(0.12), lineWidth: 4)
                            Circle()
                                .trim(from: 0, to: balance?.allowance.fractionLeft ?? 0)
                                .stroke(tint(provider), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .widgetAccentable()
                        }
                        logo(provider, size: 18)
                    }
                    .frame(width: 35, height: 35)
                    .padding(2)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(provider.name).font(.system(size: 11.5, weight: .medium))
                        if snapshot.needsSetup(provider) {
                            Text("Set up").font(.system(size: 13)).foregroundStyle(.secondary)
                        } else {
                            remaining(balance, size: 21)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 3)
            }
            updated
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1).minimumScaleFactor(0.72)
    }

    private var medium: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                providerView(.codex)
                Divider()
                providerView(.claude)
            }
            HStack(spacing: 4) {
                updated
                Spacer(minLength: 0)
                sharedReset
            }
        }
        .lineLimit(1).minimumScaleFactor(0.75)
    }

    @ViewBuilder
    private func providerView(_ provider: Provider) -> some View {
        if snapshot.needsSetup(provider) {
            Link(destination: WidgetDestination.overview.url) {
                VStack(alignment: .leading, spacing: 9) {
                    brand(provider, size: family == .systemMedium ? 17 : 21)
                    HStack(spacing: 4) {
                        Text("Set up in PaceBar")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: family == .systemMedium ? .infinity : nil, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if family == .systemMedium {
            column(provider)
        } else {
            section(provider)
        }
    }

    private func column(_ provider: Provider) -> some View {
        let balance = snapshot[provider]
        return Link(destination: WidgetDestination.detail(provider).url) {
            VStack(alignment: .leading, spacing: 0) {
                brand(provider, size: 17)
                Spacer(minLength: 3)
                remaining(balance, size: 30)
                Spacer(minLength: 3)
                bar(provider, balance, segments: 28)
                Spacer(minLength: 6)
                if let forecast = balance?.forecast {
                    Text(forecast.runsOut ? forecast.summary : "\(forecast.summary) by reset")
                        .foregroundStyle(forecast.runsOut ? warning : .primary)
                } else {
                    status(balance)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(snapshot.balances.contains(where: { $0.forecast != nil }) ? "Usage forecast" : "Usage")
                    .font(.system(size: 16, weight: .semibold))
                Spacer(minLength: 0)
                updated
            }
            Spacer(minLength: 6)
            providerView(.codex)
            Spacer(minLength: 6)
            Divider()
            Spacer(minLength: 6)
            providerView(.claude)
            if sharedResetDate != nil {
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                    sharedReset
                }
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.75)
    }

    private func section(_ provider: Provider) -> some View {
        let balance = snapshot[provider]
        return Link(destination: WidgetDestination.detail(provider).url) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 4) {
                    brand(provider, size: 21)
                    Spacer(minLength: 0)
                    remaining(balance, size: 21)
                }
                bar(provider, balance, segments: 50)
                if let balance {
                    HStack(spacing: 4) {
                        Text(balance.allowance.balance)
                        Spacer(minLength: 0)
                        if sharedResetDate == nil, let date = balance.allowance.reset {
                            reset(date, estimated: balance.allowance.estimatedReset)
                        }
                    }
                    .foregroundStyle(.secondary)
                }
                if let forecast = balance?.forecast {
                    HStack(spacing: 10) {
                        stat("By reset", forecast.summary, forecast.difference, alert: forecast.runsOut)
                        stat(
                            "\(forecast.interval.name) target", forecast.rate(forecast.target),
                            "\(forecast.rate(forecast.pace)) so far")
                    }
                } else {
                    status(balance).frame(height: 48)
                }
            }
            .font(.system(size: 11.5))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    private func stat(_ title: String, _ value: String, _ note: String, alert: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(alert ? warning : .primary)
            Text(note).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tint(_ provider: Provider) -> Color {
        renderingMode == .fullColor ? provider.tint(scheme) : .primary
    }

    private var warning: Color {
        guard renderingMode == .fullColor else { return .primary }
        return scheme == .dark
            ? Color(red: 1, green: 0.58, blue: 0.53) : Color(red: 0.7, green: 0.17, blue: 0.11)
    }

    private func logo(_ provider: Provider, size: CGFloat) -> some View {
        Image(nsImage: provider.icon).renderingMode(.template).resizable()
            .frame(width: size, height: size).foregroundStyle(tint(provider))
            .widgetAccentable().accessibilityHidden(true)
    }

    private func brand(_ provider: Provider, size: CGFloat) -> some View {
        HStack(spacing: 6) {
            logo(provider, size: size)
            Text(provider.name).font(.system(size: size == 17 ? 13 : 15, weight: .semibold))
        }
    }

    @ViewBuilder
    private func remaining(_ balance: WidgetBalance?, size: CGFloat) -> some View {
        if let balance {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(percent(balance.allowance.fractionLeft))
                    .font(.system(size: size, weight: .semibold))
                Text("left").font(.system(size: size == 30 ? 13 : 11)).foregroundStyle(.secondary)
            }
        } else {
            Text("Unavailable").font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private func bar(_ provider: Provider, _ balance: WidgetBalance?, segments: Int) -> some View {
        let fraction = balance?.allowance.fractionLeft ?? 0
        return HStack(spacing: 1.5) {
            ForEach(0..<segments, id: \.self) { index in
                RoundedRectangle(cornerRadius: 0.8)
                    .fill(.primary.opacity(0.12))
                    .overlay {
                        let fill = min(1, max(0, fraction * Double(segments) - Double(index)))
                        RoundedRectangle(cornerRadius: 0.8).fill(tint(provider))
                            .scaleEffect(x: fill, anchor: .leading).widgetAccentable()
                    }
            }
        }
        .frame(height: 9).accessibilityHidden(true)
    }

    @ViewBuilder
    private func status(_ balance: WidgetBalance?) -> some View {
        if let balance, !balance.lastKnown {
            let allowance = balance.allowance
            let message = allowance.reset == nil ? "No reset reported" : "Forecast pending"
            Text(allowance.monthly ? message : "\(allowance.name) window").foregroundStyle(.secondary)
        } else {
            Text(balance == nil ? "Open PaceBar" : "Last known usage").foregroundStyle(.secondary)
        }
    }

    private var updated: some View {
        let lastKnown = snapshot.balances.contains(where: \.lastKnown)
        return HStack(spacing: 4) {
            if lastKnown { Image(systemName: "exclamationmark.triangle") }
            if let date = snapshot.oldest {
                Text(lastKnown ? "Last known" : "As of")
                Text(date, style: .time)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
    }

    private var sharedResetDate: Date? {
        let dates = snapshot.balances.compactMap(\.allowance.reset)
        guard dates.count == Provider.allCases.count, dates.first == dates.last else { return nil }
        return dates.first
    }

    @ViewBuilder
    private var sharedReset: some View {
        if let date = sharedResetDate {
            reset(date, estimated: snapshot.balances.contains { $0.allowance.estimatedReset })
        }
    }

    private func reset(_ date: Date, estimated: Bool) -> some View {
        let stamp = date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return Text("Resets \(estimated ? "≈ " : "")\(stamp)")
            .font(.system(size: 11)).foregroundStyle(.secondary)
    }
}
