import AppKit

/// Explicit entry point.
///
/// A `@main` attribute on an `NSApplicationDelegate` does **not** work as
/// expected: the compiler synthesises a `main()` that never calls
/// `NSApplicationMain`, so the run loop never starts and
/// `applicationDidFinishLaunching` is never invoked. In a file named
/// `main.swift` the top-level code below is the real entry point, which is
/// the reliable way to bootstrap an AppKit app.
let applicationDelegate = AppDelegate()

let app = NSApplication.shared
app.delegate = applicationDelegate
// Accessory apps have no Dock icon, but a main menu must still exist for
// standard AppKit behaviour (and for the app menu to be reachable).
app.setActivationPolicy(.accessory)
app.run()
