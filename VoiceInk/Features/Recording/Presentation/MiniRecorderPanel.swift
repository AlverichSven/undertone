import AppKit
import os

final class MiniRecorderPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "MiniRecorderPanel")

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configurePanel()
        if OrgEdition.isEnabled {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(panelDidMove),
                name: NSWindow.didMoveNotification,
                object: self
            )
        }
    }

    @objc private func panelDidMove(_ notification: Notification) {
        guard !isPlacingProgrammatically, let screen else { return }
        OrgRecorderLayout.rememberPosition(of: frame, on: screen)
    }

    /// True while `show` places the window, so only moves by the user are remembered.
    private var isPlacingProgrammatically = false

    private func configurePanel() {
        isFloatingPanel = true
        canHide = false
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovable = true
        isMovableByWindowBackground = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
    }

    /// Returns `nil` when there is no screen at all, so callers can skip showing the panel
    /// instead of placing it at the global origin.
    static func calculateWindowMetrics(
        size: NSSize? = nil,
        screen: NSScreen? = nil
    ) -> NSRect? {
        guard let screen = screen ?? RecorderScreenResolver.resolve() else { return nil }

        // Host stays large enough for assistant output; SwiftUI controls the visible mini width.
        let padding: CGFloat = 24

        // Undertone: width follows the screen (or the user's choice), position is remembered
        // (see `OrgRecorderLayout`).
        if size == nil && OrgEdition.isEnabled {
            return OrgRecorderLayout.windowFrame(on: screen, bottomPadding: padding)
        }
        let size = size ?? NSSize(width: 540, height: 430)

        let visibleFrame = screen.visibleFrame
        let centerX = visibleFrame.midX
        let xPosition = centerX - (size.width / 2)
        let yPosition = visibleFrame.minY + padding

        return NSRect(
            x: xPosition,
            y: yPosition,
            width: size.width,
            height: size.height
        )
    }

    @discardableResult
    func show(on screen: NSScreen? = nil) -> Bool {
        guard let metrics = MiniRecorderPanel.calculateWindowMetrics(screen: screen) else {
            logger.error("Mini panel show skipped: no screen available")
            return false
        }

        isPlacingProgrammatically = true
        setFrame(metrics, display: true)
        orderFrontRegardless()
        isPlacingProgrammatically = false

        logger.notice(
            "Mini panel frame=\(NSStringFromRect(self.frame), privacy: .public) screens=\(NSScreen.screens.count, privacy: .public) onActiveSpace=\(self.isOnActiveSpace, privacy: .public)"
        )
        return true
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        logger.debug("Mini panel deallocated")
    }
}
