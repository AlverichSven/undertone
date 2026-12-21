import AppKit
import Foundation
import SwiftData
import os

/// Company dictionaries of the organisation build (Undertone): vocabulary, project keys and
/// replacements from shared JSON files (`Undertone-Woerterbuch*.json`, format: `OrgCompanyDictionaryContent`).
///
/// - Several dictionaries at once, e.g. `Undertone-Woerterbuch.json` (general),
///   `Undertone-Woerterbuch-PC.json`, `Undertone-Woerterbuch-Recht.json`. A dictionary is
///   identified by its `name` field, otherwise by the file name after `Undertone-Woerterbuch-`;
///   a newer file of the same dictionary replaces the old one.
/// - Sources: automatically at launch, once a day and when the dictionary page opens, the newest
///   file of each dictionary below `~/Library/CloudStorage/*/` (depth 4, OneDrive/SharePoint sync)
///   and `~/Downloads` (depth 2); OneDrive placeholders (not on this Mac) are listed in the
///   settings. By hand: „Firmenwörterbuch importieren …“ or „Öffnen mit > Undertone“.
/// - Loaded files are copied to `~/Library/Application Support/com.undertone.app/Firmenwoerterbuecher/`
///   (plus `manifest.json`) and kept apart from the user's own dictionary entries (SwiftData).
/// - Every word, project key and replacement source is used exactly once (case-insensitive):
///   the user's own entries win, then the dictionaries in their order (general first).
/// - Defaults keys: `orgCompanyDictionaryEnabled` (default on), `orgCompanyDictionaryAutoSearch` (default on).
@MainActor
final class OrgCompanyDictionary: ObservableObject {
    static let shared = OrgCompanyDictionary()

    nonisolated static let enabledKey = "orgCompanyDictionaryEnabled"
    static let autoSearchKey = "orgCompanyDictionaryAutoSearch"
    nonisolated static let fileName = "Undertone-Woerterbuch.json"
    nonisolated static let generalID = "allgemein"

    // Single-dictionary storage of version 1.3 and earlier (migrated once).
    private static let legacyStoredFileName = "Firmenwoerterbuch.json"
    private static let legacySourceKey = "orgCompanyDictionarySource"
    private static let legacySourceDateKey = "orgCompanyDictionarySourceDate"
    private static let legacyRemovedDateKey = "orgCompanyDictionaryRemovedDate"

    struct Entry: Identifiable, Equatable {
        let id: String
        var displayName: String
        var content: OrgCompanyDictionaryContent
        var fileName: String
        var sourcePath: String?
        var sourceDate: Date?
        var importedAt: Date
        var isEnabled: Bool
        /// Entries skipped because the user's own dictionary or an earlier company dictionary has them.
        var duplicates = 0

        var versionText: String {
            if let version = content.version?.trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty {
                return version
            }
            if let sourceDate {
                return sourceDate.formatted(date: .numeric, time: .omitted)
            }
            return "ohne Angabe"
        }

        var summary: String {
            "\(content.cleanedWords.count) Wörter, \(content.jiraSchluessel.count) Projektschlüssel, \(content.ersetzungen.count) Ersetzungen"
        }
    }

    /// A newer file of a loaded dictionary that was not loaded automatically.
    struct Update: Equatable {
        let url: URL
        let date: Date
        /// Only listed in OneDrive, not yet on this Mac.
        let isPlaceholder: Bool
    }

    struct Placeholder: Identifiable, Equatable {
        let path: String
        var id: String { path }
        var displayPath: String { (path as NSString).abbreviatingWithTildeInPath }
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var updates: [String: Update] = [:]
    @Published private(set) var placeholders: [Placeholder] = []
    @Published private(set) var isSearching = false
    @Published private(set) var lastMessage: String?

    private var removed: [String: Date] = [:]
    private var ownEntries = OrgCompanyDictionaryContent()
    private var mergedWords: [String] = []
    private var terms = OrgCompanyTerms(keys: [], replacements: [])
    private var dailyTimer: Timer?
    private var lastSearch: Date?
    private let logger = Logger(subsystem: "com.undertone.app", category: "OrgCompanyDictionary")

