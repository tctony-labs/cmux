import AppKit
import CmuxSettings
import SwiftUI
import Testing
@testable import CmuxSettingsUI

@MainActor
@Suite
struct SettingsWindowContentTests {
    @Test
    func hiddenSettingsStopReadingTheAccountAndResumeWhenShown() throws {
        _ = NSApplication.shared
        let suiteName = "cmux.settings-visibility.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName)
        let defaultsStore = UserDefaultsSettingsStore(defaults: UserDefaults(suiteName: suiteName)!)
        func runtime(with flow: AccountFlow) -> SettingsRuntime {
            SettingsRuntime(
                catalog: SettingCatalog(),
                userDefaultsStore: defaultsStore,
                jsonStore: JSONConfigStore(fileURL: directory.appendingPathComponent("cmux.json")),
                secretStore: SecretFileStore(baseDirectory: directory),
                errorLog: SettingsErrorLog(),
                accountFlow: flow
            )
        }
        let flow = AccountFlowProbe()
        let host = NSHostingView(rootView: SettingsWindowRoot(runtime: runtime(with: flow)))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.contentView = host
        defer { window.contentView = nil }

        host.layout()
        try #require(flow.identityReads > 0)

        #expect(!window.isVisible)
        let updatedFlow = AccountFlowProbe()
        let updatedRuntime = runtime(with: updatedFlow)
        host.rootView = SettingsWindowRoot(runtime: updatedRuntime)
        host.layout()
        #expect(updatedFlow.identityReads == 0)

        host.rootView = SettingsWindowRoot(runtime: updatedRuntime)
        host.layout()
        #expect(updatedFlow.identityReads > 0)
    }

    @MainActor
    private final class AccountFlowProbe: AccountFlow {
        private(set) var identityReads = 0

        var currentIdentity: AccountIdentity? {
            identityReads += 1
            return nil
        }
        var availableTeams: [AccountTeamSummary] { [] }
        var selectedTeamID: String?
        var isWorkingOnAuth: Bool { false }

        func startSignIn() {}
        func signOut() async {}
        func refreshCurrentUser() async {}
    }
}
