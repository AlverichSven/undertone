import AppKit
import SwiftUI

/// Recorder panel of the organisation build (Undertone).
///
/// Wide, dark glass panel: live text on top (larger type, grows up to about five lines),
/// a darker bar below with mode label, a gradient waveform across the full width and Stop / Cancel hints.
/// Only used when `OrgEdition.isEnabled`; the upstream mini recorder stays unchanged.
struct OrgRecorderView: View {
    let recordingState: RecordingState
    let partialTranscript: String
    let showLiveTranscript: Bool
    let audioMeterProvider: () -> AudioMeter
    let onStop: () -> Void
    let onCancel: () -> Void
    @ObservedObject var continuous = OrgContinuousRecording.shared

    @AppStorage(OrgRecorderLayout.transparencyKey) private var transparency = OrgRecorderLayout.defaultTransparency
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Current panel width on the main screen (remembered or automatic), for views placed above it.
    static var panelWidth: CGFloat {
        OrgRecorderLayout.panelWidth(forVisibleWidth: NSScreen.main?.visibleFrame.width ?? 1512)
    }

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
        // The host window is sized to the screen (see `OrgRecorderLayout`); the panel fills it
        // minus room for the shadow.
        .frame(maxWidth: .infinity)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.05, green: 0.05, blue: 0.09).opacity(0.72)
            }
            .opacity(1 - effectiveTransparency)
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
        .overlay(alignment: .leading) { OrgPanelResizeHandle(edge: .leading) }
        .overlay(alignment: .trailing) { OrgPanelResizeHandle(edge: .trailing) }
        .shadow(color: .black.opacity(0.4), radius: 22, y: 10)
        .padding(.horizontal, OrgRecorderLayout.horizontalMargin)
        .padding(.bottom, 6)
        .environment(\.colorScheme, .dark)
    }

    /// With "Reduce transparency" switched on in macOS, the panel stays fully opaque.
    private var effectiveTransparency: Double {
        reduceTransparency ? 0 : OrgRecorderLayout.clampedTransparency(transparency)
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

            // The waveform fills all space between the buttons, so it sits flush with them.
            statusIndicator
                .frame(maxWidth: .infinity)
                .frame(height: 38)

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
            OrgStaticWaveView(color: .white)
                .opacity(0.5)
        case .recording:
            OrgWaveformView(
                audioMeterProvider: audioMeterProvider,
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
            OrgStaticWaveView(color: .white)
        }
    }
}

/// Size, position and transparency of the Undertone recorder panel.
///
/// By default the panel is centered and takes `widthFraction` of the usable screen width.
/// Once the user drags it sideways or pulls an edge, its horizontal position (as a share of
/// the screen width) and its width are remembered and used for the next dictations.
enum OrgRecorderLayout {
    /// Share of the usable screen width the panel takes by default, within `minWidth`...`maxWidth`.
    static let widthFraction: CGFloat = 0.4
    static let minWidth: CGFloat = 520
    static let maxWidth: CGFloat = 860
    /// Narrowest width the user can pull the panel to.
    static let minUserWidth: CGFloat = 380
    /// Room on each side of the panel inside its window, for the shadow.
    static let horizontalMargin: CGFloat = 40
    static let windowHeight: CGFloat = 460

    static let transparencyKey = "OrgRecorderTransparency"
    static let defaultTransparency: Double = 0.2
    static let maxTransparency: Double = 0.6

    /// Panel width chosen by the user; 0 or missing means automatic.
    static let userWidthKey = "OrgRecorderPanelWidth"
    /// Horizontal center of the panel as a share of the usable screen width; missing means centered.
    static let centerFractionKey = "OrgRecorderCenterFraction"

    static var hasCustomPlacement: Bool {
        UserDefaults.standard.double(forKey: userWidthKey) > 0
            || UserDefaults.standard.object(forKey: centerFractionKey) != nil
    }

    static func resetPlacement() {
        UserDefaults.standard.removeObject(forKey: userWidthKey)
        UserDefaults.standard.removeObject(forKey: centerFractionKey)
    }

    static func automaticPanelWidth(forVisibleWidth visibleWidth: CGFloat) -> CGFloat {
        min(max(visibleWidth * widthFraction, minWidth), maxWidth)
    }

