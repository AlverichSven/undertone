import AppKit
import SwiftUI

/// Menu bar window of the organisation build (Undertone), in the style of the recorder bar:
/// dark glass, status with a gently moving gradient waveform, microphone and language as quick
/// choices, the everyday actions with their shortcuts, and version / updates / quit at the bottom.
struct OrgMenuBarView: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject var engine: VoiceInkEngine
    @EnvironmentObject var recorderUIManager: RecorderUIManager
    @EnvironmentObject var transcriptionModelManager: TranscriptionModelManager
    @EnvironmentObject var menuBarManager: MenuBarManager
    @EnvironmentObject var mainWindowNavigation: MainWindowNavigation
    @EnvironmentObject var updaterViewModel: UpdaterViewModel
    @EnvironmentObject var enhancementService: AIEnhancementService
    @ObservedObject private var modeManager = ModeManager.shared
    @ObservedObject private var audioDeviceManager = AudioDeviceManager.shared
    @AppStorage(OnboardingSettings.completedV2Key) private var hasCompletedOnboardingV2 = false

    @State private var hostWindow: NSWindow?

    static let width: CGFloat = 340

    var body: some View {
        VStack(spacing: 0) {
            header

            if hasCompletedOnboardingV2 {
                quickChoices
                separator
                actions
            } else {
                separator
                OrgMenuRow(icon: "sparkles", title: "Einrichtung abschließen") {
                    closeThen { showMainWindow() }
                }
                .padding(.vertical, 6)
            }

            footer
        }
        .frame(width: Self.width)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.05, green: 0.05, blue: 0.09).opacity(0.72)
            }
        )
        .background(OrgWindowReader(window: $hostWindow))
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Header

    private var isRecording: Bool {
        engine.recordingState == .recording || engine.recordingState == .starting
    }

    private var statusTitle: String {
        switch engine.recordingState {
        case .idle: return "Bereit zum Diktieren"
        case .starting: return "Einen Moment …"
        case .recording: return "Ich höre zu …"
        case .transcribing, .busy: return "Wird verarbeitet …"
        case .enhancing: return "Wird überarbeitet …"
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    closeThen { recorderUIManager.handleToggleRecorderPanelNotification() }
                } label: {
                    OrgRecordButtonFace(isRecording: isRecording)
                }
                .buttonStyle(.plain)
                .help(isRecording ? "Aufnahme beenden" : "Aufnahme starten")
                .disabled(!hasCompletedOnboardingV2)

                VStack(alignment: .leading, spacing: 3) {
                    Text(statusTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                    Text("Aufnahme-Taste halten zum Diktieren, zweimal tippen für Daueraufnahme")
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            OrgIdleWaveView(isActive: isRecording)
                .frame(height: 30)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    // MARK: - Quick choices

    private var currentLanguage: String {
        modeManager.getConfiguration(with: OrgEdition.dictationModeID)?.selectedLanguage
            ?? OrgEdition.defaultLanguage
    }

    private var currentDeviceName: String {
        let id = audioDeviceManager.getCurrentDevice()
        guard id != 0 else { return "Kein Mikrofon" }
        return audioDeviceManager.getDeviceName(deviceID: id) ?? "Mikrofon"
    }

    private var quickChoices: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(audioDeviceManager.availableDevices, id: \.id) { device in
                    Button {
                        audioDeviceManager.selectDeviceAndSwitchToCustomMode(id: device.id)
                    } label: {
                        let isActive = audioDeviceManager.getCurrentDevice() == device.id
                        Text(isActive ? "\(device.name)  ✓" : device.name)
                    }
                }
                if audioDeviceManager.availableDevices.isEmpty {
                    Text("Kein Mikrofon gefunden")
                }
            } label: {
                OrgChipFace(caption: "Mikrofon", value: currentDeviceName)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)

            Menu {
                ForEach(OrgEdition.dictationLanguageOptions(), id: \.code) { option in
                    Button {
                        OrgEdition.setDictationLanguage(option.code)
                    } label: {
                        Text(option.code == currentLanguage ? "\(option.name)  ✓" : option.name)
                    }
                }
            } label: {
                OrgChipFace(caption: "Sprache", value: OrgEdition.dictationLanguageName(currentLanguage))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }

    // MARK: - Actions

    private func shortcutText(_ action: ShortcutAction) -> String? {
        ShortcutStore.shortcut(for: action)?.displayString
    }

    private var actions: some View {
        VStack(spacing: 2) {
            OrgMenuRow(
                icon: "arrow.uturn.left",
                title: "Letztes Diktat erneut einfügen",
                shortcut: shortcutText(.pasteLastTranscription)
            ) {
                closeThen(returningFocus: true) {
                    LastTranscriptionService.pasteLastTranscription(from: engine.modelContext)
                }
            }

            OrgMenuRow(icon: "doc.on.doc", title: "Letztes Diktat kopieren", shortcut: "⇧⌘C") {
                closeThen { LastTranscriptionService.copyLastTranscription(from: engine.modelContext) }
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])

            OrgMenuRow(icon: "arrow.clockwise", title: "Letztes Diktat neu erkennen") {
                closeThen {
                    LastTranscriptionService.retryLastTranscription(
                        from: engine.modelContext,
                        transcriptionModelManager: transcriptionModelManager,
                        serviceRegistry: engine.serviceRegistry,
                        enhancementService: enhancementService
                    )
                }
            }

            OrgMenuRow(icon: "clock.arrow.circlepath", title: "Verlauf", shortcut: "⇧⌘H") {
                closeThen { menuBarManager.openQuickHistory() }
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])

            separator.padding(.vertical, 4)

            OrgMenuRow(icon: "gearshape", title: "Einstellungen …", shortcut: "⌘,") {
                closeThen { showMainWindowAndNavigate(to: .settings) }
            }
            .keyboardShortcut(",", modifiers: .command)

            OrgMenuRow(icon: "macwindow", title: "Undertone öffnen") {
                closeThen { showMainWindowAndNavigate(to: .dashboard) }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Text("Undertone \(OrgEdition.versionDescription)")
                .foregroundColor(.white.opacity(0.45))
                .lineLimit(1)
                .truncationMode(.tail)
            OrgFooterButton(title: "Nach Updates suchen") {
                closeThen { updaterViewModel.checkForUpdates() }
            }
            .disabled(!updaterViewModel.canCheckForUpdates)
            Spacer(minLength: 4)
            OrgFooterButton(title: "Beenden") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.28))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
    }

    private var separator: some View {
        Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
    }

    // MARK: - Helpers

    /// Closes the menu bar window, then runs `action`. With `returningFocus` Undertone steps
    /// back so the app the user was typing in gets the paste.
    private func closeThen(returningFocus: Bool = false, _ action: @escaping () -> Void) {
        hostWindow?.orderOut(nil)
        if returningFocus, NSApp.isActive {
            let hasVisibleMainWindow = WindowManager.shared.currentMainWindow()?.isVisible ?? false
            if hasVisibleMainWindow {
                NSApp.deactivate()
            } else {
                NSApp.hide(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (returningFocus ? 0.2 : 0.05)) {
            action()
        }
    }

    private func showMainWindow() {
        let existingWindow = WindowManager.shared.currentMainWindow()
        menuBarManager.activateForPresentedWindow()

        if existingWindow == nil {
            WindowManager.shared.prepareForUserRequestedMainWindow()
            openWindow(id: AppWindowID.main)
        } else {
            openWindow(id: AppWindowID.main)
            WindowManager.shared.showMainWindow()
        }
    }

    private func showMainWindowAndNavigate(to destination: ViewType) {
        mainWindowNavigation.navigate(to: destination)
        showMainWindow()
    }
}

// MARK: - Pieces

/// Round gradient button face with a microphone; pulses softly while recording.
private struct OrgRecordButtonFace: View {
    let isRecording: Bool
    @State private var pulse = false
    @State private var isHovering = false

    var body: some View {
        ZStack {
            if isRecording {
                Circle()
                    .stroke(OrgAccent.gradient, lineWidth: 2)
                    .scaleEffect(pulse ? 1.35 : 1)
                    .opacity(pulse ? 0 : 0.8)
                    .animation(.easeOut(duration: 1.2).repeatForever(autoreverses: false), value: pulse)
            }
            Circle()
                .fill(OrgAccent.diagonalGradient)
                .shadow(color: OrgAccent.blue.opacity(isHovering ? 0.6 : 0.35), radius: isHovering ? 10 : 6)
            Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
        }
        .frame(width: 44, height: 44)
        .scaleEffect(isHovering ? 1.05 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isHovering)
        .onHover { isHovering = $0 }
        .onAppear { pulse = true }
        .onChange(of: isRecording) { _, _ in
            pulse = false
            DispatchQueue.main.async { pulse = true }
        }
    }
}

/// Decorative gradient waveform that breathes slowly while idle and livelier while recording.
/// Only animates while the menu bar window is open.
private struct OrgIdleWaveView: View {
    let isActive: Bool

    private static let colors: [(Double, Double, Double)] = [
        (0.43, 0.36, 1.0),
        (0.25, 0.67, 1.0),
        (0.16, 0.88, 0.82),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { graphics, size in
                let barWidth: CGFloat = 3
                let spacing: CGFloat = 2.5
                let step = barWidth + spacing
                let count = max(1, Int((size.width + spacing) / step))
                let speed = isActive ? 3.2 : 1.1
                let amplitude = isActive ? 1.0 : 0.45
                for index in 0..<count {
                    let x = Double(index)
                    let wave = abs(sin(x * 0.42 + time * speed) * cos(x * 0.13 - time * speed * 0.6))
                    let height = max(3, CGFloat(wave * amplitude) * size.height)
                    let rect = CGRect(
                        x: CGFloat(index) * step,
                        y: (size.height - height) / 2,
                        width: barWidth,
                        height: height
                    )
                    let t = count > 1 ? Double(index) / Double(count - 1) : 0
                    graphics.fill(
                        Path(roundedRect: rect, cornerRadius: barWidth / 2),
                        with: .color(Self.color(at: t).opacity(isActive ? 0.95 : 0.6))
                    )
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private static func color(at t: Double) -> Color {
        let scaled = min(max(t, 0), 1) * Double(colors.count - 1)
        let segment = min(Int(scaled), colors.count - 2)
        let f = scaled - Double(segment)
        let a = colors[segment], b = colors[segment + 1]
        return Color(red: a.0 + (b.0 - a.0) * f, green: a.1 + (b.1 - a.1) * f, blue: a.2 + (b.2 - a.2) * f)
    }
}

/// Glass chip with a small caption and the current value (microphone, language).
private struct OrgChipFace: View {
    let caption: String
    let value: String
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(caption.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(.white.opacity(0.45))
            HStack(spacing: 4) {
                Text(value)
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.white.opacity(0.45))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(isHovering ? 0.11 : 0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                )
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}

/// One action row with icon, title and shortcut hint; highlights on hover like a menu item.
private struct OrgMenuRow: View {
    let icon: String
    let title: String
    var shortcut: String? = nil
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isHovering ? AnyShapeStyle(OrgAccent.diagonalGradient) : AnyShapeStyle(Color.white.opacity(0.08)))
                    )
                Text(title)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.9))
                Spacer(minLength: 8)
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.4))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(isHovering ? 0.08 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
    }
}

private struct OrgFooterButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .foregroundColor(.white.opacity(isHovering ? 0.95 : 0.65))
                .underline(isHovering)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// Hands out the NSWindow that hosts the menu bar content, so actions can close it.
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
