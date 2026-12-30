//  AldewaniahApp.swift
//  App entry point. Firebase is configured inside the AppDelegate (guaranteed to
//  run before the APNs token arrives, so Auth's token manager is ready), and the
//  APNs device token is forwarded to Firebase Auth for phone (SMS) verification.

import SwiftUI
import FirebaseCore
import FirebaseAuth
import FirebaseMessaging
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        FirebaseApp.configure()   // configure FIRST so Auth (+ its APNs token manager) exists
        AppTheme.configure()      // Cairo tab/nav bars + brand tint
        PushService.shared.configure()
        #if targetEnvironment(simulator)
        // Simulator has no APNs; let Firebase test numbers verify without a push.
        Auth.auth().settings?.isAppVerificationDisabledForTesting = true
        #else
        // Requesting notification authorization initializes the push pipeline;
        // some iOS versions won't issue an APNs token until this happens. Then
        // register for remote notifications (silent push is used for phone auth).
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in
            DispatchQueue.main.async {
                application.registerForRemoteNotifications()
            }
        }
        #endif
        return true
    }

    // Forward the APNs token to Firebase Auth (needed for phone verification).
    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken   // chat / DM notifications
        #if DEBUG
        Auth.auth().setAPNSToken(deviceToken, type: .sandbox)
        #else
        Auth.auth().setAPNSToken(deviceToken, type: .prod)
        #endif
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        #if DEBUG
        print("APNs registration failed: \(error.localizedDescription)")
        #endif
    }

    // Let Firebase consume its silent verification push.
    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        if Auth.auth().canHandleNotification(userInfo) { completionHandler(.noData); return }
        completionHandler(.newData)
    }

    func application(_ application: UIApplication, open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        Auth.auth().canHandle(url)
    }
}

@main
struct AldewaniahApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var session = Session()
    @StateObject private var lang = Lang.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(lang)
                .onAppear { session.start() }
        }
    }
}
