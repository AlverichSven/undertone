import SwiftUI

/// Small looping animations of the tour and the "Neu in dieser Version" window.
/// Each one is driven by time only (TimelineView), so they need no state and never get stuck.

/// Shared frame: the animation's local time within its loop, in seconds.
private struct OrgLoop<Content: View>: View {
    let period: Double
    @ViewBuilder let content: (_ local: Double, _ time: Double) -> Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            content(time.truncatingRemainder(dividingBy: period), time)
        }
    }
}

/// 0 before `start`, 1 after `end`, linear between.
private func ramp(_ value: Double, _ start: Double, _ end: Double) -> Double {
    guard end > start else { return value >= end ? 1 : 0 }
    return max(0, min(1, (value - start) / (end - start)))
}

/// A text field in which dictated text appears.
private struct OrgDemoTextField: View {
    let text: String
    var caretVisible = true
    var appIcon = "envelope.fill"

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: appIcon)
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.5))
                .padding(.top, 2)
            (Text(text) + Text(caretVisible ? "|" : " ").foregroundColor(OrgGuidanceStyle.blue))
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(.white.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(3)
        }
        .padding(12)
        .frame(height: 64, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        )
    }
}

// MARK: - Welcome: speak, Undertone types

struct OrgWelcomeAnimation: View {
    private let sentence = "Danke für die Unterlagen, ich melde mich morgen früh."

    var body: some View {
        OrgLoop(period: 6) { local, time in
            let speaking = local < 3.2
            let typing = ramp(local, 3.3, 4.6)
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    OrgPulsingSymbol(systemName: "waveform", size: 34)
                    OrgDemoWave(time: time, level: speaking ? 0.95 : 0.05, barCount: 30, maxHeight: 34)
                        .frame(width: 220)
                }
                Image(systemName: "arrow.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OrgGuidanceStyle.diagonalGradient)
                    .opacity(speaking ? 0.35 : 1)
                OrgDemoTextField(
                    text: orgTyped(sentence, progress: typing),
                    caretVisible: Int(time * 2) % 2 == 0)
                    .frame(width: 340)
            }
        }
    }
}

// MARK: - Hold to dictate

struct OrgHoldAnimation: View {
    let keyName: String
    private let sentence = "Können wir das Meeting auf Donnerstag verschieben?"

    var body: some View {
        OrgLoop(period: 6.5) { local, time in
            let pressed = local > 0.5 && local < 3.4
            let live = ramp(local, 0.9, 3.2)
            let pasted = local >= 3.6
            VStack(spacing: 16) {
                HStack(spacing: 18) {
                    VStack(spacing: 6) {
                        OrgKeycap(label: keyName, symbol: keyName == "fn" ? "globe" : nil, pressed: pressed)
                        Text(pressed ? "gedrückt halten" : (local < 0.5 ? "" : "loslassen"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.55))
                            .frame(height: 14)
                    }
                    OrgMiniRecorder(
                        time: time,
                        level: pressed ? 0.9 : 0,
                        text: pressed ? orgTyped(sentence, progress: live) : "",
                        placeholder: pressed ? "Ich höre zu …" : (pasted ? "Eingefügt" : "Bereit"))
                        .frame(width: 300)
                        .opacity(pressed || (local > 3.4 && local < 3.9) ? 1 : 0.35)
                }
                OrgDemoTextField(
                    text: pasted ? sentence : "",
                    caretVisible: Int(time * 2) % 2 == 0)
                    .frame(width: 400)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(OrgGuidanceStyle.diagonalGradient, lineWidth: 1.5)
                            .opacity(pasted ? 1 - ramp(local, 3.7, 5.0) : 0))
            }
        }
    }
}

// MARK: - Double tap: continuous recording

struct OrgDoubleTapAnimation: View {
    let keyName: String
    private let sentence = "Zusammenfassung vom Projekt: Der Termin hält, das Budget passt und wir starten im März."

    var body: some View {
        OrgLoop(period: 8) { local, time in
            let firstTap = local > 0.4 && local < 0.58
            let secondTap = local > 0.75 && local < 0.93
            let recording = local > 0.95 && local < 5.2
            let paused = local > 2.8 && local < 3.6
            let enterPressed = local > 5.0 && local < 5.35
            let pasted = local >= 5.4
            let live = ramp(local, 1.2, 2.8) * 0.55 + ramp(local, 3.6, 5.0) * 0.45
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    VStack(spacing: 6) {
                        HStack(spacing: 10) {
                            OrgKeycap(
                                label: keyName, symbol: keyName == "fn" ? "globe" : nil,
                                pressed: firstTap || secondTap)
                            OrgKeycap(label: "Enter", symbol: "return", pressed: enterPressed, width: 78)
                                .opacity(local > 4.4 ? 1 : 0.35)
                        }
                        Text(caption(local: local))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.55))
                            .frame(height: 14)
                    }
                    OrgMiniRecorder(
                        time: time,
                        level: recording ? 0.85 : 0,
                        text: recording ? orgTyped(sentence, progress: live) : "",
                        modeSymbol: recording ? (paused ? "pause.circle" : "infinity") : "mic.fill",
                        placeholder: paused ? "Pausiert" : (pasted ? "Eingefügt" : "Bereit"),
                        paused: paused)
                        .frame(width: 280)
                        .opacity(recording || (local > 5.2 && local < 5.7) ? 1 : 0.35)
                }
                OrgDemoTextField(
                    text: pasted ? sentence : "", caretVisible: Int(time * 2) % 2 == 0, appIcon: "doc.text.fill")
                    .frame(width: 440)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(OrgGuidanceStyle.diagonalGradient, lineWidth: 1.5)
                            .opacity(pasted ? 1 - ramp(local, 5.5, 7.0) : 0))
            }
        }
    }

    private func caption(local: Double) -> String {
        switch local {
        case ..<0.4: return ""
        case ..<1.0: return "zweimal kurz tippen"
        case 2.8..<3.6: return "Pause"
        case ..<4.4: return "loslassen und sprechen"
        case ..<5.4: return "Enter beendet"
        default: return "eingefügt"
        }
    }
}

