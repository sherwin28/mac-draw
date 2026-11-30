import AppKit
import ServiceManagement

/// Controls whether the app launches automatically at login.
///
/// Uses `SMAppService` (macOS 13+), which registers the app as a login
/// item without requiring a helper tool or privileged installation.
@MainActor
enum LaunchAtLoginController {

    /// Whether the app is currently registered to launch at login.
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Enables or disables launching at login.
    ///
    /// Returns an error message when the change fails, e.g. because the app
    /// is running from a location macOS does not consider stable.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> String? {
        do {
            if enabled {
                if SMAppService.mainApp.status == .notRegistered {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            return nil
        } catch {
            let nsError = error as NSError
            // The typed error constants (SMAppServiceError.Code) require
            // macOS 15, so the raw codes are used for wider compatibility.
            // 1 = notPermitted, 2 = launchConstraintViolation.
            if nsError.domain == "com.apple.ServiceManagementError" {
                switch nsError.code {
                case 1:
                    return "系统不允许此位置的应用注册为登录项。请先将 MacDraw 拖到「应用程序」文件夹后再试。"
                case 2:
                    return "应用必须位于「应用程序」文件夹中才能在登录时启动。"
                default:
                    break
                }
            }
            return "设置失败：\(nsError.localizedDescription)"
        }
    }
}
