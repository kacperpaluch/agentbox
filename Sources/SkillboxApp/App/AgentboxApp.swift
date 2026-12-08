import SwiftUI
import SkillboxCore
import Sparkle

@main struct AgentboxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let updateFeedDelegate: UpdateFeedDelegate
    private let updaterController: SPUStandardUpdaterController
    init() {
        let delegate = UpdateFeedDelegate()
        updateFeedDelegate = delegate
        // A binary run straight from `.build` has no bundle to update, and Sparkle answered with an
        // error alert at every launch.
        updaterController = SPUStandardUpdaterController(startingUpdater: Bundle.main.bundleURL.pathExtension == "app", updaterDelegate: delegate, userDriverDelegate: nil)
    }
    var body: some Scene {
        WindowGroup { ContentView(updater: updaterController.updater) }.defaultSize(width: 1100, height: 720)
            .commands {
                CommandGroup(after: .appInfo) { CheckForUpdatesView(updater: updaterController.updater) }
                ToolsCommands()
            }
    }
}
