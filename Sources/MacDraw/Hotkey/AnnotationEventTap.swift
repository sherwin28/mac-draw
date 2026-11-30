import AppKit
import ApplicationServices
import CoreGraphics
import Carbon.HIToolbox
import MacDrawCore

/// The outcome of installing the event tap.
enum EventTapResult: Equatable {
    /// The tap is installed and capturing key events.
    case started
    /// macOS refused to create the tap because this process is not trusted
    /// for Accessibility. The user has to re-grant the permission in
    /// 「系统设置 → 隐私与安全性 → 辅助功能」.
    case notTrusted
    /// macOS refused the tap for some other reason.
    case failed
}

/// Captures keyboard and scroll events system-wide while annotation mode is
/// active.
///
/// The overlay window is deliberately non-key (`canBecomeKey == false`) so it
/// never steals focus from the application being annotated. That also means
/// it never receives key events through the normal responder chain, so the
/// in-app shortcuts would never fire.
///
/// A `CGEventTap` solves this: it sits at the window-server level and sees
/// every event before it is dispatched, regardless of which application is
/// active. Events that match a shortcut are consumed (returning nil) so the
/// underlying application never sees them.
/// The class is `@unchecked Sendable` because the `CGEventTap` callback runs
/// on a separate run-loop thread. Its shared state is protected by
/// `bindingsLock`, and the public callbacks are only ever invoked on the
/// main thread via `DispatchQueue.main.async`.
final class AnnotationEventTap: @unchecked Sendable {

    /// Called when a shortcut key is pressed. Runs on the main thread.
    var onKey: ((KeyBinding) -> Void)?
    /// Called when the user scrolls with the Control modifier held.
    var onControlScroll: ((CGFloat) -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var mask: CGEventMask = 0

    /// Whether the tap is currently installed.
    private(set) var isActive = false

    /// The bindings currently in effect, copied into a thread-safe container
    /// so the tap callback can look them up synchronously.
    ///
    /// The callback runs on the tap's run loop thread and must return
    /// immediately, so it cannot hop to the main actor before deciding
    /// whether to consume the event.
    private let bindingsLock = NSLock()
    private var activeBindings: [(binding: KeyBinding, action: ShortcutAction)] = []

    /// Installs the tap and reports why it could not be created.
    ///
    /// Creating a session event tap requires the app to be trusted for
    /// Accessibility. Without that grant macOS returns a null tap and the
    /// in-app shortcuts silently stop working, so the failure is reported
    /// instead of being swallowed.
    @discardableResult
    func start(bindings: [(KeyBinding, ShortcutAction)]) -> EventTapResult {
        guard !isActive else { return .started }

        // Check the grant up front: it is by far the most common reason for
        // the tap to be refused, and it lets the UI explain the problem.
        guard Self.isTrustedForAccessibility else {
            NSLog("MacDraw: event tap refused — the app is not trusted for Accessibility")
            return .notTrusted
        }

        bindingsLock.lock()
        activeBindings = bindings.map { (binding: $0.0, action: $0.1) }
        bindingsLock.unlock()

        // Key down events, plus scroll wheel for Ctrl+scroll width control.
        mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.scrollWheel.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<AnnotationEventTap>.fromOpaque(refcon).takeUnretainedValue()

            if type == .keyDown {
                let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                var modifiers: UInt32 = 0
                let flags = event.flags
                if flags.contains(.maskCommand) { modifiers |= UInt32(cmdKey) }
                if flags.contains(.maskShift)   { modifiers |= UInt32(shiftKey) }
                if flags.contains(.maskAlternate) { modifiers |= UInt32(optionKey) }
                if flags.contains(.maskControl) { modifiers |= UInt32(controlKey) }

                let binding = KeyBinding(keyCode: UInt32(keyCode), modifiers: modifiers)

                if let action = tap.action(matching: binding) {
                    // Dispatch the action to the main thread and swallow the
                    // event so the underlying application never sees it.
                    DispatchQueue.main.async {
                        tap.onKey?(binding)
                    }
                    return nil
                }
            }

            if type == .scrollWheel {
                let flags = event.flags
                if flags.contains(.maskControl) {
                    let delta = event.getDoubleValueField(.scrollWheelEventDeltaAxis1)
                    DispatchQueue.main.async {
                        tap.onControlScroll?(CGFloat(delta))
                    }
                    // Consume it so the underlying app does not scroll.
                    return nil
                }
            }

            return Unmanaged.passUnretained(event)
        }

        let source = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )

        guard let source else {
            NSLog("MacDraw: failed to create event tap — accessibility permission is likely missing")
            return .failed
        }

        eventTap = source
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, source, 0)

        guard let runLoopSource else {
            NSLog("MacDraw: failed to create run loop source")
            return .failed
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: source, enable: true)
        isActive = true
        NSLog("MacDraw: annotation event tap started")
        return .started
    }

    /// Stops capturing events.
    func stop() {
        guard isActive else { return }

        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        eventTap = nil
        runLoopSource = nil
        isActive = false
        NSLog("MacDraw: annotation event tap stopped")
    }

    deinit {
        stop()
    }

    // MARK: - Accessibility permission

    /// Whether macOS trusts this process to create an event tap.
    ///
    /// The grant is recorded against the *designated requirement* of the
    /// binary that was on disk when the user clicked "Allow". Rebuilding and
    /// re-signing the app changes that requirement, which silently revokes
    /// the grant — see `Scripts/build-app.sh`.
    static var isTrustedForAccessibility: Bool {
        AXIsProcessTrusted()
    }

    /// Asks macOS to show the "grant Accessibility access" prompt.
    ///
    /// Returns the current trust state; the prompt itself is asynchronous, so
    /// the answer may still be `false` when this returns.
    @discardableResult
    static func requestAccessibilityTrust() -> Bool {
        // The key is the `kAXTrustedCheckOptionPrompt` global; it is spelled
        // out because the global itself is not concurrency-safe in Swift 6.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Opens the Accessibility pane of System Settings.
    static func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Looks up the action bound to a key combination.
    private func action(matching binding: KeyBinding) -> ShortcutAction? {
        bindingsLock.lock()
        defer { bindingsLock.unlock() }

        let relevant = UInt32(cmdKey | shiftKey | optionKey | controlKey)
        for entry in activeBindings {
            if entry.binding.keyCode == binding.keyCode,
               entry.binding.modifiers & relevant == binding.modifiers & relevant {
                return entry.action
            }
        }
        return nil
    }
}
