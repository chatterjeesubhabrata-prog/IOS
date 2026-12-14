import SwiftUI
import UserNotifications

@main
struct MyEnAbApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.make()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                // MyEnAb dark blue for links and buttons (7:1+ contrast on white; lighter in dark mode).
                .tint(Color("AccentColor"))
                .onAppear { delegate.attach(model) }
        }
        .onChange(of: phase) { _, newPhase in
            switch newPhase {
            case .active: model.appBecameActive()
            case .background: BackgroundRefresh.schedule()
            default: break
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.id)) {
            await model.backgroundRefresh()
        }
    }
}

/// Handles taps on MyEnAb notifications (opens the right screen).
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private weak var model: AppModel?
    private var pending: AppNotification?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    @MainActor func attach(_ model: AppModel) {
        self.model = model
        if let p = pending { pending = nil; model.openNotification(p) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let n = BadgeService.notification(from: response.notification.request.content.userInfo)
        Task { @MainActor in
            if let n {
                if let model = self.model { model.openNotification(n) } else { self.pending = n }
            }
            completionHandler()
        }
    }
}
