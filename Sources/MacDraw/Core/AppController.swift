import AppKit
import SwiftUI
import Combine
import MacDrawCore

/// Why the in-app keyboard shortcuts are unavailable.
enum CaptureIssue: Equatable, Identifiable {
    /// macOS refuses to let the app create the event tap because the
    /// Accessibility permission is missing (or was revoked, which happens
    /// every time the app is rebuilt and re-signed).
    case accessibilityDenied
    /// The tap could not be created for some other reason.
    case tapFailed

    var id: String {
        switch self {
        case .accessibilityDenied: return "accessibilityDenied"
        case .tapFailed: return "tapFailed"
        }
    }

    /// The message shown in the toolbar.
    var message: String {
        switch self {
        case .accessibilityDenied:
            return "快捷键失效：缺少「辅助功能」权限"
        case .tapFailed:
            return "快捷键失效：系统拒绝创建按键捕获"
        }
    }

    /// The longer explanation, shown in the settings window.
    var detail: String {
        switch self {
        case .accessibilityDenied:
            return "标注模式的快捷键（Esc、颜色、形状等）通过系统级事件捕获实现，需要「辅助功能」权限。重新构建并签名后系统会撤销旧的授权，需要在「系统设置 → 隐私与安全性 → 辅助功能」中重新允许 MacDraw。"
        case .tapFailed:
            return "系统未能创建按键捕获。可以尝试在「系统设置 → 隐私与安全性 → 辅助功能」中重新允许 MacDraw，然后重新进入标注模式。"
        }
    }
}

/// The banner shown at the top of the toolbar.
///
/// It lives in its own object so the toolbar view can observe it without
/// holding a reference back to the app controller.
@MainActor
final class ToolbarBanner: ObservableObject {
    /// Set when the in-app keyboard shortcuts cannot be captured.
    @Published var issue: CaptureIssue?
    /// A transient message, e.g. the result of a save.
    @Published var message: String?
}

/// Coordinates the overlay window, the toolbar, and the global hotkey.
@MainActor
final class AppController: ObservableObject {
    @Published var isAnnotationMode = false
    /// Whether the floating toolbar is visible. Annotation works with the
    /// toolbar hidden, so it starts hidden and is toggled with ⌘2.
    @Published var showToolbar = false

    /// The banner state shown at the top of the toolbar.
    let banner = ToolbarBanner()

