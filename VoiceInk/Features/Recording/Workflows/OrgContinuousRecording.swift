import Foundation
import os

/// Continuous recording of the organisation build (Undertone).
///
/// Holding the recording key dictates as long as the key is held. Tapping it twice quickly
/// switches to a continuous recording that keeps listening until the key is pressed once more.
/// While it runs, the recorder panel offers a pause button (for example when a colleague comes
/// in), and the finished text can be revised by Apple's on-device language model
/// (see `OrgTextRewriter`), because long dictations are usually thoughts to keep, not quick replies.
///
/// The revision already runs while recording: every section the live transcription has confirmed
/// is revised in the background (`OrgBackgroundRevision`), so stopping only waits for the last one.
@MainActor
final class OrgContinuousRecording: ObservableObject {
    static let shared = OrgContinuousRecording()

    /// Settings key: revise the text of continuous recordings with the on-device model.
    static let rewriteEnabledKey = "orgContinuousRewriteEnabled"
    /// Audio kept after the stop press so the word being spoken is not cut off.
    static let stopPostRollNanoseconds: UInt64 = 600_000_000

    /// True while the current recording is a continuous one.
    @Published private(set) var isActive = false
    /// True while the continuous recording is paused.
    @Published private(set) var isPaused = false

    /// Prepares a raw transcript section exactly like the pipeline prepares the final text
    /// (filters, dictionary, replacements, voice commands). Set by the engine for each recording.
    var sectionProcessor: (@MainActor (String) async -> String)?
    var language = "de"

    private weak var recorder: Recorder?
    private var committedSegments: [String] = []
    private var revision: OrgBackgroundRevision?
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "OrgContinuousRecording")

    private init() {}

    func configure(recorder: Recorder) {
        self.recorder = recorder
    }

    /// The running recording becomes a continuous one.
    func begin() {
        guard OrgEdition.isEnabled else { return }
        isActive = true
        setPaused(false)
        logger.notice("Continuous recording started")
        OrgGuidance.shared.continuousRecordingStarted()
        if Self.isRewriteEnabled, OrgTextRewriter.isAvailable, let sectionProcessor {
            OrgTextRewriter.prewarm()
            let revision = OrgBackgroundRevision(language: language, processor: sectionProcessor)
            revision.add(committedSegments)
            self.revision = revision
        }
    }

    /// A segment of the live transcription was confirmed (raw provider text).
    func didCommit(_ segment: String) {
        guard OrgEdition.isEnabled else { return }
        committedSegments.append(segment)
        revision?.add([segment])
    }

    func togglePause() {
        guard isActive else { return }
        setPaused(!isPaused)
        if isPaused {
            // Use the break: revise everything confirmed so far.
            revision?.flush()
        }
        logger.notice("Continuous recording \(self.isPaused ? "paused" : "resumed", privacy: .public)")
    }

    /// Ends the session when the recording stops. Returns the background revision if the text
    /// should be revised, otherwise nil.
    func finish() -> OrgBackgroundRevision? {
        let shouldRevise = isActive && Self.isRewriteEnabled
        let revision = self.revision
        self.revision = nil
        reset()
        guard shouldRevise else {
            revision?.cancel()
            return nil
        }
        return revision ?? OrgBackgroundRevision(language: language, processor: nil)
    }

    /// Clears the state (cancel, new recording, reset).
    func reset() {
        if isPaused { setPaused(false) }
        isActive = false
        committedSegments = []
        revision?.cancel()
        revision = nil
    }

    static var isRewriteEnabled: Bool {
        UserDefaults.standard.object(forKey: rewriteEnabledKey) as? Bool ?? true
    }

    private func setPaused(_ paused: Bool) {
        isPaused = paused
        recorder?.isPaused = paused
    }
}

/// Revises the confirmed text of a continuous recording section by section while it is recorded.
///
/// The final streaming transcript is the confirmed segments joined by spaces, plus the last
/// part confirmed on stop. Sections are cut at sentence ends from the confirmed segments, so at the
/// end the revised sections match the start of the final transcript exactly; only the rest is
/// revised then. If anything does not match (for example the full-file fallback produced a
/// different transcript), the whole text is revised as before.
@MainActor
final class OrgBackgroundRevision {
    private struct Section {
        let raw: String
        let task: Task<String, Never>
    }

    /// A section is revised once this many words of complete sentences are confirmed.
    private static let sectionWords = 12
    /// On pause, shorter sections are revised too.
    private static let flushMinimumWords = 12

