import SwiftUI

struct ProviderCard: View {
    @ObservedObject var store: UsageStore
    let provider: Provider
    var wideDial = false
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    private var compact: Bool { store.layout == .compact }
    private var dials: Bool { store.layout == .dials }
    private var state: ProviderState { store.states[provider] ?? ProviderState() }
    private var color: Color { provider.tint(scheme) }

    var body: some View {
        if let reading = store.reading(provider) {
            Button {
                store.detail = provider
            } label: {
                VStack(alignment: dials ? .center : .leading, spacing: compact ? 8 : 0) {
                    if dials && wideDial {
                        HStack(spacing: 8) {
                            VStack(spacing: 0) { dialHeader(reading.primary) }
                                .frame(maxWidth: .infinity)
                            Divider().frame(height: 128)
                            VStack(spacing: 0) { stats(reading) }
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        if dials { dialHeader(reading.primary) } else { barHeader(reading.primary) }
                        stats(reading)
                    }
                    if state.problem != nil {
                        Label("Last known usage", systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .padding(.top, 7)
                    }
                }
                .frame(maxWidth: .infinity, alignment: dials ? .center : .leading)
                .padding(.vertical, compact ? 11 : 14)
                .padding(.horizontal, dials ? 8 : compact ? 11 : 14)
                .modifier(CardBackground(hovering: hovering, compact: compact))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help("Show \(provider.name) usage and reset details")
            .accessibilityHint("Show the full allowance and forecast")
        } else {
            VStack(alignment: dials ? .center : .leading, spacing: 10) {
                BrandLabel(provider: provider, compact: compact || dials, chevron: false)
                if let problem = state.problem {
                    Text(problem.message(for: provider)).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Checking usage…")
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: compact ? 55 : 98, alignment: dials ? .center : .leading)
            .padding(dials ? 10 : 14)
            .modifier(CardBackground(compact: compact))
        }
    }

    @ViewBuilder
    private func stats(_ reading: Reading) -> some View {
        if let forecast = reading.forecast {
            forecastBlock(forecast)
        } else {
            windowInfo(reading)
        }
    }

    @ViewBuilder
    private func barHeader(_ allowance: Allowance) -> some View {
        HStack {
            BrandLabel(provider: provider, compact: compact)
            Spacer(minLength: 3)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(percent(allowance.fractionLeft))
                    .font(.system(size: compact ? 14 : 18, weight: .semibold))
                    .foregroundStyle(allowance.fractionLeft < 0.1 ? Color.red : .primary)
                Text("left").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        Meter(fraction: allowance.fractionLeft, tint: color, compact: compact)
            .padding(.top, compact ? 0 : 11)
        if !compact && allowance.unit != .percentage {
            Text(allowance.balance)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.top, 6)
        }
    }

    @ViewBuilder
    private func dialHeader(_ allowance: Allowance) -> some View {
        BrandLabel(provider: provider, compact: true, chevron: false)
        Dial(fraction: allowance.fractionLeft, tint: color).padding(.vertical, 11)
        if allowance.unit != .percentage {
            Text("\(allowance.unit.format(allowance.left)) left")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder
    private func forecastBlock(_ forecast: Forecast) -> some View {
        if compact {
            HStack(spacing: 4) {
                Text(forecast.runsOut ? forecast.summary : "\(forecast.summary) by reset")
                    .foregroundStyle(forecast.runsOut ? Color.red : .secondary)
                Spacer(minLength: 2)
                Text("Target \(forecast.rate(forecast.target))").foregroundStyle(.secondary)
            }
            .font(.system(size: 11.5))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        } else {
            if !dials || !wideDial { Divider().padding(.vertical, 11) }
            let stack = dials ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 0))
            stack {
                stat("By reset at this pace", forecast.summary, forecast.difference, warning: forecast.runsOut)
                Divider().frame(height: dials ? 1 : 49)
                stat(
                    "\(forecast.interval.name) target", forecast.rate(forecast.target),
                    "\(forecast.rate(forecast.pace)) now"
                )
                .padding(.leading, dials ? 0 : 16)
            }
        }
    }

    private func stat(_ title: String, _ value: String, _ subtitle: String, warning: Bool = false) -> some View {
        VStack(alignment: dials ? .center : .leading, spacing: 3) {
            Text(title).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: dials ? 16 : 15, weight: .semibold))
                .foregroundStyle(warning ? Color.red : .primary)
            Text(subtitle).foregroundStyle(.secondary)
        }
        .font(.system(size: 11.5))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity, alignment: dials ? .center : .leading)
    }

    private func windowInfo(_ reading: Reading) -> some View {
        VStack(alignment: dials ? .center : .leading, spacing: 5) {
            if reading.primary.monthly {
                Text(
                    reading.primary.reset == nil ? "Reset date unavailable" : "Forecast available after the first hour")
            } else {
                Text("\(reading.primary.name) window")
                ForEach(reading.otherWindows, id: \.name) { item in
                    Text("\(item.name) · \(percent(item.fractionLeft)) left")
                }
            }
            if store.reset == nil, let reset = reading.primary.reset {
                Text("Resets in \(duration(reset.timeIntervalSince(store.now)))")
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.top, compact ? 0 : 10)
    }
}
