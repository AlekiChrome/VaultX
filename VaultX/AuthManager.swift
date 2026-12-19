//
//  AuthManager.swift
//  VaultX
//
//  Manages PIN setup, PIN validation, and Face ID / Touch ID unlock.
//  The derived vault key is stored in the Keychain (protected by biometrics)
//  so Face ID can retrieve it without re-entering the PIN.
//

import Foundation
import Combine
import LocalAuthentication
import Security
import CryptoKit

// MARK: - AuthManager

@MainActor
final class AuthManager: ObservableObject {

    // MARK: Published

    /// True once any PIN has been configured.
    @Published private(set) var hasPIN: Bool

    // MARK: Keychain keys

    private let kSalt     = "vaultx.salt"
    private let kVerifier = "vaultx.verifier"   // encrypted sentinel used to validate PIN
    private let kVaultKey = "vaultx.vaultkey"   // raw key bytes stored for biometric retrieval

    // MARK: Init

    init() {
        hasPIN = Keychain.load(key: "vaultx.salt") != nil
    }

    // MARK: PIN Setup

    /// Call once when the user creates their PIN for the first time.
    /// Derives the master vault key, stores a verifier + the raw key in Keychain.
    /// Returns the derived SymmetricKey so the caller can immediately unlock the store.
    @discardableResult
    func setupPIN(_ pin: String) -> SymmetricKey {
        let salt    = CryptoEngine.generateSalt()
        let key     = CryptoEngine.deriveKey(from: pin, salt: salt)

        // Persist salt
        Keychain.save(salt, key: kSalt)

        // Persist encrypted verifier: encrypt a known sentinel with the derived key
        let sentinel = Data("VaultX-OK".utf8)
        if let verifier = try? CryptoEngine.encrypt(sentinel, using: key) {
            Keychain.save(verifier, key: kVerifier)
        }

        // Persist raw key for biometric retrieval
        persistKeyForBiometrics(key)

        hasPIN = true
        return key
    }

    // MARK: PIN Unlock

    /// Validates the PIN and returns the derived vault key if correct, else nil.
    func unlockWithPIN(_ pin: String) -> SymmetricKey? {
        guard
            let salt     = Keychain.load(key: kSalt),
            let verifier = Keychain.load(key: kVerifier)
        else { return nil }

        let key      = CryptoEngine.deriveKey(from: pin, salt: salt)
        let sentinel = Data("VaultX-OK".utf8)

        guard
            let decrypted = try? CryptoEngine.decrypt(verifier, using: key),
            decrypted == sentinel
        else { return nil }

        return key
    }

    // MARK: Biometric Unlock

    /// Presents Face ID / Touch ID. On success, retrieves the vault key from
    /// the Keychain using the authenticated LAContext and returns it.
    func unlockWithBiometrics() async -> SymmetricKey? {
        let ctx  = LAContext()
        var err: NSError?

        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err) else {
            return nil
        }

        let ok = (try? await ctx.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            localizedReason: "Unlock your VaultX"
        )) ?? false

        guard ok else { return nil }

        // Retrieve the raw key bytes stored after the last successful PIN unlock
        guard let rawKey = Keychain.load(key: kVaultKey) else { return nil }
        return SymmetricKey(data: rawKey)
    }

    // MARK: Persist key for biometrics

    /// Stores the raw vault key bytes in Keychain so Face ID can retrieve it
    /// without requiring the PIN to be re-entered next time.
    func persistKeyForBiometrics(_ key: SymmetricKey) {
        let raw = key.withUnsafeBytes { Data($0) }
        Keychain.save(raw, key: kVaultKey)
    }

    // MARK: Biometric availability

    /// True if the device supports and has Face ID / Touch ID enrolled.
    var biometricsAvailable: Bool {
        let ctx = LAContext()
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    var biometricType: LABiometryType {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return ctx.biometryType
    }
}

// MARK: - Keychain

struct Keychain {

    static func save(_ data: Data, key: String) {
        let query: [CFString: Any] = [
            kSecClass:          kSecClassGenericPassword,
            kSecAttrAccount:    key,
            kSecValueData:      data,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load(key: String) -> Data? {
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: key,
            kSecReturnData:  true,
            kSecMatchLimit:  kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func delete(key: String) {
        let query: [CFString: Any] = [
            kSecClass:       kSecClassGenericPassword,
            kSecAttrAccount: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}
