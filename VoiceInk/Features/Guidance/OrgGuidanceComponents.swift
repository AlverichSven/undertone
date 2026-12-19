import SwiftUI

/// Shared look of the guidance views: the dark glass and violet–blue–teal gradient of the
/// recorder panel, keycaps, a demo waveform and buttons.
enum OrgGuidanceStyle {
    static let violet = Color(red: 0.43, green: 0.36, blue: 1.0)
    static let blue = Color(red: 0.25, green: 0.67, blue: 1.0)
    static let teal = Color(red: 0.16, green: 0.88, blue: 0.82)
    static let gradient = LinearGradient(colors: [violet, blue, teal], startPoint: .leading, endPoint: .trailing)
    static let diagonalGradient = LinearGradient(
        colors: [violet, blue, teal], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let panelTint = Color(red: 0.05, green: 0.05, blue: 0.09)

    /// Colour along the gradient, t in 0...1.
    static func color(at t: Double) -> Color {
        let stops: [(Double, Double, Double)] = [(0.43, 0.36, 1.0), (0.25, 0.67, 1.0), (0.16, 0.88, 0.82)]
        let t = max(0, min(1, t))
        let segment = t < 0.5 ? 0 : 1
        let local = t < 0.5 ? t / 0.5 : (t - 0.5) / 0.5
        let a = stops[segment], b = stops[segment + 1]
        return Color(red: a.0 + (b.0 - a.0) * local, green: a.1 + (b.1 - a.1) * local, blue: a.2 + (b.2 - a.2) * local)
    }
}

/// Dark glass like the recorder panel, with the fine light edge.
struct OrgGlassBackground: View {
    var cornerRadius: CGFloat = 18
    var tintOpacity: Double = 0.72

    var body: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
            OrgGuidanceStyle.panelTint.opacity(tintOpacity)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.06)],
                        startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
    }
}

/// Round gradient badge with a symbol that gently breathes.
struct OrgPulsingSymbol: View {
    let systemName: String
    var size: CGFloat = 30

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = (sin(t * 2.4) + 1) / 2
            ZStack {
                Circle()
                    .fill(OrgGuidanceStyle.diagonalGradient)
                    .opacity(0.25 + 0.2 * pulse)
                    .frame(width: size + 8 * pulse, height: size + 8 * pulse)
                    .blur(radius: 4)
                Circle()
                    .fill(OrgGuidanceStyle.diagonalGradient)
                    .frame(width: size, height: size)
                Image(systemName: systemName)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: size + 8, height: size + 8)
        }
    }
}

/// A keyboard key. `pressed` moves it down and lights the edge in the brand gradient.
struct OrgKeycap: View {
    let label: String
    var symbol: String?
    var pressed = false
    var width: CGFloat = 64
    var height: CGFloat = 56

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.black.opacity(0.55))
                .offset(y: pressed ? 1 : 4)
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(pressed ? 0.2 : 0.16), Color.white.opacity(pressed ? 0.12 : 0.07)],
                        startPoint: .top, endPoint: .bottom)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(
                            pressed ? AnyShapeStyle(OrgGuidanceStyle.diagonalGradient)
                                : AnyShapeStyle(Color.white.opacity(0.14)),
                            lineWidth: pressed ? 1.6 : 1)
                )
                .shadow(color: pressed ? OrgGuidanceStyle.blue.opacity(0.55) : .clear, radius: 12)
                .offset(y: pressed ? 2 : 0)
            VStack(spacing: 2) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 13, weight: .regular))
                }
                Text(label).font(.system(size: 15, weight: .medium))
            }
            .foregroundColor(.white.opacity(0.92))
            .offset(y: pressed ? 2 : 0)
        }
        .frame(width: width, height: height)
    }
}

/// Synthetic running waveform for the animations; `level` 0...1 scales it, 0 is a resting line.
struct OrgDemoWave: View {
    let time: Double
    let level: Double
    var barCount = 34
    var maxHeight: CGFloat = 34

    var body: some View {
        Canvas { graphics, size in
            let spacing: CGFloat = 2.5
            let barWidth = max(2, (size.width - CGFloat(barCount - 1) * spacing) / CGFloat(barCount))
            let midY = size.height / 2
            for index in 0..<barCount {
                let x = CGFloat(index) * (barWidth + spacing)
                let t = Double(index) / Double(max(barCount - 1, 1))
                // Speech-like shape: a few sines moving to the left.
                let phase = time * 7 + Double(index) * 0.55
                let shape = (sin(phase) * 0.5 + 0.5) * (sin(phase * 0.37 + 1.3) * 0.5 + 0.5)
                let envelope = 0.35 + 0.65 * (sin(time * 1.7 + Double(index) * 0.18) * 0.5 + 0.5)
                let value = level * shape * envelope
                let height = max(3, 3 + CGFloat(value) * (min(maxHeight, size.height) - 3))
                let fade = min(1, t * 6)
                let rect = CGRect(x: x, y: midY - height / 2, width: barWidth, height: height)
                graphics.fill(
                    Path(roundedRect: rect, cornerRadius: barWidth / 2),
                    with: .color(OrgGuidanceStyle.color(at: t).opacity((level > 0.05 ? 1 : 0.45) * max(0.2, fade))))
            }
        }
        .frame(height: maxHeight)
    }
}

/// Miniature of the recorder panel: text on top, waveform bar below.
struct OrgMiniRecorder: View {
    let time: Double
    let level: Double
    let text: String
    var modeSymbol = "mic.fill"
    var placeholder = "Ich höre zu …"
    var paused = false

    var body: some View {
        VStack(spacing: 0) {
            Text(text.isEmpty ? placeholder : text)
                .font(.system(size: 12.5, weight: text.isEmpty ? .light : .regular))
                .foregroundColor(.white.opacity(text.isEmpty ? 0.42 : 0.92))
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            HStack(spacing: 8) {
                Image(systemName: modeSymbol)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.7))
                    .frame(width: 16)
                if paused {
                    miniButton("play.fill", highlighted: true)
                } else if modeSymbol == "infinity" {
                    miniButton("pause.fill")
                }
                OrgDemoWave(time: time, level: paused ? 0 : level, barCount: 40, maxHeight: 22)
                miniButton("stop.fill")
                miniButton("xmark")
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Color.black.opacity(0.28))
        }
        .background(OrgGlassBackground(cornerRadius: 12, tintOpacity: 0.8).shadow(radius: 0))
    }

    private func miniButton(_ systemName: String, highlighted: Bool = false) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 7, weight: .semibold))
            .foregroundColor(.white.opacity(0.88))
            .frame(width: 17, height: 17)
            .background(Circle().fill(Color.white.opacity(highlighted ? 0.26 : 0.11)))
    }
}

/// Prefix of `text` for a typing effect, progress 0...1.
func orgTyped(_ text: String, progress: Double) -> String {
    let count = Int((Double(text.count) * max(0, min(1, progress))).rounded(.down))
    return String(text.prefix(count))
}

/// Main button in the brand gradient.
struct OrgPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(Capsule().fill(OrgGuidanceStyle.gradient))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
            .shadow(color: OrgGuidanceStyle.blue.opacity(0.35), radius: 10, y: 3)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .contentShape(Capsule())
    }
}

/// Quiet secondary button.
struct OrgSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .regular))
            .foregroundColor(.white.opacity(configuration.isPressed ? 0.5 : 0.7))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0.07)))
            .contentShape(Capsule())
    }
}
