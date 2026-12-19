import AppKit
import Combine
import SwiftUI
import os

/// Guidance of the organisation build (Undertone): the guided tour, the "Neu in dieser Version"
/// window after an update and the small tips shown in the moment a feature becomes useful.
///
/// Undertone only shows its strength when people use it the way it is meant (hold to dictate,
/// tap twice for long texts, spoken commands). This type decides when to show what; the views
/// live next to it in this folder. Everything is stored in UserDefaults.
@MainActor
final class OrgGuidance: ObservableObject {
    static let shared = OrgGuidance()

    /// Raise when the tour changes so much that everyone should see it again.
    nonisolated static let tourRevision = 1

    enum Keys {
        static let tourCompletedRevision = "orgGuidanceTourCompletedRevision"
        static let whatsNewLastSeenVersion = "orgGuidanceWhatsNewLastSeenVersion"
        static let hintsShown = "orgGuidanceHintsShown"
        static let hintLastShownAt = "orgGuidanceHintLastShownAt"
        static let hintsDisabled = "orgGuidanceHintsDisabled"
        static let usedContinuous = "orgGuidanceUsedContinuous"
        static let longHoldHintCount = "orgGuidanceLongHoldHintCount"
        static let paragraphHintPending = "orgGuidanceParagraphHintPending"
        static let completedDictations = "orgGuidanceCompletedDictations"
    }

    /// Counts continuous recordings started while the app runs (the tour's exercise watches it).
    @Published private(set) var continuousStartCount = 0
    /// Last finished dictation (text + time); the tour's exercises and the overview tip use it.
    @Published private(set) var lastCompletedDictation: (text: String, date: Date)?

    private var windowController: OrgGuidanceWindowController?
    private var didCheckLaunchGuidance = false
    private var observers: [NSObjectProtocol] = []
    private let defaults = UserDefaults.standard
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "OrgGuidance")

    private init() {}

    // MARK: - Start

    /// Starts listening to finished dictations. Called once at launch.
    func start() {
        guard OrgEdition.isEnabled, observers.isEmpty else { return }
        observers.append(
            NotificationCenter.default.addObserver(
                forName: .transcriptionCompleted, object: nil, queue: .main
            ) { [weak self] notification in
                guard let transcription = notification.object as? Transcription else { return }
                let text = (transcription.enhancedText ?? transcription.text)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                Task { @MainActor in self?.dictationCompleted(text: text) }
            })
    }

    /// Shows the tour (not seen yet) or the "Neu in dieser Version" window (after an update) once
    /// per launch. Safe to call several times.
    func presentLaunchGuidanceIfNeeded() {
        guard OrgEdition.isEnabled, !didCheckLaunchGuidance else { return }
        guard defaults.bool(forKey: OnboardingSettings.completedV2Key) else { return }
        didCheckLaunchGuidance = true
        start()

        let current = Self.currentVersion
        if defaults.integer(forKey: Keys.tourCompletedRevision) < Self.tourRevision {
            // The tour already shows everything; skip the release notes of this version.
            defaults.set(current, forKey: Keys.whatsNewLastSeenVersion)
            logger.notice("Presenting tour")
            showTour()
            return
        }
        let lastSeen = defaults.string(forKey: Keys.whatsNewLastSeenVersion)
        defaults.set(current, forKey: Keys.whatsNewLastSeenVersion)
        if lastSeen != current, let release = OrgWhatsNew.release(for: current) {
            logger.notice("Presenting what's new for \(current, privacy: .public)")
            showWhatsNew(release)
        }
    }

    nonisolated static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    // MARK: - Windows

    func showTour() {
        start()
        // Shown once, whether finished, skipped or closed; it stays available in the menu bar.
        defaults.set(Self.tourRevision, forKey: Keys.tourCompletedRevision)
        present(
            OrgTourView(onFinish: { [weak self] in self?.closeWindow() }),
            size: NSSize(width: 720, height: 560)
        )
    }

    /// Shows the notes of the current version, or the newest notes if this version has none.
    func showWhatsNew(_ release: OrgWhatsNew.Release? = nil) {
        guard let release = release ?? OrgWhatsNew.release(for: Self.currentVersion) ?? OrgWhatsNew.releases.first
        else { return }
        present(
            OrgWhatsNewView(
                release: release,
                onShowTour: { [weak self] in
                    self?.closeWindow()
                    self?.showTour()
                },
                onClose: { [weak self] in self?.closeWindow() }
            ),
            size: NSSize(width: 560, height: 520)
        )
    }

    private func present<Content: View>(_ view: Content, size: NSSize) {
        closeWindow()
        let controller = OrgGuidanceWindowController(rootView: view, size: size) { [weak self] in
            self?.windowController = nil
        }
        windowController = controller
        controller.show()
    }

    private func closeWindow() {
        windowController?.close()
        windowController = nil
    }

    // MARK: - Events

    /// The running recording became a continuous one.
    func continuousRecordingStarted() {
        guard OrgEdition.isEnabled else { return }
        continuousStartCount += 1
        defaults.set(true, forKey: Keys.usedContinuous)
        OrgHintCenter.shared.continuousRecordingStarted()
    }

    private func dictationCompleted(text: String) {
        guard !text.isEmpty else { return }
        lastCompletedDictation = (text, Date())
        defaults.set(defaults.integer(forKey: Keys.completedDictations) + 1, forKey: Keys.completedDictations)
        // Long text in one block: next time suggest spoken paragraphs.
        let commandsEnabled = defaults.object(forKey: OrgVoiceCommands.commandsEnabledKey) as? Bool ?? true
        if commandsEnabled, !text.contains("\n"), WordCounter.count(in: text) >= 60,
            !OrgHintCenter.shared.wasShown(.paragraphs)
        {
            defaults.set(true, forKey: Keys.paragraphHintPending)
        }
    }

    var completedDictations: Int { defaults.integer(forKey: Keys.completedDictations) }
    var hasUsedContinuous: Bool { defaults.bool(forKey: Keys.usedContinuous) }

    /// Display name of the recording key, e.g. "fn".
    nonisolated static var recordingKeyName: String {
        guard let shortcut = ShortcutStore.shortcut(for: .primaryRecording) else { return "fn" }
        let name = shortcut.displayString
            .replacingOccurrences(of: "Left ", with: "linke ")
            .replacingOccurrences(of: "Right ", with: "rechte ")
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name == "Fn" ? "fn" : name
    }
}

// MARK: - Window

/// Dark, title-less window for the tour and the release notes, centred on the active screen.
@MainActor
final class OrgGuidanceWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onClosed: () -> Void

    init<Content: View>(rootView: Content, size: NSSize, onClosed: @escaping () -> Void) {
        self.onClosed = onClosed
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.title = OrgEdition.appName
        window.delegate = self
        let hosting = NSHostingView(
            rootView: rootView
                .frame(width: size.width, height: size.height)
                .environment(\.colorScheme, .dark)
        )
        window.contentView = hosting
    }

    func show() {
        AppPresentationPolicy.activateForUserFacingWindow()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window.delegate = nil
        window.close()
        AppPresentationPolicy.restoreAccessoryIfNeededAfterUserFacingWindowClosed()
    }

    func windowWillClose(_ notification: Notification) {
        window.delegate = nil
        AppPresentationPolicy.restoreAccessoryIfNeededAfterUserFacingWindowClosed()
        onClosed()
    }
}
