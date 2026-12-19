import SwiftUI

/// Recorder panel of the organisation build (Undertone).
///
/// Wide, dark glass panel: live text on top (larger type, grows up to about five lines),
/// a darker bar below with mode label, a small gradient waveform and Stop / Cancel hints.
/// Only used when `OrgEdition.isEnabled`; the upstream mini recorder stays unchanged.
struct OrgRecorderView: View {
    let recordingState: RecordingState
    let partialTranscript: String
    let showLiveTranscript: Bool
    let audioMeterProvider: () -> AudioMeter
    let onStop: () -> Void
    let onCancel: () -> Void
    @ObservedObject var continuous = OrgContinuousRecording.shared

    static let panelWidth: CGFloat = 780
    /// About 300 pt wide waveform in the bottom bar.
    private static let waveBarCount = 64
    private let cornerRadius: CGFloat = 18
    private let barHeight: CGFloat = 54

    private var hasText: Bool {
        showLiveTranscript && !partialTranscript.isEmpty
            && (recordingState == .recording || recordingState == .transcribing)
    }

    private var placeholder: String {
        switch recordingState {
        case .starting:
            return "Einen Moment …"
        case .recording:
            return continuous.isPaused ? "Pausiert. Mit „Weiter“ geht es weiter." : "Ich höre zu …"
        case .enhancing:
            return "Wird überarbeitet …"
        case .transcribing, .busy:
            return "Wird verarbeitet …"
        case .idle:
            return "Bereit"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            textArea
            bottomBar
        }
        .frame(width: Self.panelWidth)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.05, green: 0.05, blue: 0.09).opacity(0.72)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.4), radius: 22, y: 10)
        .padding(.bottom, 6)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Text

    @ViewBuilder
    private var textArea: some View {
        if hasText {
            LiveTranscriptView(text: partialTranscript, revealsGradually: recordingState == .recording)
        } else {
            Text(placeholder)
                .font(.system(size: 15, weight: .light))
                .foregroundColor(.white.opacity(0.42))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
        }
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            Image(systemName: modeIcon)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.7))
                .frame(width: 22)
                .help(modeHelp)

            if showsPauseButton {
                OrgIconButton(
                    systemName: continuous.isPaused ? "play.fill" : "pause.fill",
                    help: continuous.isPaused ? "Weiter" : "Pause",
                    highlighted: continuous.isPaused,
                    action: { continuous.togglePause() }
                )
            }

            Spacer(minLength: 8)

            statusIndicator
                .frame(height: 38)

            Spacer(minLength: 8)

            OrgIconButton(systemName: "stop.fill", help: "Beenden und einfügen (Enter)", action: onStop)
                .disabled(recordingState != .recording)
                .opacity(recordingState == .recording ? 1 : 0.35)

            OrgIconButton(systemName: "xmark", help: "Abbrechen (esc)", action: onCancel)
        }
        .padding(.horizontal, 16)
        .frame(height: barHeight)
        .background(Color.black.opacity(0.28))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
    }

    private var isContinuousRecording: Bool {
        continuous.isActive && recordingState == .recording
    }

    private var showsPauseButton: Bool { isContinuousRecording }

    private var modeIcon: String {
        guard isContinuousRecording else { return "mic.fill" }
        return continuous.isPaused ? "pause.circle" : "infinity"
    }

    private var modeHelp: String {
        guard isContinuousRecording else { return "Diktat" }
        return continuous.isPaused ? "Daueraufnahme pausiert" : "Daueraufnahme"
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch recordingState {
        case .recording where continuous.isPaused:
            StaticVisualizer(barCount: Self.waveBarCount, barWidth: 3, barSpacing: 2.5, color: .white)
                .opacity(0.5)
        case .recording:
            OrgWaveformView(
                audioMeterProvider: audioMeterProvider,
                barCount: Self.waveBarCount,
                barWidth: 3,
                barSpacing: 2.5,
                maxHeight: 38
            )
        case .transcribing:
            ProcessingStatusDisplay(mode: .transcribing, color: .white)
        case .enhancing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Wird überarbeitet")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(.white.opacity(0.8))
            }
        default:
            StaticVisualizer(barCount: Self.waveBarCount, barWidth: 3, barSpacing: 2.5, color: .white)
        }
    }
}

/// Small round icon button of the bottom bar; the meaning is in the symbol, the tooltip names it.
private struct OrgIconButton: View {
    let systemName: String
    let help: String
    var highlighted = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.white.opacity(0.88))
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(Color.white.opacity(highlighted ? 0.26 : (isHovering ? 0.2 : 0.11)))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { isHovering = $0 }
    }
}
