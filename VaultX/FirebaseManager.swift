//
//  FirebaseManager.swift
//  VaultX
//
//  Singleton that wraps Firebase Auth (phone OTP) and Firestore user management.
//  Call FirebaseManager.shared everywhere; inject as @EnvironmentObject in SwiftUI.
//

import Foundation
import Combine
import UIKit
import FirebaseAuth
import FirebaseFirestore

// MARK: - Firebase Manager

@MainActor
final class FirebaseManager: ObservableObject {

    // MARK: Singleton

    static let shared = FirebaseManager()

    // MARK: Published state

    @Published private(set) var currentUser:    VXUser?
    @Published private(set) var isRegistered:   Bool   = false

    /// Set during OTP flow — holds the Firebase verification ID between step 1 and step 2.
    @Published var verificationID: String?

    // MARK: Private

    private let db = Firestore.firestore()
    private var authListener: AuthStateDidChangeListenerHandle?

    // MARK: Init

    private init() {
        // Mirror Firebase's auth state into our published properties
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let uid = user?.uid {
                    self.currentUser  = try? await self.fetchUser(uid: uid)
                    self.isRegistered = self.currentUser != nil
                } else {
                    self.currentUser  = nil
                    self.isRegistered = false
                }
            }
        }
    }

    // MARK: - Step 1: Send OTP

    /// Sends a 6-digit OTP to `phoneNumber` (must be E.164, e.g. +15551234567).
    func sendOTP(to phoneNumber: String) async throws {
        let vID = try await PhoneAuthProvider.provider()
            .verifyPhoneNumber(phoneNumber, uiDelegate: PhoneAuthUIDelegate.shared)
        verificationID = vID
    }

    // MARK: - Step 2: Verify OTP + Register / Sign In

    /// Verifies the OTP code. If the user is new, creates a Firestore document.
    /// Returns `true` if this is a brand-new user (caller should collect display name).
    @discardableResult
    func verifyOTP(code: String, displayName: String) async throws -> Bool {
        guard let vID = verificationID else { throw FBError.noVerificationID }

        let credential = PhoneAuthProvider.provider()
            .credential(withVerificationID: vID, verificationCode: code)
        let result = try await Auth.auth().signIn(with: credential)

        let uid         = result.user.uid
        let phoneNumber = result.user.phoneNumber ?? ""
        let isNewUser   = result.additionalUserInfo?.isNewUser ?? false

        // If user already exists in Firestore, just refresh local state
        if let existing = try? await fetchUser(uid: uid) {
            currentUser  = existing
            isRegistered = true
            return false
        }

        // New user — generate Curve25519 key pair and store public key in Firestore
        let publicKey = E2ECrypto.identityPublicKeyBase64()
        var newUser   = VXUser(
            phoneNumber: phoneNumber,
            displayName: displayName.isEmpty ? "VaultX User" : displayName,
            publicKey:   publicKey
        )
        try await createUser(newUser, uid: uid)

        // Reload with @DocumentID populated
        newUser = (try? await fetchUser(uid: uid)) ?? newUser
        currentUser  = newUser
        isRegistered = true
        return isNewUser
    }

    // MARK: - Sign Out

    func signOut() throws {
        try Auth.auth().signOut()
        currentUser  = nil
        isRegistered = false
    }

    // MARK: - User CRUD

    /// Fetches a single user by UID.
    func fetchUser(uid: String) async throws -> VXUser? {
        let doc = try await db.collection("users").document(uid).getDocument()
        guard doc.exists else { return nil }
        return try doc.data(as: VXUser.self)
    }

    /// Finds a user by their E.164 phone number.
    func findUser(byPhone phone: String) async throws -> VXUser? {
        let snap = try await db.collection("users")
            .whereField("phoneNumber", isEqualTo: phone)
            .limit(to: 1)
            .getDocuments()
        return try snap.documents.first.map { try $0.data(as: VXUser.self) }
    }

    /// Updates the current user's FCM push token in Firestore.
    func updateFCMToken(_ token: String) async {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        try? await db.collection("users").document(uid)
            .updateData(["fcmToken": token])
    }

    // MARK: - Private helpers

    private func createUser(_ user: VXUser, uid: String) async throws {
        try db.collection("users").document(uid).setData(from: user)
    }

    // MARK: - Errors

    enum FBError: LocalizedError {
        case noVerificationID
        var errorDescription: String? {
            "Please request a verification code first."
        }
    }
}

// MARK: - Phone Auth UI Delegate
//
// Gives Firebase Auth a UIViewController to present the reCAPTCHA web view
// when APNs is unavailable (e.g. simulator, missing push entitlement).

final class PhoneAuthUIDelegate: NSObject, AuthUIDelegate {

    static let shared = PhoneAuthUIDelegate()
    private override init() {}

    func present(_ viewControllerToPresent: UIViewController,
                 animated: Bool,
                 completion: (() -> Void)?) {
        guard let root = topViewController() else { return }
        root.present(viewControllerToPresent, animated: animated, completion: completion)
    }

    func dismiss(animated: Bool, completion: (() -> Void)?) {
        guard let root = topViewController() else { return }
        root.dismiss(animated: animated, completion: completion)
    }

    private func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        // Use keyWindow via windowScene (non-deprecated path)
        var vc = scene?.keyWindow?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }
}