    /// Company words by key → dictionary name, for the hint when the user adds a word that exists already.
    nonisolated private static let wordIndex = OSAllocatedUnfairLock(initialState: [String: String]())

    private init() {
        guard OrgEdition.isEnabled else { return }
        loadManifest()
        migrateLegacyFile()
        rebuild()
    }

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    private var autoSearchEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.autoSearchKey) as? Bool ?? true
    }

    private var isActive: Bool { OrgEdition.isEnabled && isEnabled && !entries.isEmpty }

    var enabledEntries: [Entry] { entries.filter(\.isEnabled) }

    // MARK: - Use in the text pipeline

    /// Company words for VoiceInk's vocabulary correction (added after the user's own words).
    var vocabularyWords: [String] {
        guard isActive else { return [] }
        return mergedWords
    }

    func applyProjectKeys(_ text: String) -> String {
        guard isActive else { return text }
        return terms.applyProjectKeys(to: text)
    }

    /// Company replacements; sources the user has an own replacement for are left to the user's rule.
    func applyReplacements(_ text: String, modelContext: ModelContext? = nil) -> String {
        guard isActive else { return text }
        if let modelContext { refreshOwnEntries(from: modelContext) }
        return terms.applyReplacements(to: text)
    }

    /// Name of the enabled company dictionary that already contains `word` (case-insensitive).
    nonisolated static func dictionaryName(containing word: String) -> String? {
        guard UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true else { return nil }
        let key = OrgDictionaryMerger.key(word.trimmingCharacters(in: .whitespacesAndNewlines))
        return wordIndex.withLock { $0[key] }
    }

    // MARK: - Own entries and merging

    /// The user's own vocabulary and replacements in the company dictionary format.
    static func ownContent(from context: ModelContext) -> OrgCompanyDictionaryContent {
        let words = ((try? context.fetch(FetchDescriptor<VocabularyWord>())) ?? [])
            .sorted { $0.dateAdded < $1.dateAdded }
            .map(\.word)
        let replacements = ((try? context.fetch(FetchDescriptor<WordReplacement>())) ?? [])
            .sorted { $0.dateAdded < $1.dateAdded }
            .flatMap { item in
                WordReplacementVariants.parse(item.originalText).map {
                    OrgCompanyDictionaryContent.Replacement(von: $0, nach: item.replacementText)
                }
            }
        var merger = OrgDictionaryMerger()
        merger.add(words: words, replacements: replacements)
        return merger.content()
    }

    /// Re-reads the user's own entries; rebuilds the merged terms only when they changed.
    func refreshOwnEntries(from context: ModelContext) {
        guard OrgEdition.isEnabled else { return }
        let own = Self.ownContent(from: context)
        guard own != ownEntries else { return }
        ownEntries = own
        rebuild()
    }

    private func rebuild() {
        var merger = OrgDictionaryMerger()
        merger.add(ownEntries)
        let ownWords = merger.words.count
        let ownKeys = merger.keys.count
        let ownReplacements = merger.replacements.count

        var index: [String: String] = [:]
        for position in entries.indices {
            guard entries[position].isEnabled else {
                entries[position].duplicates = 0
                continue
            }
            entries[position].duplicates = merger.add(entries[position].content)
            for word in entries[position].content.cleanedWords {
                let key = OrgDictionaryMerger.key(word)
                if index[key] == nil { index[key] = entries[position].displayName }
            }
        }
        mergedWords = Array(merger.words.dropFirst(ownWords))
        terms = OrgCompanyTerms(
            keys: Array(merger.keys.dropFirst(ownKeys)),
            replacements: Array(merger.replacements.dropFirst(ownReplacements)))
        let finalIndex = index
        Self.wordIndex.withLock { $0 = finalIndex }
    }

    /// Own entries plus all enabled company dictionaries, every entry once (for „Alles exportieren“).
    func mergedContent(own: OrgCompanyDictionaryContent) -> OrgCompanyDictionaryContent {
        var merger = OrgDictionaryMerger()
        merger.add(own)
        for entry in enabledEntries { merger.add(entry.content) }
        return merger.content(version: Self.todayVersion)
    }

    static var todayVersion: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    // MARK: - Identity

    /// Stable id and display name of a dictionary: its `name` field, else the file name part after
    /// `Undertone-Woerterbuch-` („PC“), else the general dictionary.
    nonisolated static func identity(name: String?, fileURL: URL) -> (id: String, displayName: String) {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            let key = OrgDictionaryMerger.key(name)
            return (key == generalID ? generalID : key, name)
        }
        var stem = fileURL.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping
        // Copies from the browser: „Undertone-Woerterbuch (1)“, „… 2“.
        if let range = stem.range(of: " +(\\(\\d+\\)|\\d+)$", options: .regularExpression) {
            stem.removeSubrange(range)
        }
        let lower = stem.lowercased()
        for prefix in ["undertone-woerterbuch", "undertone-wörterbuch", "undertone_woerterbuch", "undertone woerterbuch"]
        where lower.hasPrefix(prefix) {
            stem = String(stem.dropFirst(prefix.count))
            break
        }
        stem = stem.trimmingCharacters(in: CharacterSet(charactersIn: "-_. ").union(.whitespaces))
        guard !stem.isEmpty else { return (generalID, "Allgemein") }
        let key = OrgDictionaryMerger.key(stem)
        return (key == generalID ? generalID : key, stem)
    }

    // MARK: - Storage

    private struct Manifest: Codable {
        struct Item: Codable {
            var id: String
            var displayName: String
            var fileName: String
            var sourcePath: String?
            var sourceDate: Date?
            var importedAt: Date
            var isEnabled: Bool
        }
        var items: [Item] = []
        var removed: [String: Date] = [:]
    }

    private static var appSupportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(OrgEdition.appSupportFolderName, isDirectory: true)
    }

    private static var folder: URL {
        appSupportFolder.appendingPathComponent("Firmenwoerterbuecher", isDirectory: true)
    }

    private static var manifestURL: URL { folder.appendingPathComponent("manifest.json") }

    private func loadManifest() {
        guard let data = try? Data(contentsOf: Self.manifestURL),
            let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
        else { return }
        removed = manifest.removed
        entries = manifest.items.compactMap { item in
            guard let data = try? Data(contentsOf: Self.folder.appendingPathComponent(item.fileName)),
                let content = try? OrgCompanyDictionaryContent.decode(data)
            else { return nil }
            return Entry(
                id: item.id, displayName: item.displayName, content: content, fileName: item.fileName,
                sourcePath: item.sourcePath, sourceDate: item.sourceDate, importedAt: item.importedAt,
                isEnabled: item.isEnabled)
        }
        sortEntries()
    }

    private func saveManifest() {
        let manifest = Manifest(
            items: entries.map {
                .init(
                    id: $0.id, displayName: $0.displayName, fileName: $0.fileName, sourcePath: $0.sourcePath,
                    sourceDate: $0.sourceDate, importedAt: $0.importedAt, isEnabled: $0.isEnabled)
            },
            removed: removed)
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(manifest).write(to: Self.manifestURL, options: .atomic)
        } catch {
            logger.error("Company dictionary manifest not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// General dictionary first, then in the order they were added.
    private func sortEntries() {
        entries.sort {
            if ($0.id == Self.generalID) != ($1.id == Self.generalID) { return $0.id == Self.generalID }
            return $0.importedAt < $1.importedAt
        }
    }

    private func migrateLegacyFile() {
        let legacyURL = Self.appSupportFolder.appendingPathComponent(Self.legacyStoredFileName)
        let defaults = UserDefaults.standard
        if let removedDate = defaults.object(forKey: Self.legacyRemovedDateKey) as? Date, removed[Self.generalID] == nil {
            removed[Self.generalID] = removedDate
        }
        defer {
            defaults.removeObject(forKey: Self.legacySourceKey)
            defaults.removeObject(forKey: Self.legacySourceDateKey)
            defaults.removeObject(forKey: Self.legacyRemovedDateKey)
        }
        guard FileManager.default.fileExists(atPath: legacyURL.path) else {
            if !removed.isEmpty { saveManifest() }
            return
        }
        if let data = try? Data(contentsOf: legacyURL), let content = try? OrgCompanyDictionaryContent.decode(data) {
            let sourcePath = defaults.string(forKey: Self.legacySourceKey)
            let identity = Self.identity(
                name: content.name, fileURL: URL(fileURLWithPath: sourcePath ?? Self.fileName))
            if !entries.contains(where: { $0.id == identity.id }) {
                try? store(
                    data: data, content: content, identity: identity, sourcePath: sourcePath,
                    sourceDate: defaults.object(forKey: Self.legacySourceDateKey) as? Date)
            }
        }
        try? FileManager.default.removeItem(at: legacyURL)
        saveManifest()
    }

    private func store(
        data: Data, content: OrgCompanyDictionaryContent, identity: (id: String, displayName: String),
        sourcePath: String?, sourceDate: Date?
    ) throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let position = entries.firstIndex(where: { $0.id == identity.id }) {
            try data.write(to: Self.folder.appendingPathComponent(entries[position].fileName), options: .atomic)
            entries[position].content = content
            entries[position].displayName = identity.displayName
            entries[position].sourcePath = sourcePath
            entries[position].sourceDate = sourceDate
        } else {
            let fileName = UUID().uuidString + ".json"
            try data.write(to: Self.folder.appendingPathComponent(fileName), options: .atomic)
            entries.append(
                Entry(
                    id: identity.id, displayName: identity.displayName, content: content, fileName: fileName,
                    sourcePath: sourcePath, sourceDate: sourceDate, importedAt: Date(), isEnabled: true))
            sortEntries()
        }
    }

    // MARK: - Import, remove, enable

    /// Loads a file as a company dictionary; replaces an older version of the same dictionary.
    @discardableResult
    func importFile(at url: URL, automatic: Bool = false) -> Bool {
        do {
            let data = try Data(contentsOf: url)
            let decoded = try OrgCompanyDictionaryContent.decode(data)
            let identity = Self.identity(name: decoded.name, fileURL: url)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            try store(data: data, content: decoded, identity: identity, sourcePath: url.path, sourceDate: modified)
            if !automatic { removed[identity.id] = nil }
            updates[identity.id] = nil
            saveManifest()
            rebuild()
            lastMessage = nil
            logger.notice("Company dictionary loaded automatic=\(automatic, privacy: .public)")
            return true
        } catch {
            logger.error("Company dictionary not loaded: \(error.localizedDescription, privacy: .public)")
            if !automatic {
                lastMessage = "„\(url.lastPathComponent)“ konnte nicht gelesen werden. Erwartet wird ein Firmenwörterbuch im JSON-Format (woerter, jiraSchluessel, ersetzungen)."
            }
            return false
        }
    }

    /// „Entfernen“: drops one dictionary; the automatic search only picks up a newer file of it.
    func remove(_ entry: Entry) {
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(entry.fileName))
        removed[entry.id] = entry.sourceDate ?? Date()
        entries.removeAll { $0.id == entry.id }
        updates[entry.id] = nil
        saveManifest()
        rebuild()
        lastMessage = nil
    }

    func setEnabled(_ enabled: Bool, for entry: Entry) {
        guard let position = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[position].isEnabled = enabled
        saveManifest()
        rebuild()
    }

    /// „Aktualisieren“ next to a newer version that was not loaded automatically.
    func applyUpdate(for entry: Entry) {
        guard let update = updates[entry.id] else { return }
        if update.isPlaceholder {
            NSWorkspace.shared.activateFileViewerSelecting([update.url])
            lastMessage = "Die neue Version von „\(entry.displayName)“ liegt nur in OneDrive. Bitte im Finder per Rechtsklick „Immer auf diesem Gerät behalten“ wählen, danach „Jetzt suchen“."
        } else {
            importFile(at: update.url)
        }
    }

    // MARK: - Dialogs

    func showImportPanel() {
        let panel = NSOpenPanel()
        panel.title = "Firmenwörterbuch importieren"
        panel.message = "Bitte wählen Sie ein oder mehrere Firmenwörterbücher (\(Self.fileName), \(Self.exampleFileName)) aus."
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        let loaded = panel.urls.filter { importFile(at: $0) }.count
        if loaded > 1 { lastMessage = "\(loaded) Firmenwörterbücher geladen." }
    }

    nonisolated static let exampleFileName = "Undertone-Woerterbuch-Recht.json"

    /// Saves a dictionary in the company dictionary format; returns the file name or nil (cancelled).
    @discardableResult
    func export(data: Data, suggestedName: String, title: String) -> String? {
        let panel = NSSavePanel()
        panel.title = title
        panel.message = "Die Datei hat das Format eines Firmenwörterbuchs und kann in Undertone wieder importiert werden."
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = suggestedName
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            lastMessage = "Exportiert nach „\(url.lastPathComponent)“."
            return url.lastPathComponent
        } catch {
            lastMessage = "Export fehlgeschlagen: \(error.localizedDescription)"
            return nil
        }
    }

    func exportEntry(_ entry: Entry) {
        let stored = Self.folder.appendingPathComponent(entry.fileName)
        guard let data = (try? Data(contentsOf: stored)) ?? (try? entry.content.encoded()) else { return }
        let suggested = entry.id == Self.generalID
            ? Self.fileName
            : "Undertone-Woerterbuch-\(Self.fileSafe(entry.displayName)).json"
        export(data: data, suggestedName: suggested, title: "„\(entry.displayName)“ exportieren")
    }

    func exportOwnEntries(from context: ModelContext) {
        let content = Self.ownContent(from: context)
        var named = content
        named.version = Self.todayVersion
        guard let data = try? named.encoded() else { return }
        export(data: data, suggestedName: "Undertone-Woerterbuch-Eigene.json", title: "Eigene Einträge exportieren")
    }

    func exportEverything(from context: ModelContext) {
        guard let data = try? mergedContent(own: Self.ownContent(from: context)).encoded() else { return }
        export(data: data, suggestedName: "Undertone-Woerterbuch-Gesamt.json", title: "Alle Wörterbücher exportieren")
    }

    private static func fileSafe(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = name.unicodeScalars.map { allowed.contains($0) ? String($0) : "-" }.joined()
        let collapsed = cleaned.replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return collapsed.isEmpty ? "Export" : collapsed
    }

    /// „Öffnen mit > Undertone“ and drop on the Dock icon.
    nonisolated static func isDictionaryFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()
        let stem = (fileName as NSString).deletingPathExtension.lowercased()
        guard name.hasSuffix(".json") else { return false }
        return name.hasPrefix(stem) || name.hasPrefix("undertone-wörterbuch")
    }

    // MARK: - Automatic search

    /// Called at launch: search now and then once a day.
    func startAutomaticUpdates() {
        guard OrgEdition.isEnabled else { return }
        search(automatic: true)
        dailyTimer?.invalidate()
        dailyTimer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { _ in
            Task { @MainActor in OrgCompanyDictionary.shared.search(automatic: true) }
        }
    }

    /// Dictionary page opened: look again if the last search is more than 15 minutes ago.
    func searchIfDue() {
        guard OrgEdition.isEnabled else { return }
        if let lastSearch, Date().timeIntervalSince(lastSearch) < 15 * 60 { return }
        search(automatic: true)
    }

    /// Looks for the newest file of every dictionary and loads new or newer ones. With the
    /// automatic search switched off, newer versions of loaded dictionaries are only offered.
    func search(automatic: Bool = false) {
        guard !isSearching else { return }
        isSearching = true
        lastSearch = Date()
        Task {
            let found = await Task.detached(priority: .utility) { Self.findFiles() }.value
            self.isSearching = false
            self.handle(found, automatic: automatic)
        }
    }

    private func handle(_ found: FoundFiles, automatic: Bool) {
        let mayLoad = !automatic || autoSearchEnabled
        var loaded = 0
        var newUpdates = updates.filter { id, _ in entries.contains { $0.id == id } }

        for file in found.local {
            if let entry = entries.first(where: { $0.id == file.id }) {
                let isNewer = entry.sourceDate.map { file.date > $0 } ?? true
                let changedSource = entry.sourcePath != file.url.path
                guard isNewer || (changedSource && !automatic) else {
                    if newUpdates[file.id]?.isPlaceholder == false { newUpdates[file.id] = nil }
                    continue
                }
                if mayLoad {
                    if importFile(at: file.url, automatic: automatic) { loaded += 1 }
                    newUpdates[file.id] = nil
                } else {
                    newUpdates[file.id] = Update(url: file.url, date: file.date, isPlaceholder: false)
                }
            } else {
                let isAfterRemoval = removed[file.id].map { file.date > $0 } ?? true
                guard mayLoad, isAfterRemoval || !automatic else { continue }
                if importFile(at: file.url, automatic: automatic) { loaded += 1 }
            }
        }

        // OneDrive files that are not on this Mac yet: offer as update of a loaded dictionary,
        // otherwise list them as before.
        var unmatched: [Placeholder] = []
        for placeholder in found.placeholders {
            if let entry = entries.first(where: { $0.id == placeholder.id }) {
                if let date = placeholder.date, date > (entry.sourceDate ?? .distantPast),
                    !found.local.contains(where: { $0.id == entry.id && $0.date >= date })
                {
                    newUpdates[entry.id] = Update(url: placeholder.url, date: date, isPlaceholder: true)
                }
            } else {
                unmatched.append(Placeholder(path: placeholder.url.path))
            }
        }
        updates = newUpdates
        placeholders = unmatched

        guard !automatic else { return }
        if found.local.isEmpty && found.placeholders.isEmpty {
            lastMessage = "Kein Firmenwörterbuch gefunden (\(Self.fileName) oder z. B. \(Self.exampleFileName) in OneDrive/SharePoint oder Downloads)."
        } else if loaded > 0 {
            lastMessage = loaded == 1 ? "Ein Firmenwörterbuch geladen." : "\(loaded) Firmenwörterbücher geladen."
        } else if found.local.isEmpty {
            lastMessage = "Die Firmenwörterbücher liegen nur in OneDrive und sind noch nicht auf diesem Mac."
        } else {
            lastMessage = "Die Firmenwörterbücher sind aktuell."
        }
    }

    private struct FoundFiles: Sendable {
        struct Local: Sendable {
            let id: String
            let url: URL
            let date: Date
        }
        struct Remote: Sendable {
            let id: String
            let url: URL
            let date: Date?
        }
        /// Newest readable file per dictionary.
        var local: [Local]
        var placeholders: [Remote]
    }

    nonisolated private static func findFiles() -> FoundFiles {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser
        var candidates: [URL] = []

        func scan(_ directory: URL, depth: Int) {
            guard depth >= 0,
                let items = try? fileManager.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                    options: [.skipsHiddenFiles])
            else { return }
            for item in items {
                let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                if values?.isDirectory == true {
                    if values?.isPackage != true { scan(item, depth: depth - 1) }
                } else if isDictionaryFile(item) {
                    candidates.append(item)
                }
            }
        }

        let cloudRoot = home.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        if let providers = try? fileManager.contentsOfDirectory(
            at: cloudRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        {
            // ~/Library/CloudStorage/<Anbieter>/ + bis zu 4 Ebenen darunter.
            for provider in providers { scan(provider, depth: 4) }
        }
        scan(home.appendingPathComponent("Downloads", isDirectory: true), depth: 2)

        var newest: [String: FoundFiles.Local] = [:]
        var placeholders: [FoundFiles.Remote] = []
        for url in candidates {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if isPlaceholder(url) {
                placeholders.append(.init(id: identity(name: nil, fileURL: url).id, url: url, date: date))
                continue
            }
            // Files that are not a dictionary are skipped here and only reported on manual import.
            guard let data = try? Data(contentsOf: url),
                let content = try? OrgCompanyDictionaryContent.decode(data)
            else { continue }
            let id = identity(name: content.name, fileURL: url).id
            let file = FoundFiles.Local(id: id, url: url, date: date ?? .distantPast)
            if let current = newest[id], current.date >= file.date { continue }
            newest[id] = file
        }
        return FoundFiles(
            local: newest.values.sorted { $0.date > $1.date },
            placeholders: placeholders)
    }

    /// OneDrive/iCloud file that is listed but not downloaded to this Mac.
    nonisolated private static func isPlaceholder(_ url: URL) -> Bool {
        var info = stat()
        if lstat(url.path, &info) == 0, info.st_flags & 0x4000_0000 != 0 {  // SF_DATALESS
            return true
        }
        if let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
            .ubiquitousItemDownloadingStatus, status == .notDownloaded
        {
            return true
        }
        return false
    }
}
