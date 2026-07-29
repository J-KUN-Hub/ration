import Foundation
import ServiceManagement

/// Start-at-login, via `SMAppService`.
///
/// The state lives with the system, not in our preferences: the user can remove
/// the login item from System Settings at any time and we would never hear about
/// it. So this type always reads `SMAppService.mainApp.status` rather than
/// caching a boolean, which is how login-item toggles end up lying.
public enum LoginItem {
    public enum State: Sendable, Equatable {
        case enabled
        case disabled
        /// Registered, but the user has not approved it in System Settings yet.
        case requiresApproval
        /// Not available, e.g. running the executable outside an app bundle.
        case unavailable(String)

        public var isOn: Bool {
            switch self {
            case .enabled, .requiresApproval: return true
            case .disabled, .unavailable:     return false
            }
        }

        public var message: String? {
            switch self {
            case .enabled:  return nil
            case .disabled: return nil
            case .requiresApproval:
                return "시스템 설정 › 일반 › 로그인 항목에서 Ration을 허용해야 적용됩니다."
            case .unavailable(let reason):
                return reason
            }
        }
    }

    /// `SMAppService` needs a real bundle. Under `swift run` there is none.
    private static var isAvailable: Bool { Bundle.main.bundleIdentifier != nil }

    public static var state: State {
        guard isAvailable else {
            return .unavailable("로그인 항목 등록은 앱 번들로 실행할 때만 가능합니다.")
        }
        switch SMAppService.mainApp.status {
        case .enabled:          return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered:    return .disabled
        case .notFound:         return .disabled
        @unknown default:       return .disabled
        }
    }

    /// - Returns: the state after the attempt, so callers show what actually
    ///   happened rather than what they asked for.
    @discardableResult
    public static func set(_ enabled: Bool) -> State {
        guard isAvailable else { return state }
        do {
            if enabled {
                // Registering while already registered throws, which is not a
                // failure worth reporting.
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            return .unavailable("로그인 항목을 변경하지 못했습니다: \(error.localizedDescription)")
        }
        return state
    }

    /// Opens the pane where the user can approve or remove the login item.
    public static var settingsURL: URL? {
        URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")
    }
}
