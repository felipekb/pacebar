import AppKit

@MainActor
struct StatusIcon {
    private struct Entry {
        let provider: Provider
        let text: String
        let fraction: Double?
        let summary: String
    }

    private let entries: [Entry]
    private let style: BarStyle
    private let failed: Bool
    let description: String

    init(_ store: UsageStore) {
        style = store.barStyle
        failed = store.failed
        entries = Provider.allCases.compactMap { provider in
            guard let reading = store.reading(provider) else { return nil }
            let forecast = reading.forecast
            let left = reading.primary.fractionLeft
            let value = store.barStyle == .projected ? forecast.map { max(0, 1 - $0.fraction) } : left
            var summary = "\(provider.name): \(percent(left)) left"
            if let forecast {
                summary += forecast.runsOut ? " · \(forecast.summary)" : " · \(forecast.summary) at reset"
                summary += " · \(forecast.difference)"
            }
            if store.states[provider]?.problem != nil { summary += " (last known)" }
            return Entry(provider: provider, text: value.map(percent) ?? "—", fraction: value, summary: summary)
        }
        let issues = Provider.allCases.compactMap { provider -> String? in
            guard let state = store.states[provider], state.failed, store.reading(provider) == nil,
                let problem = state.problem
            else { return nil }
            return "\(provider.name): \(problem.message(for: provider))"
        }
        let empty = store.setupOnly ? "Open to set up Codex or Claude Code" : store.updated
        let title = "PaceBar · \(entries.isEmpty ? empty : style.rawValue)"
        description = ([title] + entries.map(\.summary) + issues).joined(separator: "\n")
    }

    func image() -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: NSColor.black,
        ]
        let sizes = entries.map { ($0.text as NSString).size(withAttributes: attributes) }
        let gap: CGFloat = style == .rings ? 4 : 11
        let leading: CGFloat = style == .projected && !entries.isEmpty ? 16 : 0
        let widths: [CGFloat] = sizes.map { style == .rings ? 17 : 20 + ceil($0.width) }
        let contentWidth = entries.isEmpty ? 18 : leading + widths.reduce(0, +) + gap * CGFloat(entries.count - 1)
        let width = contentWidth + (failed ? 11 : 0)
        let size = NSSize(width: width, height: 18)
        let image = NSImage(size: size)
        image.isTemplate = true
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(width * 2), pixelsHigh: 36, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0
            ), let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return image }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: 2, y: 2)
        context.imageInterpolation = .high
        if entries.isEmpty {
            drawPaceBarMark()
        } else if style == .projected {
            NSImage(systemSymbolName: "clock", accessibilityDescription: nil)?
                .draw(in: NSRect(x: 0, y: 3, width: 12, height: 12))
        }
        var x = leading
        for (index, entry) in entries.enumerated() {
            if style == .rings {
                drawRing(at: x, entry: entry)
            } else {
                entry.provider.icon.draw(in: NSRect(x: x, y: 1, width: 16, height: 16))
                let y = floor((18 - sizes[index].height) / 2)
                (entry.text as NSString).draw(at: NSPoint(x: x + 20, y: y), withAttributes: attributes)
            }
            x += widths[index] + gap
        }
        if failed { ("!" as NSString).draw(at: NSPoint(x: width - 7, y: 1), withAttributes: attributes) }
        bitmap.size = size
        image.addRepresentation(bitmap)
        return image
    }

    // A clickable version of the app icon when there are no balances to draw.
    private func drawPaceBarMark() {
        NSColor.black.setStroke()
        let bars = NSBezierPath()
        bars.lineWidth = 3
        bars.lineCapStyle = .round
        for index in 0..<3 {
            let x = CGFloat(2 + 5 * index)
            let height = CGFloat(4 + 4 * index)
            bars.move(to: NSPoint(x: x, y: 3))
            bars.line(to: NSPoint(x: x + 0.23 * height, y: 3 + height))
        }
        bars.stroke()
    }

    private func drawRing(at x: CGFloat, entry: Entry) {
        let center = NSPoint(x: x + 8.5, y: 9)
        let track = NSBezierPath(ovalIn: NSRect(x: center.x - 7, y: 2, width: 14, height: 14))
        track.lineWidth = 2.6
        NSColor.black.withAlphaComponent(0.27).setStroke()
        track.stroke()
        if let fraction = entry.fraction, fraction > 0 {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: 7, startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
            arc.lineWidth = 2.6
            arc.lineCapStyle = .round
            NSColor.black.setStroke()
            arc.stroke()
        }
        entry.provider.icon.draw(in: NSRect(x: center.x - 4, y: 5, width: 8, height: 8))
    }
}
