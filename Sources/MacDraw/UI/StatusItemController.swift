import AppKit
import SwiftUI
import Carbon.HIToolbox
import MacDrawCore

/// A menu bar item that shows the app is running and provides an
/// always-available way to enter annotation mode.
///
/// This matters because the app is an `.accessory` app: it has no Dock icon,
/// so without a status item the user has no indication it is running and no
/// fallback if the global hotkey fails to register.
@MainActor
final class StatusItemController {
    private var statusItem: NSStatusItem?
    private var hotKeyText: String = ""
    /// The hidden menu item that carries the permission warning.
    private var warningItem: NSMenuItem?

    init(
        hotKey: KeyBinding,
        onToggle: @escaping () -> Void,
        onSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        hotKeyText = hotKey.displayString

        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "pencil.tip.crop.circle",
                accessibilityDescription: "MacDraw"
            )
            button.image?.isTemplate = true
            button.toolTip = "MacDraw — 点击或按 \(hotKeyText) 开始标注"
        }

        let menu = NSMenu()

        let toggleItem = NSMenuItem(
            title: "进入标注模式",
            action: #selector(toggleAction),
            keyEquivalent: hotKey.baseCharacter.lowercased()
        )
        toggleItem.keyEquivalentModifierMask = hotKey.usesCommand
            ? [.command]
            : []
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        let hintItem = NSMenuItem(title: "全局快捷键：\(hotKeyText)", action: nil, keyEquivalent: "")
        hintItem.isEnabled = false
        menu.addItem(hintItem)

        // A slot for the permission warning, hidden until it is needed.
        let warning = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        warning.isEnabled = false
        warning.isHidden = true
        warningItem = warning
        menu.addItem(warning)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(settingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 MacDraw", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu

        // The menu item action must reach the controller; route it through a
        // stored closure.
        toggleHandler = onToggle
        settingsHandler = onSettings
        quitHandler = onQuit
    }

    private var toggleHandler: (() -> Void)?
    private var settingsHandler: (() -> Void)?
    private var quitHandler: (() -> Void)?

    @objc private func toggleAction() {
        toggleHandler?()
    }

    @objc private func settingsAction() {
        settingsHandler?()
    }

    @objc private func quitAction() {
        quitHandler?()
        NSApp.terminate(nil)
    }

    /// Updates the icon to reflect whether annotation mode is active.
    func setActive(_ active: Bool) {
        guard let button = statusItem?.button else { return }
        let symbol = active ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "MacDraw")
        button.image?.isTemplate = true
        button.toolTip = active ? "MacDraw — 标注模式进行中（点击退出）" : "MacDraw — 点击或按 \(hotKeyText) 开始标注"
    }

    /// Shows or hides the "shortcuts are unavailable" warning in the menu.
    ///
    /// The status item is the only thing the user sees outside annotation
    /// mode, so it is the right place to say that the in-app shortcuts are
    /// not going to work.
    func setPermissionWarning(_ warning: String?) {
        guard let warningItem else { return }
        warningItem.title = warning ?? ""
        warningItem.isHidden = warning == nil
    }
}
