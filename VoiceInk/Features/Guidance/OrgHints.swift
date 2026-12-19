import SwiftUI

/// Small tips of the organisation build, shown in the moment a feature becomes useful:
/// above the recorder panel while recording, and once on the overview page.
///
/// Rules: every tip appears only a few times at most, at most one tip a day (the explanation of
/// the first continuous recording is exempt, it belongs to that moment), and the tips can be
/// switched off entirely from the tip itself.
@MainActor
final class OrgHintCenter: ObservableObject {
    static let shared = OrgHintCenter()

    enum Hint: String {
        /// Holding the key for a long time: suggest the continuous recording.
        case longHold
        /// First continuous recording: pause, Enter, Esc.
        case continuousControls
        /// Long dictation without paragraphs: suggest spoken commands.
        case paragraphs
        /// Overview: how to get a dictation back that did not arrive.
        case pasteLast

        var symbol: String {
            switch self {
            case .longHold: return "infinity"
            case .continuousControls: return "pause.circle"
            case .paragraphs: return "text.append"
            case .pasteLast: return "arrow.uturn.backward.circle"
            }
        }

        var title: String {
            switch self {
            case .longHold: return "Tipp für längere Texte"
            case .continuousControls: return "Daueraufnahme läuft"
            case .paragraphs: return "Absätze per Sprache"
            case .pasteLast: return "Text nicht angekommen?"
            }
        }

        var message: String {
            let key = OrgGuidance.recordingKeyName
            switch self {
            case .longHold:
                return "Tippen Sie die \(key)-Taste nächstes Mal zweimal kurz. Dann hört Undertone zu, ohne dass Sie die Taste halten müssen. Enter beendet und fügt ein."
            case .continuousControls:
                return "Sie können die Taste loslassen. Pause hält an, Enter oder \(key) beendet und fügt den Text ein, Esc bricht ab."
            case .paragraphs:
                return "Sagen Sie einfach „neuer Absatz“ oder „neue Zeile“. Auch „Fragezeichen“, „Doppelpunkt“ und „Smiley Daumen hoch“ funktionieren."
            case .pasteLast:
                return "Klicken Sie auf das Undertone-Symbol in der Menüleiste und wählen Sie „Letztes Diktat erneut einfügen“. Oder klicken Sie hier unten auf die Aufnahme, dann ist der Text kopiert."
            }
        }

        /// How often the tip may appear in total.
        var maximumCount: Int {
            switch self {
            case .longHold: return 3
            case .continuousControls: return 2
            case .paragraphs, .pasteLast: return 1
            }
        }
    }

    /// Tip shown above the recorder panel right now.
    @Published private(set) var current: Hint?

    /// Seconds a single hold must last before the continuous recording is suggested.
    static let longHoldSeconds: UInt64 = 12

    private var isRecording = false
    private var longHoldTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    private init() {}

