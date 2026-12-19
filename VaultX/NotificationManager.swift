//
//  NotificationManager.swift
//  VaultX
//
//  Handles FCM push token registration and local notification display.
//  AppDelegate (in VaultXApp.swift) wires FCM + UNUserNotificationCenter into this.
//

import Foundation
import FirebaseMessaging
import UserNotifications
import UIKit

// MARK: - Notification Manager

final class NotificationManager: NSObject {

    static let shared = NotificationManager()

    private override init() { super.init() }

    // MARK: - Request Permission

    func requestPermission() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            DispatchQueue.main.async {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    // MARK: - FCM Token

    func didRegisterForRemoteNotifications(deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }

    func didReceiveFCMToken(_ token: String) {
        Task {
            await FirebaseManager.shared.updateFCMToken(token)
        }
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension NotificationManager: UNUserNotificationCenterDelegate {

    // Show notification banners even when app is in foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler handler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        handler([.banner, .sound, .badge])
    }

    // Handle tap on notification
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler handler: @escaping () -> Void
    ) {
        // Deep-link routing can be added here
        handler()
    }
}

// MARK: - MessagingDelegate

extension NotificationManager: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let token = fcmToken else { return }
        didReceiveFCMToken(token)
    }
}
