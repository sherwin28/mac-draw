import SwiftUI
import MacDrawCore

/// The floating toolbar that appears when annotation mode is active.
struct ToolbarView: View {
    @ObservedObject var settings: ToolSettings
    @ObservedObject var document: AnnotationDocument
    @ObservedObject var banner: ToolbarBanner
    var onExit: () -> Void
    var onClear: () -> Void
    var onUndo: () -> Void
    var onRedo: () -> Void
    var onSave: () -> Void
    var onSettings: () -> Void
    var onRequestAccessibility: () -> Void
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        VStack(spacing: 10) {
            // Warning / status banner. Without it the user has no way of
            // telling that the shortcuts are broken.
            if banner.issue != nil || banner.message != nil {
                bannerView
            }

            // Tool row.
            HStack(spacing: 6) {
                ForEach(ToolKind.allCases) { tool in
                    ToolButton(
                        tool: tool,
                        isSelected: settings.tool == tool,
                        action: { settings.tool = tool }
                    )
                }
            }

            Divider().frame(width: 200)

            // Colour row.
            HStack(spacing: 8) {
                ForEach(InkColor.palette) { ink in
                    ColorSwatch(
                        ink: ink,
                        isSelected: settings.color.id == ink.id,
                        action: { settings.color = ink }
                    )
                }
            }

            // Width slider.
            HStack(spacing: 10) {
                Image(systemName: "lineweight")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

                Slider(
                    value: $settings.lineWidth,
                    in: 1...20,
                    step: 1
                )
                .frame(width: 130)

                // Live preview of the current stroke width.
                Circle()
                    .fill(settings.color.color)
                    .frame(width: min(20, settings.lineWidth + 2), height: min(20, settings.lineWidth + 2))
            }

            Divider().frame(width: 200)

            // Action row.
            HStack(spacing: 6) {
                ActionButton(symbol: "arrow.uturn.backward", label: "撤销", isEnabled: document.canUndo, action: onUndo)
                ActionButton(symbol: "arrow.uturn.forward", label: "重做", isEnabled: document.canRedo, action: onRedo)
                ActionButton(symbol: "trash", label: "清空", isEnabled: !document.strokes.isEmpty, action: onClear)
                ActionButton(symbol: "square.and.arrow.down", label: "保存", isEnabled: !document.strokes.isEmpty, action: onSave)
                ActionButton(symbol: "xmark", label: "退出", isEnabled: true, action: onExit)
            }

            // Shortcut hints, so the in-app shortcuts are discoverable.
            HStack(spacing: 10) {
                ShortcutHint(key: preferences.binding(for: .colorRed)?.displayString ?? "R", label: "颜色")
                ShortcutHint(key: preferences.binding(for: .shapeRectangle)?.displayString ?? "⌃\\", label: "形状")
                ShortcutHint(key: "⌃滚轮", label: "粗细")
                ShortcutHint(key: preferences.binding(for: .undo)?.displayString ?? "⌃Z", label: "撤销")
                ShortcutHint(key: preferences.binding(for: .clearAll)?.displayString ?? "E", label: "清除")
                ShortcutHint(key: preferences.binding(for: .toggleToolbar)?.displayString ?? "⌘2", label: "工具栏")
                ShortcutHint(key: preferences.binding(for: .exitAnnotationMode)?.displayString ?? "Esc", label: "退出")
                Spacer(minLength: 0)
                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .help("设置")
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
        )
    }

    /// The warning / status banner above the tool row.
    ///
    /// A missing Accessibility permission makes every in-app shortcut fail
    /// silently, so it has to be stated in the UI — otherwise the user only
    /// notices that nothing happens when they press a key.
    @ViewBuilder
    private var bannerView: some View {
        if let issue = banner.issue {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.system(size: 11))

                Text(issue.message)
                    .font(.system(size: 11))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                Button("去授权", action: onRequestAccessibility)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                    .help("重新申请辅助功能权限")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.orange.opacity(0.18))
            )
        } else if let message = banner.message {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 11))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
        }
    }
}

private struct ToolButton: View {
    let tool: ToolKind
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: tool.symbolName)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 32, height: 28)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? Color.accentColor : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .help(tool.displayName)
    }
}

private struct ColorSwatch: View {
    let ink: InkColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(ink.color)
                .frame(width: 18, height: 18)
                .overlay(
                    Circle()
                        .strokeBorder(
                            isSelected ? Color.primary : Color.primary.opacity(0.15),
                            lineWidth: isSelected ? 2 : 1
                        )
                        .padding(isSelected ? -2 : 0)
                )
                .overlay(
                    Circle()
                        .strokeBorder(.white.opacity(0.3), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .help(ink.name)
    }
}

/// A small "key + meaning" hint shown in the toolbar.
private struct ShortcutHint: View {
    let key: String
    let label: String

    var body: some View {
        HStack(spacing: 3) {
            Text(key)
                .font(.system(size: 10, weight: .semibold))
                .monospaced()
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.primary.opacity(0.12))
                )
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }
}

private struct ActionButton: View {
    let symbol: String
    let label: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 14))
                Text(label)
                    .font(.system(size: 10))
            }
            .frame(width: 48, height: 42)
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.4))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}
