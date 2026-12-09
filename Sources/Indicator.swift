import SwiftUI

enum IndicatorStyle: String, CaseIterable {
    case light = "Light"
    case frosted = "Frosted"
    case compact = "Compact"
    case dark = "Dark"

    var size: CGSize { self == .compact ? CGSize(width: 162, height: 46) : CGSize(width: 190, height: 56) }
}

struct Indicator: View {
    @ObservedObject var flow: Flow
    var previewStyle: IndicatorStyle? = nil

    private var style: IndicatorStyle { previewStyle ?? flow.indicatorStyle }
    private var compact: Bool { style == .compact }
    private var foreground: Color { style == .dark ? .white : Color(white: 0.13) }
    private var accent: Color { style == .dark ? .mint : Color(red: 0.09, green: 0.41, blue: 0.33) }

    private var title: String {
        switch flow.phase {
        case "listening": return "Listening…"
        case "transcribing": return "Transcribing…"
        case "polishing": return "Polishing…"
        case "done": return "Finished"
        default: return "BolDraft"
        }
    }

    private var details: [String] {
        switch flow.phase {
        case "listening": return [flow.listeningHint]
        case "transcribing": return ["On-device speech"]
        case "polishing", "done": return [flow.status]
        default: return flow.shortcutHints
        }
    }

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            if flow.phase == "listening" {
                HStack(spacing: compact ? 2 : 3) {
                    ForEach(0..<5) { index in
                        let height = 5 + flow.level * [13.0, 24, 32, 21, 12][index] * (compact ? 0.7 : 1)
                        Capsule().fill(accent).frame(width: compact ? 2 : 3, height: height)
                    }
                }.frame(width: compact ? 22 : 32, height: 34).animation(.easeOut(duration: 0.12), value: flow.level)
            } else if flow.phase == "transcribing" || flow.phase == "polishing" {
                ProgressView().controlSize(.small).tint(accent).frame(width: compact ? 22 : 32)
            } else {
                Image(systemName: flow.phase == "done" ? "checkmark.circle.fill" : "waveform")
                    .font(.system(size: compact ? 15 : 23, weight: .medium))
                    .foregroundStyle(accent).frame(width: compact ? 22 : 32)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: compact ? 12 : 13, weight: .semibold))
                    .foregroundStyle(foreground)
                ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                    Text(detail).font(.system(size: 10)).foregroundStyle(foreground.opacity(0.75))
                        .lineLimit(1).allowsTightening(true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, compact ? 10 : 13)
        .frame(width: style.size.width, height: style.size.height)
        .background {
            switch style {
            case .light: Capsule().fill(Color(white: 0.98))
            case .frosted:
                Capsule().fill(.thinMaterial).environment(\.colorScheme, .light)
                    .overlay(Capsule().fill(Color(red: 0.84, green: 0.90, blue: 1).opacity(0.35)))
            case .compact: Capsule().fill(Color(red: 0.91, green: 0.97, blue: 0.94))
            case .dark: Capsule().fill(Color(red: 0.09, green: 0.11, blue: 0.13))
            }
        }
        .overlay(Capsule().strokeBorder(foreground.opacity(0.14)))
    }
}
