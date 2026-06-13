import AppKit

/// Visual state of the gauge — drives both color and any overlaid badge.
enum GaugeState: Equatable {
    /// Filling up within plan allotment (green → amber as it approaches full).
    case withinPlan
    /// Plan full, paying out of extra credits. Full arc, purple, "+" badge.
    case extraCreditsActive
    /// Plan full, no extra credits available. Full arc, red, "!" badge.
    case extraCreditsUnavailable

    static func from(snapshot: UsageSnapshot) -> GaugeState {
        switch snapshot.extra {
        case .notInUse:        return .withinPlan
        case .inUse:           return .extraCreditsActive
        case .unavailable:     return .extraCreditsUnavailable
        }
    }
}

/// Draws the small semicircular gauge shown permanently in the menu bar,
/// MenuMeters-style. The arc fill tracks plan usage; when extra credits are in
/// play the arc is full and recolored, with a corner badge to make the state
/// unmistakable at a glance.
enum GaugeRenderer {
    static func image(fraction: Double,
                      state: GaugeState,
                      size: NSSize = NSSize(width: 24, height: 16)) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        let lineWidth: CGFloat = 2.5
        let radius = min(size.width / 2, size.height) - lineWidth
        let center = NSPoint(x: size.width / 2, y: lineWidth)

        // Track (background arc).
        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 180, endAngle: 0, clockwise: true)
        track.lineWidth = lineWidth
        track.lineCapStyle = .round
        NSColor.tertiaryLabelColor.setStroke()
        track.stroke()

        // Filled portion. When over plan, the arc is always full.
        let displayFraction = state == .withinPlan ? max(0, min(fraction, 1)) : 1.0
        if displayFraction > 0 {
            let endAngle = 180 - 180 * CGFloat(displayFraction)
            let fill = NSBezierPath()
            fill.appendArc(withCenter: center, radius: radius, startAngle: 180, endAngle: endAngle, clockwise: true)
            fill.lineWidth = lineWidth
            fill.lineCapStyle = .round
            color(for: state, fraction: displayFraction).setStroke()
            fill.stroke()
        }

        // Badge for overflow states.
        switch state {
        case .withinPlan:
            break
        case .extraCreditsActive:
            drawBadge("+", color: .systemPurple, in: size)
        case .extraCreditsUnavailable:
            drawBadge("!", color: .systemRed, in: size)
        }

        image.isTemplate = false
        return image
    }

    private static func color(for state: GaugeState, fraction: Double) -> NSColor {
        switch state {
        case .extraCreditsActive:      return .systemPurple
        case .extraCreditsUnavailable: return .systemRed
        case .withinPlan:
            switch fraction {
            case ..<0.7:  return .systemGreen
            case ..<0.9:  return .systemYellow
            default:      return .systemOrange
            }
        }
    }

    private static func drawBadge(_ symbol: String, color: NSColor, in size: NSSize) {
        let font = NSFont.boldSystemFont(ofSize: 9)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        let text = symbol as NSString
        let textSize = text.size(withAttributes: attrs)
        let point = NSPoint(x: size.width - textSize.width, y: size.height - textSize.height)
        text.draw(at: point, withAttributes: attrs)
    }
}
