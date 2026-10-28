import SwiftUI
import UIKit

@main
struct DictatorApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(AppModel.shared)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Also runs when iOS starts the app in the background for the
        // Control Center toggle, before the intent is performed.
        _ = AppModel.shared
        return true
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping @Sendable () -> Void
    ) {
        AppModel.shared.pipeline(for: identifier).setBackgroundCompletion {
            completionHandler()
            Task { @MainActor in AppModel.shared.release(identifier) }
        }
    }
}