    /// Widest panel that still fits the screen with its shadow margins.
    static func largestPanelWidth(forVisibleWidth visibleWidth: CGFloat) -> CGFloat {
        max(minUserWidth, visibleWidth - 2 * horizontalMargin)
    }

    static func panelWidth(forVisibleWidth visibleWidth: CGFloat) -> CGFloat {
        let stored = CGFloat(UserDefaults.standard.double(forKey: userWidthKey))
        guard stored > 0 else { return automaticPanelWidth(forVisibleWidth: visibleWidth) }
        return min(max(stored, minUserWidth), largestPanelWidth(forVisibleWidth: visibleWidth))
    }

    /// Frame of the recorder window on `screen`: remembered width and horizontal position,
    /// always kept fully on screen and anchored to the bottom.
    static func windowFrame(on screen: NSScreen, bottomPadding: CGFloat) -> NSRect {
        let visible = screen.visibleFrame
        let width = panelWidth(forVisibleWidth: visible.width) + 2 * horizontalMargin
        var centerX = visible.midX
        if UserDefaults.standard.object(forKey: centerFractionKey) != nil {
            centerX = visible.minX + visible.width * CGFloat(UserDefaults.standard.double(forKey: centerFractionKey))
        }
        let x = min(max(centerX - width / 2, visible.minX), visible.maxX - width)
        return NSRect(x: x, y: visible.minY + bottomPadding, width: width, height: windowHeight)
    }

    /// Remembers where the window now sits horizontally (after the user moved it).
    static func rememberPosition(of frame: NSRect, on screen: NSScreen) {
        let visible = screen.visibleFrame
        guard visible.width > 0 else { return }
        let fraction = (frame.midX - visible.minX) / visible.width
        UserDefaults.standard.set(Double(min(max(fraction, 0), 1)), forKey: centerFractionKey)
    }

    static func rememberPanelWidth(_ width: CGFloat) {
        UserDefaults.standard.set(Double(width), forKey: userWidthKey)
    }

    static func clampedTransparency(_ value: Double) -> Double {
        min(max(value, 0), maxTransparency)
    }
}

/// Invisible strip on the left or right edge of the panel; dragging it changes the panel width.
/// The opposite edge stays where it is.
private struct OrgPanelResizeHandle: View {
    enum Edge { case leading, trailing }
    let edge: Edge

    @State private var startFrame: NSRect?
    @State private var startMouseX: CGFloat = 0
    @State private var window: NSWindow?

    var body: some View {
        Color.clear
            .frame(width: 10)
            .contentShape(Rectangle())
            .background(OrgWindowReader(window: $window))
            .onHover { inside in
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { _ in resize() }
                    .onEnded { _ in finish() }
            )
            .help("Ziehen, um die Breite zu ändern")
    }

    private func resize() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let mouseX = NSEvent.mouseLocation.x
        if startFrame == nil {
            startFrame = window.frame
            startMouseX = mouseX
        }
        guard let startFrame else { return }
        let margin = OrgRecorderLayout.horizontalMargin
        let visible = screen.visibleFrame
        let delta = mouseX - startMouseX
        let startPanelWidth = startFrame.width - 2 * margin
        var frame = startFrame
        switch edge {
        case .trailing:
            let maxPanel = visible.maxX - startFrame.minX - 2 * margin
            let panel = min(max(startPanelWidth + delta, OrgRecorderLayout.minUserWidth), maxPanel)
            frame.size.width = panel + 2 * margin
        case .leading:
            let maxPanel = startFrame.maxX - visible.minX - 2 * margin
            let panel = min(max(startPanelWidth - delta, OrgRecorderLayout.minUserWidth), maxPanel)
            frame.size.width = panel + 2 * margin
            frame.origin.x = startFrame.maxX - frame.size.width
        }
        window.setFrame(frame, display: true)
    }

    private func finish() {
        if let window {
            OrgRecorderLayout.rememberPanelWidth(window.frame.width - 2 * OrgRecorderLayout.horizontalMargin)
            if let screen = window.screen {
                OrgRecorderLayout.rememberPosition(of: window.frame, on: screen)
            }
        }
        startFrame = nil
    }
}

/// Hands the hosting NSWindow to SwiftUI.
private struct OrgWindowReader: NSViewRepresentable {
    @Binding var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { window = view.window }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if window !== nsView.window {
            DispatchQueue.main.async { window = nsView.window }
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
