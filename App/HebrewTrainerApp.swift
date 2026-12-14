import SwiftUI
import UserNotifications

@main
struct HebrewTrainerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.sea)
                .onOpenURL { model.handle(url: $0) }
                .task { Notifications.shared.model = model }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.becameActive() }
            // Make sure the last answers are on disk before iOS suspends the app.
            if phase != .active { model.flush() }
            // And sent to your other devices, if sync is on.
            if phase == .background { model.sync.appHidden() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Set before launch finishes so a tap on a pop quiz that launched the app is handled.
        UNUserNotificationCenter.current().delegate = Notifications.shared
        Speech.configureAudioSession()
        return true
    }
}
