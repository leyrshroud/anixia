import AnixCore
import BackgroundTasks
import Combine
import UIKit
import UserNotifications

/// Shows new bell notifications in Notification Center. Anixart's own push goes only to the
/// Android app, so iOS wakes this one from time to time and it asks the server itself.
@MainActor
final class BellNotifier: NSObject, ObservableObject {
    static let shared = BellNotifier()

    /// Must match `BGTaskSchedulerPermittedIdentifiers` in Info.plist.
    nonisolated static let taskIdentifier = "com.anixia.ios.bell"

    enum Target: Equatable {
        case release(Int)
        case bell
    }

    /// What the tapped notification leads to; cleared once the app has opened it.
    @Published var openedTarget: Target?

    private static let digestKey = "anix.bell.digest"
    nonisolated private static let releaseKey = "releaseId"
    /// iOS picks the real moment; this is only the earliest one.
    private static let interval: TimeInterval = 15 * 60
    private static let maxBanners = 5

    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()
    private var isChecking = false
    private var isAsking = false
    private var observers: [AnyCancellable] = []

    private override init() {
        super.init()
    }

    /// Has to run before the launch ends, or a tap that starts the app is lost.
    func install() {
        center.delegate = self
        let app = NotificationCenter.default
        observers = [
            app.publisher(for: UIApplication.didBecomeActiveNotification).sink { _ in
                Task { @MainActor in await BellNotifier.shared.appBecameActive() }
            },
            app.publisher(for: UIApplication.didEnterBackgroundNotification).sink { _ in
                Task { @MainActor in BellNotifier.shared.schedule() }
            },
        ]
    }

    func clearDelivered() {
        center.removeAllDeliveredNotifications()
    }

    // MARK: - App life cycle

    /// Asks for the permission until the user has answered; iOS shows that question only once.
    /// What the bell shows while the app is open needs no banner later.
    func appBecameActive() async {
        guard !isAsking else { return }
        isAsking = true
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        isAsking = false
        await check(announce: false)
    }

    func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Self.interval)
        try? BGTaskScheduler.shared.submit(request)
    }

    func runInBackground() async {
        // The next wake-up goes first: this one may be cut short.
        schedule()
        await check(announce: true)
    }

    // MARK: - Check

    private func check(announce: Bool) async {
        guard !isChecking, let token = KeychainTokenStore().load() else { return }
        isChecking = true
        defer { isChecking = false }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else {
            // Whatever arrives until the permission is given back is not worth a pile of banners.
            digest = nil
            return
        }

        let settings = LocalStore(directoryURL: LocalStore.defaultDirectoryURL()).loadSettings()
        let client = AnixClient(
            baseURL: URL(string: settings.apiBaseURL) ?? AnixClient.defaultBaseURL,
            token: token.token
        )
        guard let page = try? await client.notifications(), page.code == 0 else { return }
        let items = page.content

        guard var current = digest, current.profileId == token.id else {
            digest = NotificationDigest(profileId: token.id, known: items)
            return
        }
        let fresh = current.takeNew(from: items)
        digest = current
        if announce { await show(fresh) }
    }

    private var digest: NotificationDigest? {
        get {
            defaults.data(forKey: Self.digestKey).flatMap { try? JSONDecoder().decode(NotificationDigest.self, from: $0) }
        }
        set {
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.digestKey)
        }
    }

    private func show(_ items: [AppNotificationItem]) async {
        let hidden = max(0, items.count - Self.maxBanners)
        if hidden > 0 {
            let content = UNMutableNotificationContent()
            content.title = "Anixia"
            content.body = "Ещё новых уведомлений: \(hidden)"
            await add(content, id: "more")
        }
        for item in items.suffix(Self.maxBanners) {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.isSpoiler ? "Комментарий со спойлером" : HTMLText.plain(item.message)
            content.sound = .default
            if let releaseId = item.releaseId, releaseId > 0 {
                content.userInfo = [Self.releaseKey: releaseId]
            }
            await add(content, id: "\(item.type)-\(item.id)")
        }
    }

    private func add(_ content: UNNotificationContent, id: String) async {
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}

extension BellNotifier: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let releaseId = response.notification.request.content.userInfo[Self.releaseKey] as? Int
        Task { @MainActor in
            BellNotifier.shared.openedTarget = releaseId.map(Target.release) ?? .bell
        }
        completionHandler()
    }
}
