import SwiftUI

extension Provider {
    @MainActor
    var icon: NSImage {
        if let image = NSImage(named: rawValue) { return image }
        return NSImage(systemSymbolName: self == .codex ? "terminal" : "sun.max", accessibilityDescription: name)
            ?? NSImage()
    }

    func tint(_ scheme: ColorScheme) -> Color {
        switch (self, scheme) {
        case (.codex, .dark): Color(red: 0.39, green: 0.73, blue: 1)
        case (.codex, _): Color(red: 0.03, green: 0.45, blue: 0.85)
        case (.claude, .dark): Color(red: 1, green: 0.58, blue: 0.42)
        case (.claude, _): Color(red: 0.81, green: 0.33, blue: 0.12)
        }
    }
}

struct BrandLabel: View {
    let provider: Provider
    var compact = false
    var chevron = true
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: compact ? 6 : 8) {
            Image(nsImage: provider.icon)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .foregroundStyle(provider.tint(scheme))
                .frame(width: compact ? 18 : 22, height: compact ? 18 : 22)
                .accessibilityHidden(true)
            Text(provider.name)
                .font(.system(size: compact ? 13 : 15, weight: .semibold))
                .lineLimit(1)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, -4)
            }
        }
    }
}

struct Meter: View {
    let fraction: Double
    let tint: Color
    var compact = false

    var body: some View {
        Canvas { context, size in
            let count = compact ? 1 : 50
            let step = size.width / CGFloat(count)
            var path = Path()
            for i in 0..<count {
                let segment = CGRect(x: CGFloat(i) * step, y: 0, width: step - (compact ? 0 : 1.8), height: size.height)
                path.addRoundedRect(in: segment, cornerSize: CGSize(width: 0.65, height: 0.65))
            }
            context.fill(path, with: .color(.primary.opacity(0.11)))
            context.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * fraction, height: size.height)))
            context.fill(path, with: .color(tint))
        }
        .frame(height: compact ? 5 : 13)
        .clipShape(RoundedRectangle(cornerRadius: 2.5))
        .accessibilityHidden(true)
    }
}

struct Dial: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.11), lineWidth: 8)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(percent(fraction))
                    .font(.system(size: 25, weight: .semibold))
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                Text("left").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
        }
        .frame(width: 94, height: 94)
        .padding(.vertical, 5)
    }
}

struct CardBackground: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var hovering = false
    var compact = false

    func body(content: Content) -> some View {
        let outline = RoundedRectangle(cornerRadius: compact ? 11 : 15, style: .continuous)
        let base = scheme == .dark ? 0.06 : 0.65
        content
            .background(.white.opacity(base + (hovering ? 0.09 : 0)), in: outline)
            .overlay(outline.strokeBorder(.primary.opacity(contrast == .increased ? 0.4 : 0.09), lineWidth: 0.75))
            .contentShape(outline)
    }
}
