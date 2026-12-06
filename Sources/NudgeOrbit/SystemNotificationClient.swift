import Foundation
import UserNotifications
import NudgeOrbitCore

public final class SystemNotificationClient: NSObject, NotificationCenterClient, UNUserNotificationCenterDelegate, @unchecked Sendable {
    public static let pingActionIdentifier = "PING_NOW"
    public static let snooze1hActionIdentifier = "SNOOZE_1H"
    public static let doneActionIdentifier = "MARK_DONE"

    @MainActor public var onPingAction: (@MainActor (UUID) -> Void)?
    @MainActor public var onSnooze1hAction: (@MainActor (UUID) -> Void)?
    @MainActor public var onDoneAction: (@MainActor (UUID) -> Void)?
    @MainActor public var onOpenOverdue: (@MainActor (UUID?) -> Void)?

    private var isRunningInAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public func installDelegateAndCategoriesSync() {
        guard isRunningInAppBundle else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let pingAction = UNNotificationAction(
            identifier: Self.pingActionIdentifier,
            title: "Пнул (сбросить)",
            options: []
        )
        let snoozeAction = UNNotificationAction(
            identifier: Self.snooze1hActionIdentifier,
            title: "Отложить на 1ч",
            options: []
        )
        let doneAction = UNNotificationAction(
            identifier: Self.doneActionIdentifier,
            title: "Выполнено",
            options: [.destructive]
        )

        let nagCategory = UNNotificationCategory(
            identifier: NotificationScheduler.taskNagCategory,
            actions: [pingAction, snoozeAction, doneAction],
            intentIdentifiers: [],
            options: []
        )
        let summaryCategory = UNNotificationCategory(
            identifier: NotificationScheduler.summaryCategory,
            actions: [],
            intentIdentifiers: [],
            options: []
        )

        center.setNotificationCategories([nagCategory, summaryCategory])
    }

    public func registerCategoriesAndRequestAuth() async -> Bool {
        guard isRunningInAppBundle else { return false }
        installDelegateAndCategoriesSync()
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    public func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        guard isRunningInAppBundle else { return .notDetermined }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    public func pendingRequestIdentifiers() async -> [String] {
        guard isRunningInAppBundle else { return [] }
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return requests.map(\.identifier)
    }

    public func deliveredNotifications() async -> [DeliveredNotification] {
        guard isRunningInAppBundle else { return [] }
        let notifications = await UNUserNotificationCenter.current().deliveredNotifications()
        return notifications.map { item in
            DeliveredNotification(identifier: item.request.identifier, date: item.date)
        }
    }

    public func add(_ request: ScheduledNotificationRequest) async throws {
        guard isRunningInAppBundle else { return }

        let content = UNMutableNotificationContent()
        content.title = request.title
        content.subtitle = request.subtitle
        content.body = request.body
        content.sound = .default
        content.categoryIdentifier = request.categoryIdentifier
        if let taskID = request.taskID {
            content.userInfo["taskID"] = taskID.uuidString
        }

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, request.timeInterval),
            repeats: request.repeats
        )

        let unRequest = UNNotificationRequest(
            identifier: request.identifier,
            content: content,
            trigger: trigger
        )
        try await UNUserNotificationCenter.current().add(unRequest)
    }

    public func removePending(identifiers: [String]) async {
        guard isRunningInAppBundle, !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    public func removeDelivered(identifiers: [String]) async {
        guard isRunningInAppBundle, !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    public func sendTestNotification() async throws {
        let req = ScheduledNotificationRequest(
            identifier: "nudge-orbit-test-\(UUID().uuidString)",
            title: "NudgeOrbit работает",
            subtitle: "Проверка уведомлений",
            body: "Умные напоминания по задачам активны.",
            categoryIdentifier: NotificationScheduler.summaryCategory,
            timeInterval: 1,
            repeats: false,
            taskID: nil
        )
        try await add(req)
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        let taskID = (userInfo["taskID"] as? String).flatMap(UUID.init(uuidString:))
        let actionID = response.actionIdentifier

        await MainActor.run {
            switch actionID {
            case Self.pingActionIdentifier:
                if let taskID {
                    self.onPingAction?(taskID)
                }
            case Self.snooze1hActionIdentifier:
                if let taskID {
                    self.onSnooze1hAction?(taskID)
                }
            case Self.doneActionIdentifier:
                if let taskID {
                    self.onDoneAction?(taskID)
                }
            case UNNotificationDefaultActionIdentifier:
                self.onOpenOverdue?(taskID)
            default:
                break
            }
        }
    }
}
