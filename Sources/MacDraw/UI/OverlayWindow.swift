import AppKit
import SwiftUI

/// A borderless, non-activating window that floats above every other application.
///
/// Key behaviours that make ZoomIt-style annotation possible:
/// - `.borderless` so there is no title bar or traffic lights.
/// - `.nonactivatingPanel` so clicking the overlay does not activate our app
///   or pull focus away from the application being annotated.
/// - `level = .screenSaver` so it sits above normal application windows.
/// - `collectionBehavior` allows it to follow the user across Spaces and
///   remain visible over full-screen apps.
final class OverlayWindow: NSWindow {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none

        // Float above all ordinary windows.
        level = .screenSaver

        // Show on every Space, over full-screen apps, and stay put when
        // Spaces are switched.
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        // Never become the key window: the user keeps working in the app
        // underneath while annotating.
    }

    /// The overlay must never take focus away from the app being annotated.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// In-app shortcuts (ZoomIt-style) are delivered as key events, so the
    /// canvas needs to become the first responder when the overlay appears.
    ///
    /// `canBecomeKey` stays false so the window never takes application-level
    /// focus; only the responder chain within the overlay changes.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        true
    }

    override func keyDown(with event: NSEvent) {
        // Swallow key presses so they reach the underlying application.
        super.keyDown(with: event)
    }

    /// Recomputes the union of all screen frames and resizes to match.
    ///
    /// The full `frame` is used rather than the `visibleFrame`: the visible
    /// frame excludes the menu bar and the Dock, so using it would leave an
    /// untouchable strip along the screen edges — the Dock side of a
    /// left-docked display is 52pt wide, and the menu bar is another 30pt
    /// across the top. Those strips could not be annotated on.
    ///
    /// The union is a single rectangle, so any gap between two displays of
    /// different heights is covered as well. That is harmless: the overlay is
    /// transparent and the gap is not on a screen anyway.
    func coverAllScreens() {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        var union = screens[0].frame
        for screen in screens.dropFirst() {
            union = union.union(screen.frame)
        }

        setFrame(union, display: true)
        NSLog("MacDraw: overlay covers \(union)")
    }

    /// Applies a transparent, click-through-friendly appearance.
    func makeTransparent() {
        isOpaque = false
        backgroundColor = .clear
        // Allows the SwiftUI canvas beneath to show the desktop through.
        hasShadow = false
    }
}
