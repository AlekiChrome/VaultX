//
//  VaultXApp.swift
//  VaultX
//
//  Created by Candice Agard on 3/29/26.
//

import SwiftUI
import FirebaseCore
import FirebaseAuth
import FirebaseMessaging

// MARK: - AppDelegate

class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        FirebaseApp.configure()

        #if DEBUG
        Auth.auth().settings?.isAppVerificationDisabledForTesting = false
        #endif

        // Register for remote notifications (needed for Firebase Phone Auth APNs flow)
        application.registerForRemoteNotifications()
        return true
    }

    // MARK: APNs token → Firebase Auth + FCM

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        // Forward to Firebase Auth first (phone auth silent push)
        Auth.auth().setAPNSToken(deviceToken, type: .unknown)
        // Then forward to Messaging for FCM
        Messaging.messaging().apnsToken = deviceToken
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("[APNs] Failed to register: \(error)")
    }

    // MARK: Silent push → Firebase Auth

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        if Auth.auth().canHandleNotification(userInfo) {
            completionHandler(.noData)
            return
        }
        // Not a Firebase Auth notification — handle normally
        completionHandler(.newData)
    }
}

// MARK: - App Entry Point

@main
struct VaultXApp: App {

    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onOpenURL { url in
                    // Forward Google/reCAPTCHA OAuth redirect URLs to Firebase Auth
                    _ = Auth.auth().canHandle(url)
                }
        }
    }
}
