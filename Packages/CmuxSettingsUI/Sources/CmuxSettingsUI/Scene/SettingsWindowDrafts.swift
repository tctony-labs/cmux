import Observation

/// In-memory edits that survive when the Settings window releases its section views.
@MainActor
@Observable
final class SettingsWindowDrafts {
    var socketPassword = ""
    var httpAllowlist: String?
    var mobilePort: Int?
    var mobilePortApplyResult: MobilePairingPortApplyResult?
    var isApplyingMobilePort = false
}