    private let language: String
    private let processor: (@MainActor (String) async -> String)?
    private var pendingRaw = ""
    private var sections: [Section] = []
    private var lastTask: Task<String, Never>?
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "OrgBackgroundRevision")

    init(language: String, processor: (@MainActor (String) async -> String)?) {
        self.language = language
        self.processor = processor
    }

    func add(_ segments: [String]) {
        guard processor != nil else { return }
        for segment in segments where !segment.isEmpty {
            pendingRaw = pendingRaw.isEmpty ? segment : pendingRaw + " " + segment
        }
        cutSections(minimumWords: Self.sectionWords)
    }

    func flush() {
        cutSections(minimumWords: Self.flushMinimumWords)
    }

    func cancel() {
        sections.forEach { $0.task.cancel() }
        sections = []
        pendingRaw = ""
    }

    /// Builds the revised text for the final transcript. `finalRaw` is the transcript as the
    /// session returned it; `processed` the fully prepared text (fallback for a full revision).
    func revisedText(finalRaw: String, processed: String) async -> String? {
        let final = Self.normalized(finalRaw)
        var matchedRaw = ""
        var matched: [Section] = []
        for section in sections {
            let candidate = matchedRaw.isEmpty ? section.raw : matchedRaw + " " + section.raw
            let normalizedCandidate = Self.normalized(candidate)
            guard final == normalizedCandidate || final.hasPrefix(normalizedCandidate + " ") else { break }
            matchedRaw = candidate
            matched.append(section)
        }
        sections.dropFirst(matched.count).forEach { $0.task.cancel() }
        sections = []

        let started = Date()
        guard !matched.isEmpty, let processor else {
            logger.notice("No revised sections match; revising the whole text")
            let result = await OrgTextRewriter.rewrite(processed, language: language)
            Self.recordStats("sections=\(sections.count) matched=0 full=\(Self.ms(since: started))ms")
            return result
        }

        var parts: [String] = []
        for section in matched {
            parts.append(await section.task.value)
        }
        let waited = Self.ms(since: started)
        let remainderRaw = String(final.dropFirst(Self.normalized(matchedRaw).count))
            .trimmingCharacters(in: .whitespaces)
        if !remainderRaw.isEmpty {
            let remainder = await processor(remainderRaw)
            if !remainder.isEmpty {
                let revisedRemainder =
                    WordCounter.count(in: remainder) >= Self.flushMinimumWords
                    ? await OrgTextRewriter.rewriteSection(remainder, language: language) : nil
                parts.append(revisedRemainder ?? remainder)
            }
        }
        logger.notice(
            "Used \(matched.count, privacy: .public) section(s) revised while recording, remainder \(WordCounter.count(in: remainderRaw), privacy: .public) words"
        )
        Self.recordStats(
            "matched=\(matched.count) waitSections=\(waited)ms remainderWords=\(WordCounter.count(in: remainderRaw)) total=\(Self.ms(since: started))ms"
        )
        return Self.formatParagraphs(parts.filter { !$0.isEmpty }.joined(separator: " "))
    }

    // MARK: - Private

    private func cutSections(minimumWords: Int) {
        guard let processor else { return }
        let (complete, rest) = Self.splitAtLastSentenceEnd(pendingRaw)
        guard !complete.isEmpty, WordCounter.count(in: complete) >= minimumWords else { return }
        pendingRaw = rest

        let language = self.language
        let previous = lastTask
        let raw = complete
        let task = Task { @MainActor in
            // One section after the other: the on-device model handles one request at a time.
            _ = await previous?.value
            let prepared = await processor(raw)
            guard !Task.isCancelled else { return prepared }
            return await OrgTextRewriter.rewriteSection(prepared, language: language) ?? prepared
        }
        lastTask = task
        sections.append(Section(raw: raw, task: task))
        logger.notice("Section queued for revision: \(WordCounter.count(in: raw), privacy: .public) words")
    }

    /// Complete sentences (up to the last sentence end) and the unfinished rest.
    static func splitAtLastSentenceEnd(_ text: String) -> (String, String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let lastEnd = trimmed.lastIndex(where: { ".!?…".contains($0) }) else { return ("", trimmed) }
        let cut = trimmed.index(after: lastEnd)
        // Not a sentence end if letters or digits follow directly (e.g. "3.5", "z.B").
        if cut < trimmed.endIndex, !trimmed[cut].isWhitespace {
            let earlier = String(trimmed[..<lastEnd])
            let (complete, rest) = splitAtLastSentenceEnd(earlier)
            return (complete, (rest + String(trimmed[lastEnd...])).trimmingCharacters(in: .whitespaces))
        }
        return (
            String(trimmed[..<cut]).trimmingCharacters(in: .whitespaces),
            String(trimmed[cut...]).trimmingCharacters(in: .whitespaces)
        )
    }

    /// Sets paragraphs over the whole text (sections are small, one paragraph each would be too
    /// many). Spoken "neuer Absatz" breaks stay.
    private static func formatParagraphs(_ text: String) -> String {
        guard ModeRuntimeResolver.transcriptionFormattingConfiguration().isTextFormattingEnabled else {
            return text
        }
        return text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { $0.contains("\n") ? $0 : ParagraphFormatter.format($0) }
            .joined(separator: "\n\n")
    }

    /// Timing of the last revision, readable with `defaults read com.undertone.app orgLastRevisionStats`.
    private static func recordStats(_ stats: String) {
        UserDefaults.standard.set(stats, forKey: "orgLastRevisionStats")
    }

    private static func ms(since date: Date) -> Int {
        Int(Date().timeIntervalSince(date) * 1000)
    }

    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
