import SwiftUI

enum IndicatorPhase: String {
    case ready, listening, transcribing, polishing, done

    var label: String {
        switch self {
        case .ready: "Ready"
        case .listening: "Listening"
        case .transcribing: "Transcribing"
        case .polishing: "Polishing"
        case .done: "Finished"
        }
    }
}

enum IndicatorStyle: String, CaseIterable {
    case light = "Light"
    case frosted = "Frosted"
    case compact = "Compact"
    case dark = "Dark"

    var foreground: Color {
        self == .dark ? Color(red: 0.85, green: 0.96, blue: 0.88) : Color(red: 0.09, green: 0.20, blue: 0.15)
    }

    var signal: Color {
        self == .dark ? Color(red: 0.64, green: 0.90, blue: 0.72) : Color(red: 0.14, green: 0.40, blue: 0.29)
    }

    func size(for phase: IndicatorPhase) -> CGSize {
        switch phase {
        case .ready: CGSize(width: self == .compact ? 34 : 48, height: 16)
        case .listening: CGSize(width: self == .compact ? 76 : 105, height: self == .compact ? 25 : 29)
        case .transcribing, .polishing: CGSize(width: 120, height: 29)
        case .done: CGSize(width: 168, height: 29)
        }
    }

    func panelSize(for phase: IndicatorPhase) -> CGSize {
        let capsule = size(for: phase)
        return CGSize(width: capsule.width + 16, height: capsule.height + 16)
    }
}

struct Indicator: View {
    let style: IndicatorStyle
    let phase: IndicatorPhase
    var level: Double = 0
    var message = ""
    var animated = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let size = style.size(for: phase)
        capsuleContent
            .frame(width: size.width, height: size.height)
            .foregroundStyle(style.foreground)
            .background { capsuleBackground }
            .overlay(Capsule().strokeBorder(style.foreground.opacity(style == .dark ? 0.25 : 0.13)))
            .shadow(color: .black.opacity(0.20), radius: 4, y: 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(phase == .done ? message : phase.label)
    }

    @ViewBuilder private var capsuleContent: some View {
        switch phase {
        case .ready:
            Capsule()
                .fill(style.signal.opacity(0.65))
                .frame(width: style == .compact ? 10 : 16, height: 2)
        case .listening:
            HStack(spacing: 8) {
                Circle()
                    .fill(style.signal)
                    .frame(width: 5, height: 5)
                SignalTrace(color: style.signal, level: level, moving: animated)
                    .frame(width: style == .compact ? 38 : 61, height: 16)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: level)
        case .transcribing, .polishing:
            HStack(spacing: 7) {
                if animated && !reduceMotion {
                    ProgressView().controlSize(.mini).tint(style.signal)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(style.signal)
                }
                Text(phase.label).font(.system(size: 11, weight: .medium))
            }
        case .done:
            HStack(spacing: 6) {
                Image(systemName: completionIcon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(style.signal)
                Text(completionLabel)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .allowsTightening(true)
            }
            .padding(.horizontal, 9)
        }
    }

    private var completionLabel: String {
        if message.contains("Audio available") { return "Audio saved in History" }
        if message.contains("AI polishing failed") { return "Polishing failed" }
        if message.contains("Polished copied") { return "Polished copied" }
        if message.contains("Polished in History") { return "Polished in History" }
        if message.contains("Allow Accessibility") { return "Allow paste access" }
        if message.contains("Paste unconfirmed") { return "Paste unconfirmed" }
        if message.contains("Raw copied") { return "Raw copied" }
        if message.contains("Raw saved in History") { return "Raw saved in History" }
        return message.isEmpty ? "Finished" : message
    }

    private var completionIcon: String {
        if message.contains("failed") || message.contains("Audio available") || message.contains("Allow ") {
            return "exclamationmark.circle"
        }
        return "checkmark"
    }

    @ViewBuilder private var capsuleBackground: some View {
        switch style {
        case .light:
            Capsule().fill(Color(red: 0.98, green: 0.99, blue: 0.96))
        case .frosted:
            if reduceTransparency {
                Capsule().fill(Color(red: 0.87, green: 0.93, blue: 0.88))
            } else {
                Capsule().fill(.regularMaterial)
                    .environment(\.colorScheme, .light)
                    .overlay(Capsule().fill(Color(red: 0.89, green: 0.96, blue: 0.90).opacity(0.73)))
            }
        case .compact:
            Capsule().fill(Color(red: 0.84, green: 0.93, blue: 0.86))
        case .dark:
            Capsule().fill(Color(red: 0.08, green: 0.13, blue: 0.12))
        }
    }
}

struct LiveIndicator: View {
    @ObservedObject var flow: Flow

    var body: some View {
        Indicator(style: flow.indicatorStyle, phase: flow.indicatorPhase, level: flow.level, message: flow.status)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SignalTrace: View {
    let color: Color
    var level: Double? = nil
    var moving = false
    var detailed = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving || reduceMotion)) { context in
            let motion = moving && !reduceMotion ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 12) : 0
            Canvas { canvas, size in
                if detailed { drawGrid(in: canvas, size: size) }
                let amplitude = (level.map { 0.09 + min(max($0, 0), 1) * 0.88 } ?? 0.86) * size.height * 0.42
                let layers = detailed ? 4 : 2
                for layer in 0..<layers {
                    let path = curve(size: size, amplitude: amplitude, motion: motion, layer: layer)
                    canvas.stroke(path, with: .color(color.opacity(layer == 0 ? 0.98 : 0.36 - Double(layer) * 0.06)),
                                  style: StrokeStyle(lineWidth: detailed ? (layer == 0 ? 1.8 : 1) : 1.2, lineCap: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func drawGrid(in canvas: GraphicsContext, size: CGSize) {
        let center = size.height / 2
        for line in 1..<6 {
            let x = size.width * CGFloat(line) / 6
            let rule = Path { path in
                path.move(to: CGPoint(x: x, y: size.height * 0.10))
                path.addLine(to: CGPoint(x: x, y: size.height * 0.90))
            }
            canvas.stroke(rule, with: .color(color.opacity(0.10)), style: StrokeStyle(lineWidth: 0.65, dash: [2, 4]))
        }
        let baseline = Path { path in
            path.move(to: CGPoint(x: 0, y: center))
            path.addLine(to: CGPoint(x: size.width, y: center))
        }
        canvas.stroke(baseline, with: .color(color.opacity(0.25)), lineWidth: 0.7)
    }

    private func curve(size: CGSize, amplitude: Double, motion: Double, layer: Int) -> Path {
        let offset = Double(layer) * 0.55
        let samples = detailed ? 140 : 65
        return Path { path in
            for index in 0...samples {
                let t = Double(index) / Double(samples)
                let envelope = pow(sin(Double.pi * t), 1.65)
                let carrier = sin(t * (detailed ? 77 : 38) - motion * .pi + offset)
                let modulation = 0.61 + 0.39 * sin(t * 13 + offset - motion * .pi / 2)
                let point = CGPoint(x: 0.75 + (size.width - 1.5) * t,
                                    y: size.height / 2 + amplitude * envelope * carrier * modulation * (1 - Double(layer) * 0.13))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }
}
