import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Reduced settings of the organisation build ("Undertone"): shortcut, language, a few
/// everyday options and the license notice. Model, AI, cloud, updates, backup and diagnostics
/// are intentionally absent; the transcription model is set centrally by the administrator.
@MainActor
struct OrgSettingsView: View {
    @EnvironmentObject private var menuBarManager: MenuBarManager
    @EnvironmentObject private var updaterViewModel: UpdaterViewModel
    @EnvironmentObject private var recordingShortcutManager: RecordingShortcutManager
    @ObservedObject private var launchAtLoginManager = LaunchAtLoginManager.shared
    @ObservedObject private var mediaController = MediaController.shared
    @AppStorage(OrgVoiceCommands.commandsEnabledKey) private var voiceCommandsEnabled = true
    @AppStorage(OrgVoiceCommands.smileysEnabledKey) private var smileysEnabled = true
    @AppStorage(OrgFillerWords.enabledKey) private var fillerWordsEnabled = true
    @AppStorage(OrgCompanyDictionary.enabledKey) private var companyDictionaryEnabled = true
    @AppStorage(AudioDeviceManager.orgBluetoothProtectionKey) private var bluetoothProtectionEnabled = true
    @ObservedObject private var companyDictionary = OrgCompanyDictionary.shared
    @ObservedObject private var navigation = MainWindowNavigation.shared
    @ObservedObject private var modeManager = ModeManager.shared
    @AppStorage(RecorderDisplaySettingsKeys.showLiveTranscript) private var showLiveTranscript = true
    @AppStorage("restoreClipboardAfterPaste") private var restoreClipboardAfterPaste = true
    @AppStorage("clipboardRestoreDelay") private var clipboardRestoreDelay = 1.0
    @AppStorage(OrgContinuousRecording.rewriteEnabledKey) private var continuousRewriteEnabled = true
    @AppStorage(OrgRecorderLayout.transparencyKey) private var recorderTransparency = OrgRecorderLayout.defaultTransparency
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage(OrgRecorderLayout.userWidthKey) private var recorderUserWidth = 0.0
    @AppStorage(OrgRecorderLayout.centerFractionKey) private var recorderCenterFraction = -1.0
    @State private var cancelRecordingShortcutRecorderResetID = 0

    private static let defaultCancelRecordingShortcut = Shortcut.key(
        keyCode: UInt16(kVK_Escape),
        modifierFlags: []
    )

    private var configuredModel: (any TranscriptionModel)? {
        TranscriptionModelRegistry.models.first { $0.name == OrgEdition.configuredTranscriptionModelName }
    }

    /// Deutsch, Englisch, Automatisch (if the model can); a different language chosen in an
    /// earlier version stays visible until the user picks one of these.
    private var languageOptions: [(code: String, name: String)] {
        var options = OrgEdition.dictationLanguageOptions()
        let current = languageBinding.wrappedValue
        if !options.contains(where: { $0.code == current }) {
            options.append((current, OrgEdition.dictationLanguageName(current)))
        }
        return options
    }

    private var languageBinding: Binding<String> {
        Binding(
            get: {
                let stored = modeManager.getConfiguration(with: OrgEdition.dictationModeID)?.selectedLanguage
                    ?? OrgEdition.defaultLanguage
                guard let model = configuredModel else { return stored }
                return TranscriptionLanguageSupport.validLanguageOrFallback(stored, for: model)
            },
            set: { newValue in
                OrgEdition.updateDictationMode { $0.selectedLanguage = newValue }
            }
        )
    }

    enum Tab: String, CaseIterable {
        case dictation, text, companyDictionary, general, about

        var title: String {
            switch self {
            case .dictation: return "Diktat"
            case .text: return "Text"
            case .companyDictionary: return "Firmenwörterbücher"
            case .general: return "Allgemein"
            case .about: return "Über"
            }
        }

        var icon: String {
            switch self {
            case .dictation: return "waveform"
            case .text: return "text.alignleft"
            case .companyDictionary: return "building.2"
            case .general: return "slider.horizontal.3"
            case .about: return "info.circle"
            }
        }
    }