    /// A transient message for the user, e.g. the result of a save.
    ///
    /// It clears itself after a few seconds so the toolbar does not keep a
    /// stale banner around.
    var statusMessage: String? {
        get { banner.message }
        set {
            banner.message = newValue
            statusMessageClear?.cancel()
            statusMessageClear = nil
            guard newValue != nil else { return }
            statusMessageClear = Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled else { return }
                self?.banner.message = nil
            }
        }
    }

    /// Set when the in-app keyboard shortcuts cannot be captured.
    var captureIssue: CaptureIssue? {
        get { banner.issue }
        set { banner.issue = newValue }
    }

    let document = AnnotationDocument()
    let settings = ToolSettings()
    let preferences = AppPreferences()

    private var overlayWindow: OverlayWindow?
    private var toolbarWindow: NSWindow?
    private var settingsWindow: NSWindow?
    /// Backs the permission row of the settings window.
    private var settingsModel: SettingsViewModel?
    /// Polls the permission state while the settings window is open.
    private var settingsTimer: Timer?
    /// Cancels the pending auto-clear of the transient message.
    private var statusMessageClear: Task<Void, Never>?
    private var statusItem: StatusItemController?
    private let hotkeyManager = GlobalHotkeyManager()
    /// Captures in-app shortcuts system-wide while annotation mode is active.
    private let eventTap = AnnotationEventTap()
    private var cancellables = Set<AnyCancellable>()
    /// Subscriptions that only live for the duration of one annotation
    /// session. They are torn down when the mode is exited.
    private var sessionCancellables = Set<AnyCancellable>()
    /// Polls the Accessibility grant so that authorising the app while
    /// annotation mode is active takes effect immediately.
    private var trustTimer: Timer?
    /// Translates in-app key presses into annotation actions.
    private lazy var shortcutHandler: ShortcutHandler = {
        let handler = ShortcutHandler(
            preferences: preferences,
            settings: settings,
            document: document
        )
        handler.onExit = { [weak self] in self?.exitAnnotationMode() }
        handler.onToggleToolbar = { [weak self] in self?.toggleToolbar() }
        return handler
    }()

    /// The global hotkey currently in use. It is re-read from the
    /// preferences whenever the user changes it, so the menu, the status item
    /// and the Carbon registration always agree.
    private var currentHotKey: KeyBinding {
        preferences.binding(for: .toggleAnnotationMode) ?? KeyBinding(
            keyCode: GlobalHotkeyManager.defaultHotKey.keyCode,
            modifiers: GlobalHotkeyManager.defaultHotKey.modifiers
        )
    }

    func start() {
        registerHotkey()
        observeDocument()
        buildMenu()
        buildStatusItem()
        syncLaunchAtLogin()
        refreshCaptureIssue()
        observeBanner()
        NSLog("MacDraw: startup complete")
    }

    /// Keeps the toolbar window sized so the warning banner is never
    /// clipped away.
    private func observeBanner() {
        banner.$issue
            .sink { [weak self] issue in
                self?.resizeToolbar(forIssue: issue)
                self?.updateStatusItemWarning()
            }
            .store(in: &cancellables)
    }

    // MARK: - Accessibility permission

    /// Re-reads the Accessibility grant and updates the issue banner.
    ///
    /// The grant can be revoked behind the app's back — most importantly by
    /// rebuilding and re-signing the bundle, because macOS records the grant
    /// against the binary's designated requirement.
    func refreshCaptureIssue() {
        guard !isAnnotationMode else { return }
        let trusted = AnnotationEventTap.isTrustedForAccessibility
        captureIssue = trusted ? nil : .accessibilityDenied
        refreshSettingsState()

        // Ask macOS to show the permission prompt. The system only displays
        // it once per app, so this is safe to call on every launch and saves
        // the user from hunting for the setting themselves.
        if !trusted {
            AnnotationEventTap.requestAccessibilityTrust()
            startTrustPolling()
        }
    }

    /// Asks macOS to show the "grant Accessibility access" prompt.
    func requestAccessibilityPermission() {
        let trusted = AnnotationEventTap.requestAccessibilityTrust()
        if !trusted {
            // macOS only shows the system prompt once per app, so send the
            // user straight to the pane where the app can be toggled.
            AnnotationEventTap.openAccessibilitySettings()
        }
        refreshSettingsState()
    }

    /// Opens the Accessibility pane of System Settings.
    func openAccessibilitySettings() {
        AnnotationEventTap.openAccessibilitySettings()
    }

    /// Watches the grant so that authorising the app takes effect without a
    /// restart.
    private func startTrustPolling() {
        guard trustTimer == nil else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollTrustState()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        trustTimer = timer
    }

    private func stopTrustPolling() {
        trustTimer?.invalidate()
        trustTimer = nil
    }

    /// Re-checks the grant and applies whatever changed.
    private func pollTrustState() {
        let trusted = AnnotationEventTap.isTrustedForAccessibility

        if trusted, captureIssue != nil {
            captureIssue = nil
            statusMessage = "辅助功能权限已恢复，快捷键可用"
            if isAnnotationMode {
                eventTap.stop()
                startEventTap()
            }
        } else if !trusted, captureIssue == nil {
            captureIssue = .accessibilityDenied
        }

        // Only keep polling while there is something to watch.
        if captureIssue == nil && !isAnnotationMode {
            stopTrustPolling()
        }
    }

    /// Keeps the stored preference in sync with the system's actual login
    /// item state, which the user can change outside the app.
    private func syncLaunchAtLogin() {
        let actual = LaunchAtLoginController.isEnabled
        if preferences.launchAtLogin != actual {
            preferences.launchAtLogin = actual
        }
    }

    /// Mirrors the permission warning into the status item menu.
    private func updateStatusItemWarning() {
        statusItem?.setPermissionWarning(
            captureIssue == nil ? nil : "⚠️ 标注模式快捷键不可用（缺少辅助功能权限）"
        )
    }

    /// The menu bar item gives the user a visible indication that the app is
    /// running, plus a fallback way to enter annotation mode if the global
    /// hotkey is taken by another application.
    private func buildStatusItem() {
        let item = StatusItemController(
            hotKey: currentHotKey,
            onToggle: { [weak self] in self?.toggleAnnotationMode() },
            onSettings: { [weak self] in self?.showSettings() },
            onQuit: { [weak self] in self?.exitAnnotationMode() }
        )
        statusItem = item
    }

    // MARK: - Hotkey

    private func registerHotkey() {
        let binding = currentHotKey
        let registered = hotkeyManager.register(
            hotKey: GlobalHotkeyManager.HotKey(keyCode: binding.keyCode, modifiers: binding.modifiers)
        ) {
            Task { @MainActor in
                self.toggleAnnotationMode()
            }
        }
        if !registered {
            statusMessage = "全局快捷键注册失败（可能与其他应用冲突）"
        }
    }

    /// Installs the event tap that captures in-app shortcuts.
    private func startEventTap() {
        // Only the in-app actions are tapped; the global toggle hotkey is
        // handled separately by Carbon and would otherwise fire twice.
        let bindings: [(KeyBinding, ShortcutAction)] = preferences.bindings
            .filter { !$0.key.isGlobal }
            .map { ($0.value, $0.key) }

        eventTap.onKey = { [weak self] binding in
            guard let self else { return }
            // Re-resolve the action from the binding: the user may have
            // rebound it since the tap was installed.
            if let action = self.preferences.action(matching: binding) {
                self.shortcutHandler.perform(action)
            }
        }

        eventTap.onControlScroll = { [weak self] delta in
            guard let self else { return }
            // A scroll of one line is roughly 10 points of delta; scale so a
            // single notch changes the width by a sensible step.
            let step = delta / 10
            self.shortcutHandler.adjustLineWidth(by: -step)
        }

        switch eventTap.start(bindings: bindings) {
        case .started:
            captureIssue = nil
        case .notTrusted:
            captureIssue = .accessibilityDenied
            statusMessage = "无法捕获快捷键：请在「系统设置 → 隐私与安全性 → 辅助功能」中允许 MacDraw"
        case .failed:
            captureIssue = .tapFailed
            statusMessage = "无法捕获快捷键：系统拒绝了按键捕获，请重新授权 MacDraw"
        }
    }

    /// Re-registers the global hotkey after the user changes it in Settings.
    func hotkeyDidChange() {
        registerHotkey()
        rebuildStatusItem()
    }

    private func rebuildStatusItem() {
        statusItem = nil
        buildStatusItem()
    }

    // MARK: - Annotation mode

    func toggleAnnotationMode() {
        isAnnotationMode ? exitAnnotationMode() : enterAnnotationMode()
    }

    func enterAnnotationMode() {
        guard !isAnnotationMode else { return }

        // Every session starts from a clean slate: no board background, the
        // default red pen and the pen tool. A board chosen in a previous
        // session (or via the W/K shortcuts) does not carry over.
        settings.boardStyle = .none
        settings.color = InkColor.palette[0]  // red
        settings.tool = .pen

        createOverlayWindow()

        isAnnotationMode = true
        overlayWindow?.makeKeyAndOrderFront(nil)
        if showToolbar {
            showToolbarWindow()
        }
        statusItem?.setActive(true)

        // The overlay is deliberately non-key, so in-app shortcuts need a
        // window-server level event tap to be received.
        startEventTap()
        startTrustPolling()

        // Keep the overlay sized to the screens when they change.
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.overlayWindow?.coverAllScreens()
                    self?.positionToolbar()
                }
            }
            .store(in: &sessionCancellables)
    }

    /// Shows or hides the floating toolbar. Annotation keeps working while
    /// the toolbar is hidden, so this is purely a convenience for users who
    /// find the panel in the way.
    func toggleToolbar() {
        showToolbar.toggle()
        if showToolbar {
            showToolbarWindow()
        } else {
            toolbarWindow?.orderOut(nil)
        }
    }

    /// Brings the toolbar window on screen, creating it on first use.
    private func showToolbarWindow() {
        if toolbarWindow == nil {
            createToolbarWindow()
        }
        toolbarWindow?.orderFrontRegardless()
    }

    func exitAnnotationMode() {
        guard isAnnotationMode else { return }

        isAnnotationMode = false
        showToolbar = false
        statusItem?.setActive(false)
        eventTap.stop()
        // Keep the trust polling alive while there is still a permission
        // problem to watch; otherwise let it stop.
        if captureIssue == nil {
            stopTrustPolling()
        }

        overlayWindow?.orderOut(nil)
        toolbarWindow?.orderOut(nil)

        overlayWindow = nil
        toolbarWindow = nil

        document.clearAll()
        // Only the per-session subscriptions are torn down. The document
        // observer lives for the whole app lifetime — clearing it here used
        // to stop the canvas from redrawing after the first session.
        sessionCancellables.removeAll()
    }

    // MARK: - Windows

    private func createOverlayWindow() {
        guard overlayWindow == nil else { return }

        let window = OverlayWindow(contentRect: .zero)
        window.makeTransparent()

        let content = CanvasView(
            document: document,
            settings: settings,
            preferences: preferences,
            shortcutHandler: shortcutHandler,
            onTextRequested: { [weak self] point in
                self?.promptForText(at: point)
            }
        )
        window.contentView = NSHostingView(rootView: content)

        window.coverAllScreens()
        overlayWindow = window
    }

    private func createToolbarWindow() {
        guard toolbarWindow == nil else { return }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 240),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = "MacDraw 标注工具栏"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let toolbar = ToolbarView(
            settings: settings,
            document: document,
            banner: banner,
            onExit: { [weak self] in self?.exitAnnotationMode() },
            onClear: { [weak self] in self?.document.clearAll() },
            onUndo: { [weak self] in self?.document.undo() },
            onRedo: { [weak self] in self?.document.redo() },
            onSave: { [weak self] in self?.saveCapture() },
            onSettings: { [weak self] in self?.showSettings() },
            onRequestAccessibility: { [weak self] in self?.requestAccessibilityPermission() },
            preferences: preferences
        )
        window.contentView = NSHostingView(rootView: toolbar)
        window.setContentSize(NSSize(width: 300, height: toolbarHeight(forIssue: captureIssue)))

        toolbarWindow = window
        positionToolbar()
        NSLog("MacDraw: toolbar frame \(window.frame)")
    }

    /// The height the toolbar needs for the given warning state.
    private func toolbarHeight(forIssue issue: CaptureIssue?) -> CGFloat {
        issue == nil ? 250 : 292
    }

    /// Resizes the toolbar so that the banner has room.
    private func resizeToolbar(forIssue issue: CaptureIssue?) {
        guard let toolbarWindow else { return }
        let height = toolbarHeight(forIssue: issue)
        guard abs(toolbarWindow.frame.height - height) > 1 else { return }
        toolbarWindow.setContentSize(NSSize(width: 300, height: height))
        positionToolbar()
    }

    /// Opens the settings window, creating it on first use.
    func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "MacDraw 设置"
            window.isReleasedWhenClosed = false
            window.center()

            let model = SettingsViewModel()
            settingsModel = model

            let view = SettingsView(
                preferences: preferences,
                model: model,
                onHotkeyChanged: { [weak self] in self?.hotkeyDidChange() },
                onRequestAccessibility: { [weak self] in self?.requestAccessibilityPermission() },
                onOpenAccessibilitySettings: { [weak self] in self?.openAccessibilitySettings() }
            )
            window.contentView = NSHostingView(rootView: view)
            settingsWindow = window
            startSettingsPolling()
        }

        refreshSettingsState()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Pushes the current permission state into the settings window.
    private func refreshSettingsState() {
        guard let model = settingsModel else { return }
        model.isTrustedForAccessibility = AnnotationEventTap.isTrustedForAccessibility
        model.captureIssue = captureIssue
    }

    /// Keeps the permission row in the settings window up to date, so the
    /// state flips as soon as the user answers the system prompt.
    private func startSettingsPolling() {
        settingsTimer?.invalidate()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSettingsState()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        settingsTimer = timer
    }

    private func positionToolbar() {
        guard let toolbarWindow, let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = toolbarWindow.frame.size
        let origin = CGPoint(
            x: visible.midX - size.width / 2,
            y: visible.minY + 60
        )
        toolbarWindow.setFrameOrigin(origin)
    }

    // MARK: - Text tool

    private func promptForText(at point: CGPoint) {
        let alert = NSAlert()
        alert.messageText = "输入文字"
        alert.informativeText = "输入要标注的文字内容"
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = textField
        alert.window.initialFirstResponder = textField

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()

        guard response == .alertFirstButtonReturn else { return }
        let text = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        var stroke = Stroke(
            tool: .text,
            color: settings.currentNSColor,
            lineWidth: settings.lineWidth
        )
        stroke.start = point
        stroke.text = text
        stroke.fontSize = max(18, settings.lineWidth * 6)

        document.beginStroke(stroke)
        document.commitCurrentStroke()
    }

    // MARK: - Save

    private func saveCapture() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "标注截图.png"

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        guard let image = renderStrokesToImage() else {
            statusMessage = "保存失败：无法渲染图像"
            return
        }

        do {
            guard let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                statusMessage = "保存失败：无法编码 PNG"
                return
            }
            try png.write(to: url)
            statusMessage = "已保存到 \(url.lastPathComponent)"
        } catch {
            statusMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    /// Renders the strokes onto a transparent image the size of the overlay.
    private func renderStrokesToImage() -> NSImage? {
        guard let overlayWindow else { return nil }
        let size = overlayWindow.frame.size

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width),
            pixelsHigh: Int(size.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx

        ctx.cgContext.clear(CGRect(origin: .zero, size: size))
        for stroke in document.strokes {
            StrokeRenderer.draw(stroke: stroke, in: ctx.cgContext)
        }

        NSGraphicsContext.restoreGraphicsState()
        return NSImage(size: size)
    }

    // MARK: - Menu

    private func buildMenu() {
        let mainMenu = NSMenu()

        // Application menu.
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()

        let settingsItem = NSMenuItem(
            title: "设置…",
            action: #selector(showSettingsAction),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)

        appMenu.addItem(.separator())

        appMenu.addItem(
            withTitle: "退出 MacDraw",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Control menu.
        let controlMenuItem = NSMenuItem()
        let controlMenu = NSMenu(title: "控制")
        let toggle = NSMenuItem(
            title: "进入/退出标注模式",
            action: #selector(toggleAnnotationModeAction),
            keyEquivalent: GlobalHotkeyManager.keyName(for: currentHotKey.keyCode).lowercased()
        )
        toggle.keyEquivalentModifierMask = currentHotKey.usesCommand
            ? [.command]
            : []
        controlMenu.addItem(toggle)
        controlMenuItem.submenu = controlMenu
        mainMenu.addItem(controlMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func toggleAnnotationModeAction() {
        toggleAnnotationMode()
    }

    @objc private func showSettingsAction() {
        showSettings()
    }

    // MARK: - Document observation

    private func observeDocument() {
        document.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.overlayWindow?.contentView?.needsDisplay = true
                }
            }
            .store(in: &cancellables)
    }
}
