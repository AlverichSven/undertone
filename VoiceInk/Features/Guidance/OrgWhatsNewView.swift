import SwiftUI

/// "Neu in dieser Version": shown once after an update, two or three points with a small
/// animation each. Maintain `releases` with every release (newest first); a version without an
/// entry shows nothing.
enum OrgWhatsNew {
    struct Item: Identifiable {
        enum Animation {
            case doubleTap, hold, waveform, voiceCommands, menuBar, tips, tour
        }

        let id = UUID()
        let title: String
        let text: String
        let animation: Animation
    }

    struct Release {
        let version: String
        let items: [Item]
    }

    static let releases: [Release] = [
        Release(
            version: "1.4.1",
            items: [
                Item(
                    title: "Ruhigere Aufnahmeleiste",
                    text: "Die Leiste startet mit zwei Dritteln der Breite und wächst dann aus der Mitte. Die Wellenform läuft dabei ohne Unterbrechung weiter.",
                    animation: .waveform),
            ]),
        Release(
            version: "1.4.0",
            items: [
                Item(
                    title: "Leiste wächst mit",
                    text: "Die Aufnahmeleiste startet schmal und öffnet sich beim Sprechen von der Mitte aus bis zur vollen Breite.",
                    animation: .waveform),
                Item(
                    title: "Mehrere Firmenwörterbücher",
                    text: "Undertone lädt alle Firmenwörterbücher, die Sie einzeln ein- und ausschalten, importieren und exportieren können. Jedes Wort steht nur einmal drin.",
                    animation: .voiceCommands),
            ]),
        Release(
            version: "1.3.0",
            items: [
                Item(
                    title: "Neue Einführung",
                    text: "In zwei Minuten zeigt Undertone, wie Diktieren am schnellsten geht, mit kleinen Übungen zum Mitmachen. Jederzeit wieder über die Menüleiste.",
                    animation: .tour),
                Item(
                    title: "Tipps im richtigen Moment",
                    text: "Halten Sie die Taste lange gedrückt, zeigt Undertone, wie es mit der Daueraufnahme bequemer geht. Höchstens ein Tipp am Tag, abschaltbar.",
                    animation: .tips),
                Item(
                    title: "Ihre Aufnahmeleiste",
                    text: "Die Leiste passt sich der Bildschirmbreite an, lässt sich verschieben und in der Breite ziehen und ist leicht durchsichtig. Einstellbar unter Einstellungen.",
                    animation: .waveform),
            ]),
        Release(
            version: "1.2.0",
            items: [
                Item(
                    title: "Daueraufnahme",
                    text: "Diktiertaste zweimal kurz tippen: Undertone hört zu, bis Sie Enter oder die Taste drücken. Mit Pause halten Sie zwischendurch an.",
                    animation: .doubleTap),
                Item(
                    title: "Durchlaufende Wellenform",
                    text: "Die Wellenform läuft jetzt als Band von rechts nach links durch.",
                    animation: .waveform),
            ]),
    ]

    static func release(for version: String) -> Release? {
        releases.first { $0.version == version }
    }
}

struct OrgWhatsNewView: View {
    let release: OrgWhatsNew.Release
    let onShowTour: () -> Void
    let onClose: () -> Void

    @State private var selection = 0
    @State private var appeared = false

    private var item: OrgWhatsNew.Item { release.items[selection] }

    var body: some View {
        ZStack {
            OrgGlassBackground(cornerRadius: 0, tintOpacity: 0.86).ignoresSafeArea()
            RadialGradient(
                colors: [OrgGuidanceStyle.violet.opacity(0.22), .clear],
                center: .top, startRadius: 10, endRadius: 380
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 4) {
                    Text("Neu in Undertone \(release.version)")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Das hat sich geändert")
                        .font(.system(size: 12.5))
                        .foregroundColor(.white.opacity(0.55))
                }
                .padding(.top, 36)

                animationStage
                    .frame(height: 170)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.black.opacity(0.25))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                    )
                    .padding(.horizontal, 28)
                    .padding(.top, 20)

                VStack(spacing: 6) {
                    ForEach(Array(release.items.enumerated()), id: \.element.id) { index, entry in
                        itemRow(entry, index: index)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 16)

                Spacer(minLength: 8)

                HStack {
                    Button("Einführung ansehen", action: onShowTour)
                        .buttonStyle(OrgSecondaryButtonStyle())
                    Spacer()
                    Button("Los geht's", action: onClose)
                        .buttonStyle(OrgPrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 22)
            }
        }
        .onAppear { appeared = true }
        .task {
            // Walk through the points by themselves; a click picks one.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                withAnimation(.easeInOut(duration: 0.35)) {
                    selection = (selection + 1) % release.items.count
                }
            }
        }
    }

    private func itemRow(_ entry: OrgWhatsNew.Item, index: Int) -> some View {
        let isSelected = index == selection
        return Button {
            withAnimation(.easeInOut(duration: 0.3)) { selection = index }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Circle()
                    .fill(isSelected ? AnyShapeStyle(OrgGuidanceStyle.diagonalGradient) : AnyShapeStyle(Color.white.opacity(0.2)))
                    .frame(width: 8, height: 8)
                    .padding(.top, 5)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(.white.opacity(isSelected ? 1 : 0.75))
                    Text(entry.text)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(isSelected ? 0.7 : 0.45))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(isSelected ? 0.07 : 0)))
            .contentShape(Rectangle())
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 8)
            .animation(.spring(response: 0.5, dampingFraction: 0.85).delay(0.1 + Double(index) * 0.08), value: appeared)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var animationStage: some View {
        let keyName = OrgGuidance.recordingKeyName
        Group {
            switch item.animation {
            case .doubleTap: OrgDoubleTapAnimation(keyName: keyName).scaleEffect(0.78)
            case .hold: OrgHoldAnimation(keyName: keyName).scaleEffect(0.8)
            case .waveform: OrgWaveformShowcase()
            case .voiceCommands: OrgVoiceCommandAnimation().scaleEffect(0.9)
            case .menuBar: OrgMenuBarAnimation()
            case .tips: OrgTipShowcase()
            case .tour: OrgWelcomeAnimation().scaleEffect(0.85)
            }
        }
        .id(selection)
        .transition(.opacity)
    }
}

/// The running waveform in a mini recorder.
private struct OrgWaveformShowcase: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            OrgMiniRecorder(time: time, level: 0.95, text: "Ich höre zu …")
                .frame(width: 400)
        }
    }
}

/// A tip card sliding in above a mini recorder.
private struct OrgTipShowcase: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let local = time.truncatingRemainder(dividingBy: 5)
            let visible = local > 1.0 && local < 4.4
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    OrgPulsingSymbol(systemName: "infinity", size: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tipp für längere Texte")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Zweimal tippen, dann müssen Sie die Taste nicht halten.")
                            .font(.system(size: 10.5))
                            .foregroundColor(.white.opacity(0.7))
                    }
                    Spacer(minLength: 0)
                }
                .foregroundColor(.white)
                .padding(10)
                .frame(width: 330)
                .background(OrgGlassBackground(cornerRadius: 10, tintOpacity: 0.8).shadow(radius: 0))
                .opacity(visible ? 1 : 0)
                .offset(y: visible ? 0 : 10)
                .animation(.spring(response: 0.45, dampingFraction: 0.8), value: visible)

                OrgMiniRecorder(time: time, level: 0.85, text: "… und dann sollten wir noch über das Angebot sprechen")
                    .frame(width: 400)
            }
        }
    }
}