    @State private var selectedTab: Tab = .dictation

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            OrgTabBar(
                tabs: Tab.allCases.map { (value: $0, title: $0.title, icon: $0.icon) },
                selection: $selectedTab
            )
            .padding(.horizontal, 26)
            .padding(.top, 4)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedTab {
                    case .dictation: dictationTab
                    case .text: textTab
                    case .companyDictionary: companyDictionaryTab
                    case .general: generalTab
                    case .about: aboutTab
                    }
                }
                .id(selectedTab)
                .transition(.opacity.combined(with: .offset(y: 6)))
                .toggleStyle(OrgSwitchToggleStyle())
                .buttonStyle(OrgGlassButtonStyle())
                .tint(OrgAccent.blue)
                .padding(.horizontal, 26)
                .padding(.bottom, 28)
            }
        }
        .onChange(of: navigation.orgSettingsTabRequested, initial: true) { _, requested in
            guard let requested, let tab = Tab(rawValue: requested) else { return }
            selectedTab = tab
            navigation.orgSettingsTabRequested = nil
        }
    }

    // MARK: - Diktat

    @ViewBuilder
    private var dictationTab: some View {
        OrgSettingsCard(
            title: "Tastenkürzel",
            icon: "keyboard",
            footer: "Falls macOS beim Drücken der Globus-Taste Emojis oder das eigene Diktat öffnet: Systemeinstellungen > Tastatur > „Globus-Taste drücken für“ auf „Keine Aktion“ stellen."
        ) {
            OrgSettingsRow(
                title: "Aufnahme-Taste",
                detail: "Standard: fn-/Globus-Taste gedrückt halten, sprechen, loslassen."
            ) {
                HStack(spacing: 8) {
                    Picker("", selection: $recordingShortcutManager.primaryRecordingShortcutMode) {
                        ForEach(RecordingShortcutManager.Mode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()

                    ShortcutRecorder(action: .primaryRecording) {
                        recordingShortcutManager.primaryRecordingShortcut = .custom
                        recordingShortcutManager.updateShortcutStatus()
                    }
                    .controlSize(.small)
                }
            }

            OrgSettingsRow(title: "Letztes Diktat erneut einfügen") {
                ShortcutRecorder(action: .pasteLastTranscription) {
                    recordingShortcutManager.updateShortcutStatus()
                }
                .controlSize(.small)
            }

            OrgSettingsRow(title: "Aufnahme abbrechen") {
                HStack(spacing: 8) {
                    ShortcutRecorder(
                        action: .cancelRecorder,
                        defaultShortcut: Self.defaultCancelRecordingShortcut
                    )
                    .id(cancelRecordingShortcutRecorderResetID)
                    .controlSize(.small)

                    Button {
                        RecorderPanelShortcutManager.resetEscapeConfirmationHint()
                        ShortcutStore.setShortcut(nil, for: .cancelRecorder)
                        cancelRecordingShortcutRecorderResetID += 1
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.plain)
                    .help("Auf Standard zurücksetzen (zweimal Esc)")
                }
            }
        }

        OrgSettingsCard(title: "Diktat", icon: "waveform") {
            OrgSettingsRow(
                title: "Sprache",
                info: "Englisch: Sprachbefehle und Smileys sind dann aus. Automatisch: Das Modell erkennt die Sprache selbst. Die Sprache lässt sich auch im Menü der Menüleiste umschalten."
            ) {
                if languageOptions.count <= 4 {
                    OrgSegmentedPicker(
                        options: languageOptions.map { (value: $0.code, title: $0.name) },
                        selection: languageBinding
                    )
                } else {
                    Picker("", selection: languageBinding) {
                        ForEach(languageOptions, id: \.code) { option in
                            Text(option.name).tag(option.code)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            OrgSettingsRow(title: "Sprachmodell", detail: "Wird zentral von der IT festgelegt.") {
                Text(configuredModel?.displayName ?? OrgEdition.configuredTranscriptionModelName)
                    .foregroundColor(.white.opacity(0.6))
            }

            OrgSettingsRow(
                title: "Live-Text während der Aufnahme",
                detail: "Zeigt den Text schon beim Sprechen im Aufnahmefenster."
            ) {
                Toggle("", isOn: $showLiveTranscript).labelsHidden()
            }

            OrgSettingsRow(
                title: "Durchsichtigkeit des Aufnahmefensters",
                detail: reduceTransparency
                    ? "Aus, weil in den Systemeinstellungen „Transparenz reduzieren“ eingeschaltet ist."
                    : (recorderTransparency < 0.01
                        ? "Das Aufnahmefenster ist undurchsichtig."
                        : "Was hinter dem Aufnahmefenster liegt, scheint zu \(recorderTransparencyText) durch."),
            ) {
                HStack(spacing: 10) {
                    Slider(value: $recorderTransparency, in: 0...OrgRecorderLayout.maxTransparency, step: 0.05)
                        .controlSize(.small)
                        .frame(width: 140)
                    Text(recorderTransparencyText)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundColor(.white.opacity(0.6))
                        .frame(width: 36, alignment: .trailing)
                }
                .disabled(reduceTransparency)
                .opacity(reduceTransparency ? 0.4 : 1)
            }

            OrgSettingsRow(
                title: "Position und Breite des Aufnahmefensters",
                detail: recorderPlacementIsCustom
                    ? "Von Ihnen angepasst. Undertone merkt sich Position und Breite."
                    : "Mittig, Breite passend zum Bildschirm.",
                info: "Das Aufnahmefenster lässt sich mit der Maus nach links oder rechts schieben. Am linken oder rechten Rand ziehen ändert die Breite. Ohne Anpassung sitzt es mittig und ist auf einem großen Monitor etwas breiter, auf dem MacBook schmaler."
            ) {
                Button("Zurücksetzen") { OrgRecorderLayout.resetPlacement() }
                    .disabled(!recorderPlacementIsCustom)
            }

            OrgSettingsRow(
                title: "Zwischenablage wiederherstellen",
                detail: restoreClipboardAfterPaste
                    ? "Ihr vorheriger Inhalt kommt nach \(clipboardDelayText) zurück."
                    : "Nach dem Einfügen bleibt das Diktat in der Zwischenablage.",
                info: "So lange steht nach dem Einfügen noch das Diktat in der Zwischenablage, danach wieder Ihr vorheriger Inhalt. Kürzer ist bequemer; fügt ein Programm statt des Diktats den alten Inhalt ein, den Wert erhöhen."
            ) {
                HStack(spacing: 12) {
                    if restoreClipboardAfterPaste {
                        Slider(value: $clipboardRestoreDelay, in: 0.5...3.0, step: 0.25)
                            .controlSize(.small)
                            .frame(width: 140)
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                    }
                    Toggle("", isOn: $restoreClipboardAfterPaste.animation(.easeInOut(duration: 0.2)))
                        .labelsHidden()
                }
            }
        }

        OrgSettingsCard(title: "Daueraufnahme", icon: "infinity") {
            OrgSettingsRow(
                title: "So geht’s",
                detail: "Taste zweimal kurz tippen: Undertone hört zu, bis Sie die Taste noch einmal drücken. „Pause“ im Aufnahmefenster hält an, „Weiter“ setzt fort."
            )

            OrgSettingsRow(
                title: "Text mit Apple Intelligence überarbeiten",
                detail: "Glättet Grammatik und Satzbau, direkt auf diesem Mac, ohne Cloud.",
                info: "Standardmäßig eingeschaltet. Apples Sprachmodell glättet Grammatik und Satzbau und streicht Wiederholungen. Die Spracherkennung selbst bleibt immer bei Undertones eigenem Modell. Eingefügt wird die Überarbeitung, die gesprochene Fassung bleibt im Verlauf. Kurze Diktate bleiben unverändert. Ohne Apple Intelligence wird der Text unverändert eingefügt."
            ) {
                Toggle("", isOn: $continuousRewriteEnabled).labelsHidden()
            }

            if continuousRewriteEnabled, let reason = OrgTextRewriter.unavailableReason {
                OrgSettingsBlock {
                    Label(reason + " Bis dahin wird der Text unverändert eingefügt.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
    }

    private var recorderPlacementIsCustom: Bool {
        recorderUserWidth > 0 || recorderCenterFraction >= 0
    }

    private var recorderTransparencyText: String {
        "\(Int((OrgRecorderLayout.clampedTransparency(recorderTransparency) * 100).rounded())) %"
    }

    private var clipboardDelayText: String {
        String(format: "%.2f s", clipboardRestoreDelay).replacingOccurrences(of: ".", with: ",")
    }

    // MARK: - Text

    @ViewBuilder
    private var textTab: some View {
        OrgSettingsCard(title: "Text", icon: "text.alignleft") {
            OrgSettingsRow(
                title: "Füllwörter entfernen",
                detail: "„äh“, „ähm“, „hm“ und direkt doppelte Wörter fallen weg.",
                info: "„äh“, „ähm“, „öh“, „hm“, „mhm“ fallen weg, ebenso direkt doppelte Wörter („das das“ wird zu „das“). Bewusste Dopplungen wie „so so“ oder „sehr sehr“ bleiben. Bei Englisch auch „uh“ und „um“."
            ) {
                Toggle("", isOn: $fillerWordsEnabled).labelsHidden()
            }
        }

        OrgSettingsCard(title: "Sprachbefehle", icon: "quote.bubble") {
            OrgSettingsRow(
                title: "Satzzeichen und Zeilen per Sprache",
                detail: "„neue Zeile“, „neuer Absatz“, „Doppelpunkt“, „Fragezeichen“ …",
                info: "„neue Zeile“, „neuer Absatz“, „Doppelpunkt“, „Semikolon“, „Ausrufezeichen“, „Fragezeichen“, „Anführungszeichen“ (auf/zu), „Klammer auf/zu“, „Bindestrich“, „Schrägstrich“"
            ) {
                Toggle("", isOn: $voiceCommandsEnabled).labelsHidden()
            }

            OrgSettingsRow(
                title: "Smileys per Sprache",
                detail: "„Smiley Daumen hoch“ wird zu 👍",
                info: "„Smiley“ und der Name, z. B. „Smiley LOL“ 😂, „Smiley Daumen hoch“ 👍, „Smiley Zwinkern“ 😉, „Smiley Herz“ ❤️, „Smiley Haken“ ✅, „Smiley Party“ 🥳"
            ) {
                Toggle("", isOn: $smileysEnabled).labelsHidden()
            }
        }
    }

    // MARK: - Firmenwörterbücher

    @ViewBuilder
    private var companyDictionaryTab: some View {
        OrgSettingsCard(
            title: "Firmenwörterbücher",
            icon: "building.2",
            footer: "Undertone sucht beim Start, einmal täglich und beim Öffnen des Wörterbuchs nach Dateien, deren Name mit „Undertone-Woerterbuch“ beginnt (z. B. \(OrgCompanyDictionary.fileName) oder \(OrgCompanyDictionary.exampleFileName)), in OneDrive/SharePoint und in Downloads und lädt von jedem Wörterbuch die neueste Version. Jedes Wort zählt nur einmal: Ihre eigenen Einträge haben Vorrang, danach gilt die Reihenfolge hier. Ihre eigenen Einträge bleiben unberührt."
        ) {
            OrgSettingsRow(title: "Firmenwörterbücher verwenden") {
                Toggle("", isOn: $companyDictionaryEnabled).labelsHidden()
            }

            if companyDictionary.entries.isEmpty {
                OrgSettingsRow(title: "Kein Firmenwörterbuch geladen.")
            }

            ForEach(companyDictionary.entries) { entry in
                companyDictionaryRow(entry)
            }

            OrgSettingsBlock {
                HStack(spacing: 8) {
                    Button("Importieren …") { companyDictionary.showImportPanel() }
                    Button(companyDictionary.isSearching ? "Suche läuft …" : "Jetzt suchen") {
                        companyDictionary.search()
                    }
                    .disabled(companyDictionary.isSearching)
                    Spacer()
                }

                if let message = companyDictionary.lastMessage {
                    Text(message).settingsDescription()
                }

                if !companyDictionary.placeholders.isEmpty {
                    Text("Diese Datei liegt nur in OneDrive und ist noch nicht auf diesem Mac: \(companyDictionary.placeholders.map(\.displayPath).joined(separator: ", ")). Bitte im Finder per Rechtsklick „Immer auf diesem Gerät behalten“ wählen, danach „Jetzt suchen“.")
                        .settingsDescription()
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func companyDictionaryRow(_ entry: OrgCompanyDictionary.Entry) -> some View {
        var detail = "Stand \(entry.versionText) · \(entry.summary)"
        if entry.isEnabled, entry.duplicates > 0 {
            detail += " · \(entry.duplicates) doppelt, schon in einem anderen Wörterbuch"
        }
        if let description = entry.content.beschreibung?.trimmingCharacters(in: .whitespacesAndNewlines),
            !description.isEmpty, description != entry.displayName
        {
            detail = description + "\n" + detail
        }
        if let path = entry.sourcePath {
            detail += "\nQuelle: " + (path as NSString).abbreviatingWithTildeInPath
        }
        return OrgSettingsRow(title: entry.displayName, detail: detail) {
            HStack(spacing: 8) {
                if companyDictionary.updates[entry.id] != nil {
                    Button("Aktualisieren") { companyDictionary.applyUpdate(for: entry) }
                        .help("Eine neuere Version dieses Wörterbuchs ist verfügbar.")
                }
                Menu {
                    Button("Exportieren …") { companyDictionary.exportEntry(entry) }
                    if let path = entry.sourcePath, FileManager.default.fileExists(atPath: path) {
                        Button("Quelle im Finder zeigen") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                        }
                    }
                    Divider()
                    Button("Entfernen", role: .destructive) { companyDictionary.remove(entry) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { entry.isEnabled },
                        set: { companyDictionary.setEnabled($0, for: entry) }
                    )
                )
                .labelsHidden()
            }
        }
    }

    // MARK: - Allgemein

    @ViewBuilder
    private var generalTab: some View {
        OrgSettingsCard(title: "Allgemein", icon: "slider.horizontal.3") {
            OrgSettingsRow(title: "Beim Anmelden starten") {
                Toggle(
                    "",
                    isOn: Binding(
                        get: { launchAtLoginManager.isEnabled },
                        set: { OrgEdition.setLaunchAtLogin($0) }
                    )
                )
                .labelsHidden()
                .disabled(launchAtLoginManager.isUpdating)
            }

            OrgSettingsRow(title: "Dock-Symbol ausblenden", detail: "Undertone ist dann nur oben in der Menüleiste.") {
                Toggle("", isOn: $menuBarManager.isMenuBarOnly).labelsHidden()
            }

            OrgSettingsRow(title: "Andere Töne während des Diktierens stummschalten") {
                Toggle("", isOn: $mediaController.isSystemMuteEnabled).labelsHidden()
            }
        }

        OrgSettingsCard(title: "Mikrofon", icon: "mic") {
            OrgSettingsRow(
                title: "Bluetooth-Headset nicht zum Diktieren verwenden",
                detail: "Teams-Besprechungen bleiben so in guter Tonqualität.",
                info: "Wäre ein Bluetooth-Gerät (z. B. AirPods oder Headset) das Mikrofon, nimmt Undertone stattdessen das eingebaute Mikrofon des Mac. So wechselt das Headset in Teams-Besprechungen nicht in den schlechteren Telefonmodus. Das gilt auch, wenn Sie auf der Seite Mikrofon ein Bluetooth-Gerät gewählt haben. Ohne eingebautes Mikrofon (z. B. Mac mini) wird das Bluetooth-Gerät normal verwendet. Das Standardmikrofon des Systems bleibt unverändert."
            ) {
                Toggle("", isOn: $bluetoothProtectionEnabled).labelsHidden()
            }
        }

        OrgSettingsCard(
            title: "Updates",
            icon: "arrow.triangle.2.circlepath",
            footer: "Undertone prüft einmal täglich, ob es eine neue Version gibt, und fragt vor der Installation. Es wird nie automatisch installiert."
        ) {
            OrgSettingsRow(title: "Automatisch nach Updates suchen") {
                Toggle(
                    "",
                    isOn: Binding(
                        get: { updaterViewModel.automaticallyChecksForUpdates },
                        set: { updaterViewModel.setAutomaticallyChecksForUpdates($0) }
                    )
                )
                .labelsHidden()
            }

            OrgSettingsRow(title: "Installierte Version", detail: OrgEdition.versionDescription) {
                Button("Jetzt prüfen") { updaterViewModel.checkForUpdates() }
                    .disabled(!updaterViewModel.canCheckForUpdates)
            }
        }
    }

    // MARK: - Über

    @ViewBuilder
    private var aboutTab: some View {
        OrgSettingsCard(title: "Über Undertone", icon: "info.circle") {
            OrgSettingsRow(title: "Version") {
                Text(OrgEdition.versionDescription).foregroundColor(.white.opacity(0.6))
            }

            OrgSettingsRow(title: "Häufige Fragen") {
                Link("FAQ öffnen", destination: URL(string: "https://github.com/AlverichSven/undertone/blob/main/docs/FAQ.md")!)
            }

            OrgSettingsRow(
                title: "Datenschutz",
                detail: "Alle Aufnahmen und Texte bleiben auf diesem Mac. Das Sprachmodell ist in der App enthalten. Netzwerk wird nur für die Update-Prüfung genutzt."
            )

            OrgSettingsBlock {
                Text(OrgEdition.attributionText)
                    .settingsDescription()
                    .textSelection(.enabled)
            }
        }
    }
}
