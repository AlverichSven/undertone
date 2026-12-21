import SwiftUI

/// Waveform of the organisation build (Undertone).
///
/// A running band like a recorder's level trace: the current voice level enters on the right and
/// moves to the left, so speech draws its real shape over the last few seconds. The band scrolls
/// smoothly between samples; older values fade out to the left. Colours run violet, blue, teal.
struct OrgWaveformView: View {
    let audioMeterProvider: () -> AudioMeter
    var barWidth: CGFloat = 3
    var barSpacing: CGFloat = 2.5
    var maxHeight: CGFloat = 36
    var minHeight: CGFloat = 3

    /// History kept for the widest possible band; the view shows as many bars as fit its width.
    private static let maxSlots = 256

    @StateObject private var history = OrgWaveHistory()

    private static let colors: [(Double, Double, Double)] = [
        (0.43, 0.36, 1.0),
        (0.25, 0.67, 1.0),
        (0.16, 0.88, 0.82),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            // Sample on the frames the timeline renders; `levels` is plain storage, so this
            // does not invalidate the view.
            let levels = history.tick(audioMeterProvider(), at: context.date, slots: Self.maxSlots)
            let progress = history.progress(at: context.date)
            Canvas { graphics, size in
                let step = barWidth + barSpacing
                // As many bars as fit the available width, so the band fills the bar edge to edge.
                let barCount = max(1, min(Self.maxSlots - 1, Int((size.width + barSpacing) / step)))
                let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing
                let originX = (size.width - totalWidth) / 2
                let midY = size.height / 2
                // Shift left by the time since the last sample, so the band glides.
                let shift = CGFloat(progress) * step

                graphics.clip(to: Path(CGRect(x: originX, y: 0, width: totalWidth, height: size.height)))
                for index in 0...barCount {
                    // Rightmost bar = newest sample; one extra bar slides in from the right.
                    let age = barCount - index
                    let level = age < levels.count ? levels[age] : 0
                    let x = originX + CGFloat(index) * step - shift
                    let t = Double(max(0, min(1, (x - originX) / max(totalWidth, 1))))
                    // Oldest values fade out over the left edge only; a soft edge on the right.
                    let fade = min(1, t * 8) * min(1, (1 - t) * 30 + 0.25)
                    let height = max(minHeight, minHeight + CGFloat(level) * (maxHeight - minHeight))
                    let rect = CGRect(x: x, y: midY - height / 2, width: barWidth, height: height)
                    graphics.fill(
                        Path(roundedRect: rect, cornerRadius: barWidth / 2),
                        with: .color(Self.color(at: t).opacity((level > 0.02 ? 1.0 : 0.5) * max(0.15, fade)))
                    )
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: maxHeight)
    }

    private static func color(at t: Double) -> Color {
        let segment = t < 0.5 ? 0 : 1
        let local = t < 0.5 ? t / 0.5 : (t - 0.5) / 0.5
        let a = colors[segment], b = colors[segment + 1]
        return Color(
            red: a.0 + (b.0 - a.0) * local,
            green: a.1 + (b.1 - a.1) * local,
            blue: a.2 + (b.2 - a.2) * local
        )
    }
}

/// Smoothed history of the voice level (0...1), newest first.
@MainActor
final class OrgWaveHistory: ObservableObject {
    /// Samples per second: with about 120 bars the band shows roughly the last six to seven seconds.
    nonisolated static let sampleRate: Double = 18

    private(set) var levels: [Double] = []
    private var smoothed: Double = 0
    private var peakHold: Double = 0

    private var lastSample = Date.distantPast

    /// Adds a sample at the sample rate and returns the current history.
    func tick(_ meter: AudioMeter, at date: Date, slots: Int) -> [Double] {
        // Track the loudest moment between samples, so short syllables are not lost.
        peakHold = max(peakHold, Self.level(of: meter))
        if date.timeIntervalSince(lastSample) >= 1.0 / Self.sampleRate {
            lastSample = date.timeIntervalSince(lastSample) > 1 ? date : lastSample.addingTimeInterval(1.0 / Self.sampleRate)
            push(peakHold, slots: slots)
            peakHold = 0
        }
        return levels
    }

    /// 0...1 within the current sample interval, used to scroll smoothly between samples.
    func progress(at date: Date) -> Double {
        max(0, min(1, date.timeIntervalSince(lastSample) * Self.sampleRate))
    }

    private static func level(of meter: AudioMeter) -> Double {
        // Same boost as the upstream visualizer, plus a little peak for livelier shape.
        max(0, min(1, pow(meter.averagePower, 0.7) * 0.8 + meter.peakPower * 0.2))
    }

    private func push(_ raw: Double, slots: Int) {
        // Fast attack, slower release: words pop up, pauses settle smoothly.
        let factor = raw > smoothed ? 0.75 : 0.35
        smoothed += (raw - smoothed) * factor
        // Small natural variation so neighbouring bars are not identical.
        let jitter = Double.random(in: 0.82...1.0)
        levels.insert(smoothed * jitter, at: 0)
        if levels.count > slots { levels.removeLast(levels.count - slots) }
    }
}

/// Resting band of the organisation build: small flat bars across the full available width,
/// matching the running waveform, so nothing jumps between states.
struct OrgStaticWaveView: View {
    var barWidth: CGFloat = 3
    var barSpacing: CGFloat = 2.5
    var barHeight: CGFloat = 4
    var color: Color = .white

    var body: some View {
        Canvas { graphics, size in
            let step = barWidth + barSpacing
            let barCount = max(1, Int((size.width + barSpacing) / step))
            let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barSpacing
            let originX = (size.width - totalWidth) / 2
            let y = (size.height - barHeight) / 2
            for index in 0..<barCount {
                let rect = CGRect(x: originX + CGFloat(index) * step, y: y, width: barWidth, height: barHeight)
                graphics.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(color.opacity(0.5)))
            }
        }
        .frame(maxWidth: .infinity)
    }
}
