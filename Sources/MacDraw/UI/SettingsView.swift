import SwiftUI
import AppKit
import MacDrawCore

/// Holds the transient state of the settings window.
///
/// A separate observable object is used instead of SwiftUI's `@State`,
/// because the `@State` macro needs the `SwiftUIMacros` plugin, which is
/// not present in a Command Line Tools-only installation.
@MainActor
final class SettingsViewModel: ObservableObject {
    /// The action whose shortcut is currently being recorded, if any.
    @Published var recordingAction: ShortcutAction?
    /// Message shown when changing the login item fails.
    @Published var launchError: String?
    /// Whether macOS currently trusts the app for Accessibility.
    @Published var isTrustedForAccessibility = false
    /// Why the in-app shortcuts are unavailable, if they are.
    @Published var captureIssue: CaptureIssue?

    init() {}
}

/// The settings window: customisable shortcuts, launch-at-login and board style.
struct SettingsView: View {
    @ObservedObject var preferences: AppPreferences
    @ObservedObject var model: SettingsViewModel
    var onHotkeyChanged: () -> Void
    var onRequestAccessibility: () -> Void
    var onOpenAccessibilitySettings: () -> Void

    var body: some View {
        TabView {
            shortcutSettings
                .tabItem { Label("快捷键", systemImage: "keyboard") }
            generalSettings
                .tabItem { Label("通用", systemImage: "gearshape") }
        }
        .frame(width: 560, height: 500)
    }

    // MARK: - Shortcuts

    private var shortcutSettings: some View {
        VStack(spacing: 0) {
            List {
                Section {
                    ForEach(ShortcutAction.allCases) { action in
                        shortcutRow(action)
                    }
                } header: {
                    Text("快捷键")
                } footer: {
                    Text("点击右侧按键区域后，直接按下想要的组合键即可修改。按 Esc 取消。\n标注模式下，表格内的快捷键才会生效；「切换标注模式」是全局快捷键，任何时候都可用。")
                        .font(.system(size: 11))
                }
            }
            .listStyle(.inset)

            Divider()

            HStack {
                Button("恢复默认") {
                    preferences.resetToDefaults()
                    onHotkeyChanged()
                }
                Spacer()
                Button("关闭") {
                    NSApp.keyWindow?.close()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
    }

    private func shortcutRow(_ action: ShortcutAction) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                if action.isGlobal {
                    Text("全局快捷键")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            HotkeyField(
                isRecording: model.recordingAction == action,
                currentBinding: preferences.binding(for: action),
                onBeginRecording: {
                    model.recordingAction = (model.recordingAction == action) ? nil : action
                },
                onRecorded: { binding in
                    if let binding {
                        preferences.setBinding(binding, for: action)
                        onHotkeyChanged()
                    }
                    model.recordingAction = nil
                }
            )
        }
        .padding(.vertical, 2)
    }

    // MARK: - General

    private var generalSettings: some View {
        Form {
            Section("权限") {
                LabeledContent(
                    "辅助功能",
                    value: model.isTrustedForAccessibility ? "已授权" : "未授权"
                )

                if !model.isTrustedForAccessibility {
                    Text(model.captureIssue?.detail
                        ?? "标注模式的快捷键通过系统级事件捕获实现，需要「辅助功能」权限。")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack {
                        Button("请求授权", action: onRequestAccessibility)
                        Button("打开系统设置", action: onOpenAccessibilitySettings)
                    }
                }

                Text("重新构建并签名 MacDraw 会让系统撤销旧的授权，需要在这里重新允许一次。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("启动") {
                Toggle("登录时自动启动", isOn: Binding(
                    get: { preferences.launchAtLogin },
                    set: { newValue in
                        if let error = LaunchAtLoginController.setEnabled(newValue) {
                            model.launchError = error
                            preferences.launchAtLogin = LaunchAtLoginController.isEnabled
                        } else {
                            preferences.launchAtLogin = newValue
                            model.launchError = nil
                        }
                    }
                ))

                if let error = model.launchError {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("需要将 MacDraw 放在「应用程序」文件夹中，macOS 才允许注册登录项。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Section("关于") {
                LabeledContent("版本", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
                LabeledContent("标识符", value: Bundle.main.bundleIdentifier ?? "—")
            }
        }
        .formStyle(.grouped)
        .frame(height: 430)
    }
}

/// A button that records the next key press as a shortcut.
///
/// Implemented with an `NSViewRepresentable` because it needs raw
/// `NSEvent` access to capture arbitrary combinations reliably.
struct HotkeyField: NSViewRepresentable {
    let isRecording: Bool
    let currentBinding: KeyBinding?
    let onBeginRecording: () -> Void
    let onRecorded: (KeyBinding?) -> Void

    func makeNSView(context: Context) -> HotkeyRecorderView {
        let view = HotkeyRecorderView()
        view.onBeginRecording = onBeginRecording
        view.onRecorded = onRecorded
        return view
    }

    func updateNSView(_ nsView: HotkeyRecorderView, context: Context) {
        nsView.onBeginRecording = onBeginRecording
        nsView.onRecorded = onRecorded
        nsView.isRecording = isRecording
        nsView.currentBinding = currentBinding
        nsView.needsDisplay = true
    }
}

/// The AppKit view that captures key presses.
final class HotkeyRecorderView: NSView {
    var onBeginRecording: (() -> Void)?
    var onRecorded: ((KeyBinding?) -> Void)?
    var isRecording = false
    var currentBinding: KeyBinding?

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 100, height: 26) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 26).isActive = true
        widthAnchor.constraint(greaterThanOrEqualToConstant: 100).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onBeginRecording?()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }

        // Modifier-only presses are not a complete shortcut.
        if event.type == .flagsChanged {
            return
        }

        // Escape cancels.
        let plainModifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 && plainModifiers.isEmpty {
            onRecorded?(nil)
            return
        }

        onRecorded?(KeyBinding(event: event))
    }

    override func draw(_ dirtyRect: NSRect) {
        let text: String
        if isRecording {
            text = "按下组合键…"
        } else {
            text = currentBinding?.displayString ?? "未设置"
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]

        let size = text.size(withAttributes: attributes)
        let origin = NSPoint(
            x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2
        )
        text.draw(at: origin, withAttributes: attributes)
    }
}