    var hintsDisabled: Bool {
        get { defaults.bool(forKey: OrgGuidance.Keys.hintsDisabled) }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: OrgGuidance.Keys.hintsDisabled)
            if newValue { current = nil }
        }
    }

    // MARK: - Recorder

    func recordingStateChanged(_ state: RecordingState) {
        guard OrgEdition.isEnabled else { return }
        let recording = state == .recording
        guard recording != isRecording else { return }
        isRecording = recording

        guard recording else {
            longHoldTask?.cancel()
            longHoldTask = nil
            withAnimation(.easeOut(duration: 0.2)) { current = nil }
            return
        }

        if defaults.bool(forKey: OrgGuidance.Keys.paragraphHintPending), canShow(.paragraphs) {
            defaults.set(false, forKey: OrgGuidance.Keys.paragraphHintPending)
            show(.paragraphs)
            return
        }

        if !OrgGuidance.shared.hasUsedContinuous, canShow(.longHold) {
            longHoldTask?.cancel()
            longHoldTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: Self.longHoldSeconds * 1_000_000_000)
                guard let self, !Task.isCancelled, self.isRecording,
                    !OrgContinuousRecording.shared.isActive, self.current == nil
                else { return }
                self.show(.longHold)
            }
        }
    }

    func continuousRecordingStarted() {
        longHoldTask?.cancel()
        longHoldTask = nil
        if current == .longHold || current == .paragraphs {
            current = nil
        }
        if canShow(.continuousControls, ignoringDailyLimit: true) {
            show(.continuousControls)
        }
    }

    func dismissCurrent() {
        withAnimation(.easeOut(duration: 0.2)) { current = nil }
    }

    // MARK: - Overview tip

    /// The overview shows the "paste last dictation" tip when the window is opened shortly after
    /// a dictation (often because the text did not arrive), or after a few dictations anyway.
    var shouldShowPasteLastTip: Bool {
        guard OrgEdition.isEnabled, canShow(.pasteLast, ignoringDailyLimit: true) else { return false }
        let guidance = OrgGuidance.shared
        if let last = guidance.lastCompletedDictation, Date().timeIntervalSince(last.date) < 180 {
            return true
        }
        return guidance.completedDictations >= 10
    }

    func markShown(_ hint: Hint) {
        var counts = shownCounts
        counts[hint.rawValue, default: 0] += 1
        defaults.set(counts, forKey: OrgGuidance.Keys.hintsShown)
        defaults.set(Date(), forKey: OrgGuidance.Keys.hintLastShownAt)
    }

    func wasShown(_ hint: Hint) -> Bool {
        (shownCounts[hint.rawValue] ?? 0) > 0
    }

    // MARK: - Rules

    private var shownCounts: [String: Int] {
        defaults.dictionary(forKey: OrgGuidance.Keys.hintsShown) as? [String: Int] ?? [:]
    }

    private func canShow(_ hint: Hint, ignoringDailyLimit: Bool = false) -> Bool {
        guard !hintsDisabled else { return false }
        guard (shownCounts[hint.rawValue] ?? 0) < hint.maximumCount else { return false }
        if ignoringDailyLimit { return true }
        if let last = defaults.object(forKey: OrgGuidance.Keys.hintLastShownAt) as? Date,
            Date().timeIntervalSince(last) < 20 * 60 * 60
        {
            return false
        }
        return true
    }

    private func show(_ hint: Hint) {
        markShown(hint)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) { current = hint }
    }
}

// MARK: - Views

/// Tip above the recorder panel. Observes the recording state, so the hint logic sees every change.
struct OrgRecorderHintHost: View {
    let recordingState: RecordingState
    @ObservedObject private var hints = OrgHintCenter.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            if let hint = hints.current {
                OrgHintCard(hint: hint) {
                    hints.dismissCurrent()
                } onDisable: {
                    hints.hintsDisabled = true
                }
                .frame(width: OrgRecorderView.panelWidth - 120)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { hints.recordingStateChanged(recordingState) }
        .onChange(of: recordingState) { _, newState in
            hints.recordingStateChanged(newState)
        }
    }
}

/// Glass card in the style of the recorder panel: animated symbol, title, text, close button.
struct OrgHintCard: View {
    let hint: OrgHintCenter.Hint
    let onClose: () -> Void
    var onDisable: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            OrgPulsingSymbol(systemName: hint.symbol)
            VStack(alignment: .leading, spacing: 4) {
                Text(hint.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Text(hint.message)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
                if let onDisable {
                    Button("Keine Tipps mehr zeigen", action: onDisable)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(.white.opacity(0.4))
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white.opacity(0.7))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .help("Tipp schließen")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(OrgGlassBackground(cornerRadius: 14))
        .environment(\.colorScheme, .dark)
    }
}

/// "Paste last dictation" tip at the top of the overview, at most once.
struct OrgHomeTipCard: View {
    @State private var isVisible = false
    @State private var checked = false

    var body: some View {
        VStack(spacing: 0) {
            if isVisible {
                OrgHintCard(hint: .pasteLast) {
                    withAnimation(.easeOut(duration: 0.2)) { isVisible = false }
                }
                .padding(.bottom, 26)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            guard !checked else { return }
            checked = true
            if OrgHintCenter.shared.shouldShowPasteLastTip {
                OrgHintCenter.shared.markShown(.pasteLast)
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85).delay(0.3)) { isVisible = true }
            }
        }
    }
}
