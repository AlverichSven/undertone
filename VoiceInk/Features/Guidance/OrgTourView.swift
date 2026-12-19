import SwiftUI

/// Guided tour of the organisation build: five short steps with small animations, two of them
/// with an exercise (dictate into the field in the tour). Can be skipped at any time and started
/// again from the menu bar.
struct OrgTourView: View {
    let onFinish: () -> Void

    private enum Step: Int, CaseIterable {
        case welcome, hold, continuous, commands, rescue
    }

    @ObservedObject private var guidance = OrgGuidance.shared
    @State private var step: Step = .welcome
    @State private var practiceText = ""
    @State private var practiceDone = false
    @State private var continuousCountAtStart = 0
    @State private var dictationAtStart: Date?
    @FocusState private var practiceFocused: Bool

    private let keyName = OrgGuidance.recordingKeyName

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(step)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(x: 30)),
                        removal: .opacity.combined(with: .offset(x: -30))))
                footer
            }
        }
        .onChange(of: guidance.lastCompletedDictation?.date) { _, _ in dictationArrived() }
        .onChange(of: guidance.continuousStartCount) { _, _ in checkPractice() }
        .onChange(of: practiceText) { _, _ in checkPractice() }
    }

    // MARK: - Layout

    private var background: some View {
        ZStack {
            OrgGlassBackground(cornerRadius: 0, tintOpacity: 0.86)
            RadialGradient(
                colors: [OrgGuidanceStyle.violet.opacity(0.22), .clear],
                center: .topLeading, startRadius: 10, endRadius: 420)
            RadialGradient(
                colors: [OrgGuidanceStyle.teal.opacity(0.14), .clear],
                center: .bottomTrailing, startRadius: 10, endRadius: 420)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue
                            ? AnyShapeStyle(OrgGuidanceStyle.gradient) : AnyShapeStyle(Color.white.opacity(0.15)))
                        .frame(width: item == step ? 26 : 8, height: 6)
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: step)
            Spacer()
            if step != .rescue {
                Button("Überspringen") { onFinish() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(.white.opacity(0.5))
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 34)
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome:
            page(
                title: "Sie sprechen, Undertone schreibt",
                text: "In jedem Programm: Mail, Teams, Word, Browser. Etwa dreimal so schnell wie Tippen, und alles bleibt auf diesem Mac. In zwei Minuten zeigen wir Ihnen, wie es am besten klappt."
            ) {
                OrgWelcomeAnimation()
            }
        case .hold:
            page(
                title: "Kurze Texte: Taste halten",
                text: "Halten Sie die \(keyName)-Taste gedrückt, sprechen Sie und lassen Sie los. Der Text landet dort, wo Ihr Cursor steht."
            ) {
                OrgHoldAnimation(keyName: keyName)
            } practice: {
                practiceField(prompt: "Probieren Sie es: Klicken Sie hier hinein, halten Sie \(keyName) und sagen Sie einen Satz.")
            }
        case .continuous:
            page(
                title: "Längere Texte: zweimal tippen",
                text: "Tippen Sie \(keyName) zweimal kurz. Dann hört Undertone zu, ohne dass Sie die Taste halten. Mit Pause halten Sie an, Enter beendet und fügt ein."
            ) {
                OrgDoubleTapAnimation(keyName: keyName)
            } practice: {
                practiceField(prompt: "Probieren Sie es: zweimal \(keyName) tippen, ein paar Sätze sprechen, Enter drücken.")
            }
        case .commands:
            page(
                title: "Formatieren per Sprache",
                text: "Sagen Sie „neuer Absatz“, „neue Zeile“, „Fragezeichen“ oder „Doppelpunkt“. Mit „Smiley“ und einem Namen kommt ein Emoji, zum Beispiel „Smiley Daumen hoch“. Punkt und Komma setzt Undertone von selbst."
            ) {
                OrgVoiceCommandAnimation()
            }
        case .rescue:
            page(
                title: "Falls mal etwas danebengeht",
                text: "Esc bricht eine Aufnahme ab. Ist der Text nicht angekommen, holen Sie ihn über das Undertone-Symbol in der Menüleiste zurück: „Letztes Diktat erneut einfügen“. Dort starten Sie auch diese Einführung wieder."
            ) {
                VStack(spacing: 22) {
                    OrgEscAnimation()
                    OrgMenuBarAnimation()
                }
            }
        }
    }

    private func page<Animation: View, Practice: View>(
        title: String,
        text: String,
        @ViewBuilder animation: () -> Animation,
        @ViewBuilder practice: () -> Practice = { EmptyView() }
    ) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(.white)
                Text(text)
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(.white.opacity(0.68))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 540)
            }
            .padding(.top, 18)
            Spacer(minLength: 4)
            animation()
            Spacer(minLength: 4)
            practice()
        }
        .padding(.horizontal, 28)
    }

    private func practiceField(prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: practiceDone ? "checkmark.circle.fill" : "hand.point.right.fill")
                    .foregroundColor(practiceDone ? .green : OrgGuidanceStyle.blue)
                Text(practiceDone ? "Perfekt, genau so." : prompt)
                    .foregroundColor(.white.opacity(practiceDone ? 0.9 : 0.7))
            }
            .font(.system(size: 12, weight: .medium))
            .animation(.easeOut(duration: 0.2), value: practiceDone)

            TextEditor(text: $practiceText)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .focused($practiceFocused)
                .padding(8)
                .frame(height: 58)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    practiceDone || practiceFocused
                                        ? AnyShapeStyle(OrgGuidanceStyle.diagonalGradient)
                                        : AnyShapeStyle(Color.white.opacity(0.12)),
                                    lineWidth: practiceDone || practiceFocused ? 1.5 : 1))
                )
        }
        .padding(.bottom, 4)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { practiceFocused = true }
        }
    }

    private var footer: some View {
        HStack {
            if step != .welcome {
                Button("Zurück") { go(to: Step(rawValue: step.rawValue - 1) ?? .welcome) }
                    .buttonStyle(OrgSecondaryButtonStyle())
            }
            Spacer()
            Button(primaryTitle) {
                if let next = Step(rawValue: step.rawValue + 1) {
                    go(to: next)
                } else {
                    onFinish()
                }
            }
            .buttonStyle(OrgPrimaryButtonStyle())
            .keyboardShortcut(step == .hold || step == .continuous ? nil : KeyboardShortcut.defaultAction)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: return "Los geht's"
        case .hold, .continuous: return practiceDone ? "Weiter" : "Übung überspringen"
        case .commands: return "Weiter"
        case .rescue: return "Fertig"
        }
    }

    // MARK: - Exercises

    private func go(to newStep: Step) {
        practiceText = ""
        practiceDone = false
        continuousCountAtStart = guidance.continuousStartCount
        dictationAtStart = guidance.lastCompletedDictation?.date
        withAnimation(.easeInOut(duration: 0.3)) { step = newStep }
    }

    private func checkPractice() {
        guard !practiceDone else { return }
        let hasText = !practiceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch step {
        case .hold:
            if hasText { practiceDone = true }
        case .continuous:
            if hasText && guidance.continuousStartCount > continuousCountAtStart { practiceDone = true }
        default:
            break
        }
    }

    /// A dictation finished while the tour is open. Normally it was pasted into the field already;
    /// if the paste did not reach the field, put the text there so the exercise still succeeds.
    private func dictationArrived() {
        guard step == .hold || step == .continuous,
            let dictation = guidance.lastCompletedDictation, dictation.date != dictationAtStart
        else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if practiceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                practiceText = dictation.text
            }
            checkPractice()
        }
    }
}
