import SwiftData
import SwiftUI

/// Organisation build: which company dictionaries are loaded (name, version), a direct
/// „Aktualisieren“ when a newer version is available, and a link to the settings tab.
struct OrgCompanyDictionaryBanner: View {
    @ObservedObject private var companyDictionary = OrgCompanyDictionary.shared
    @AppStorage(OrgCompanyDictionary.enabledKey) private var isEnabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "building.2")
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                if companyDictionary.entries.isEmpty {
                    Button("Firmenwörterbuch importieren …") { companyDictionary.showImportPanel() }
                        .buttonStyle(.link)
                }
                Button("Verwalten …") { MainWindowNavigation.shared.openCompanyDictionarySettings() }
                    .buttonStyle(.link)
            }

            ForEach(companyDictionary.entries) { entry in
                HStack(spacing: 8) {
                    Circle()
                        .fill(entry.isEnabled && isEnabled ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 7, height: 7)
                    Text(entry.displayName)
                        .font(.system(size: 13, weight: .medium))
                    Text("Stand \(entry.versionText)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    if !entry.isEnabled {
                        Text("ausgeschaltet")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if let update = companyDictionary.updates[entry.id] {
                        Text("Neuere Version vom \(update.date.formatted(date: .numeric, time: .omitted))")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                        Button("Aktualisieren") { companyDictionary.applyUpdate(for: entry) }
                            .buttonStyle(.link)
                    }
                }
                .help(entry.summary)
            }

            if let message = companyDictionary.lastMessage {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.Surface.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppTheme.Border.control.opacity(0.16), lineWidth: 1)
        )
    }

    private var title: String {
        if companyDictionary.entries.isEmpty { return "Kein Firmenwörterbuch geladen" }
        if !isEnabled { return "Firmenwörterbücher (ausgeschaltet)" }
        return companyDictionary.entries.count == 1 ? "Firmenwörterbuch geladen" : "Firmenwörterbücher geladen"
    }
}

/// Organisation build: import and export of all dictionaries from the dictionary page.
struct OrgDictionaryTransferMenu: View {
    @Environment(\.modelContext) private var modelContext
    @ObservedObject private var companyDictionary = OrgCompanyDictionary.shared

    var body: some View {
        Menu {
            Button("Firmenwörterbuch importieren …") { companyDictionary.showImportPanel() }
            Divider()
            Section("Exportieren") {
                Button("Eigene Einträge …") { companyDictionary.exportOwnEntries(from: modelContext) }
                ForEach(companyDictionary.entries) { entry in
                    Button("„\(entry.displayName)“ …") { companyDictionary.exportEntry(entry) }
                }
                Button("Alle zusammen (ohne Dubletten) …") { companyDictionary.exportEverything(from: modelContext) }
            }
            Divider()
            Button("Firmenwörterbücher verwalten …") { MainWindowNavigation.shared.openCompanyDictionarySettings() }
        } label: {
            Image(systemName: "square.and.arrow.up.on.square")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Wörterbücher importieren und exportieren")
    }
}
