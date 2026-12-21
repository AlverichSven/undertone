import Cocoa
import SwiftUI
import UniformTypeIdentifiers

class AppDelegate: NSObject, NSApplicationDelegate {
    weak var menuBarManager: MenuBarManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarManager?.applyActivationPolicy()
        if OrgEdition.isEnabled {
            Task { @MainActor in
                OrgGuidance.shared.start()
                // Also when Undertone starts at login without its main window.
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                OrgGuidance.shared.presentLaunchGuidanceIfNeeded()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let menuBarManager, !menuBarManager.isMenuBarOnly {
            if WindowManager.shared.currentMainWindow() != nil {
                WindowManager.shared.showMainWindow()
                return false
            }

            WindowManager.shared.prepareForUserRequestedMainWindow()
            NotificationCenter.default.post(name: .showMainWindowRequested, object: nil)
            return false
        }

        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // Stash URL when app cold-starts to avoid spawning a new window/tab
    var pendingOpenFileURL: URL?

    func application(_ application: NSApplication, open urls: [URL]) {
        // Organisation build: "Open with Undertone" / drop on the Dock icon loads the company dictionary.
        let dictionaries = OrgEdition.isEnabled ? urls.filter(OrgCompanyDictionary.isDictionaryFile) : []
        if !dictionaries.isEmpty {
            Task { @MainActor in
                let loaded = dictionaries.filter { OrgCompanyDictionary.shared.importFile(at: $0) }.count
                if loaded > 0 {
                    NotificationManager.shared.showNotification(
                        title: loaded == 1 ? "Firmenwörterbuch geladen" : "\(loaded) Firmenwörterbücher geladen",
                        type: .success)
                } else {
                    NotificationManager.shared.showNotification(
                        title: "Firmenwörterbuch konnte nicht gelesen werden", type: .error)
                }
            }
            return
        }

        // Organisation build: "Open with Undertone" / drop on the Dock icon installs a model package.
        if OrgEdition.isEnabled,
            let package = urls.first(where: {
                $0.pathExtension.lowercased() == "zip"
                    && $0.lastPathComponent.hasPrefix(OrgEdition.modelPackagePrefix)
            })
        {
            Task { @MainActor in
                let installer = OrgModelArchiveInstaller.shared
                // Never replace a model that is already set up (it may be in use).
                if let manager = installer.fluidAudioModelManager,
                    OrgModelSetup.isReady(fluidAudioModelManager: manager)
                {
                    return
                }
                installer.installPackage(at: package)
            }
            return
        }

        guard let url = urls.first(where: { SupportedMedia.isSupported(url: $0) }) else {
            return
        }

        if let menuBarManager {
            menuBarManager.activateForPresentedWindow()
        } else {
            AppPresentationPolicy.activateForUserFacingWindow()
        }

        if WindowManager.shared.currentMainWindow() == nil {
            // Cold start: do NOT create a window here to avoid extra window/tab.
            // Defer to SwiftUI's main window scene and let ContentView process this later.
            pendingOpenFileURL = url
            WindowManager.shared.prepareForUserRequestedMainWindow()
            NotificationCenter.default.post(name: .showMainWindowRequested, object: nil)
        } else {
            // Running: focus current window and route in-place to Transcribe Audio
            WindowManager.shared.showMainWindow()
            NotificationCenter.default.post(
                name: .navigateToDestination, object: nil, userInfo: ["destination": "Transcribe Audio"])
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .openFileForTranscription, object: nil, userInfo: ["url": url])
            }
        }
    }
}