// MARK: - Spoken commands

struct OrgVoiceCommandAnimation: View {
    private struct Step {
        let spoken: String
        let before: String
        let after: String
    }

    private let steps = [
        Step(spoken: "neuer Absatz", before: "Hallo zusammen,", after: "Hallo zusammen,\n\n"),
        Step(spoken: "Fragezeichen", before: "Passt euch zehn Uhr", after: "Passt euch zehn Uhr?"),
        Step(spoken: "Smiley Daumen hoch", before: "Super, danke", after: "Super, danke 👍"),
    ]

    var body: some View {
        OrgLoop(period: 9) { local, time in
            let index = min(steps.count - 1, Int(local / 3))
            let stepTime = local - Double(index) * 3
            let step = steps[index]
            let spoken = stepTime > 0.3 && stepTime < 1.4
            let done = stepTime >= 1.5
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(OrgGuidanceStyle.diagonalGradient)
                    Text("„\(step.spoken)“")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                .overlay(Capsule().strokeBorder(OrgGuidanceStyle.diagonalGradient, lineWidth: 1).opacity(spoken ? 1 : 0.2))
                .scaleEffect(spoken ? 1.04 : 1)
                .opacity(stepTime < 0.2 || stepTime > 2.8 ? 0.4 : 1)

                OrgDemoTextField(
                    text: (done ? step.after : step.before).replacingOccurrences(of: "\n\n", with: " ¶ "),
                    caretVisible: Int(time * 2) % 2 == 0,
                    appIcon: "bubble.left.fill")
                    .frame(width: 360)
            }
        }
    }
}

// MARK: - Menu bar: paste the last dictation again

struct OrgMenuBarAnimation: View {
    var body: some View {
        OrgLoop(period: 5) { local, _ in
            let open = local > 0.6 && local < 4.2
            let highlight = local > 1.6 && local < 4.2
            let clicked = local > 3.4 && local < 3.7
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 14) {
                    Image(systemName: "wifi")
                    Image(systemName: "battery.75")
                    Image(systemName: "waveform")
                        .padding(4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(open ? 0.2 : 0)))
                    Text("Mo. 09:41")
                }
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.85))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .frame(width: 340, alignment: .trailing)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 2) {
                    menuItem("Sprache: Deutsch", highlighted: false)
                    Divider().background(Color.white.opacity(0.1))
                    menuItem("Letztes Diktat erneut einfügen", highlighted: highlight, clicked: clicked)
                    menuItem("Verlauf", highlighted: false)
                    menuItem("Einstellungen …", highlighted: false)
                }
                .padding(5)
                .frame(width: 250)
                .background(OrgGlassBackground(cornerRadius: 9, tintOpacity: 0.85).shadow(radius: 0))
                .opacity(open ? 1 : 0)
                .offset(y: open ? 0 : -6)
                .padding(.trailing, 60)
            }
            .animation(.easeOut(duration: 0.18), value: open)
        }
    }

    private func menuItem(_ title: String, highlighted: Bool, clicked: Bool = false) -> some View {
        Text(title)
            .font(.system(size: 12.5))
            .foregroundColor(.white.opacity(0.9))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(highlighted ? OrgGuidanceStyle.blue.opacity(clicked ? 0.5 : 0.85) : Color.clear))
    }
}

// MARK: - Esc cancels

struct OrgEscAnimation: View {
    var body: some View {
        OrgLoop(period: 4) { local, time in
            let pressed = local > 1.6 && local < 1.9
            let gone = local >= 1.9
            HStack(spacing: 16) {
                OrgKeycap(label: "esc", pressed: pressed, width: 56, height: 46)
                OrgMiniRecorder(time: time, level: gone ? 0 : 0.8, text: gone ? "" : "Äh, nein, doch nicht …")
                    .frame(width: 240)
                    .opacity(gone ? 1 - ramp(local, 1.9, 2.2) : 1)
                    .scaleEffect(gone ? 1 - 0.06 * ramp(local, 1.9, 2.2) : 1)
            }
        }
    }
}
