//
//  AuthManager.swift
//  VaultX
//
//  Manages PIN setup, PIN validation, and Face ID / Touch ID unlock.
//  The vault uses a random master key; the PIN only seals (wraps) it,
//  so changing the PIN never touches the encrypted items.
//  The master key is also stored in the Keychain so Face ID can retrieve it
//  without re-entering the PIN.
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

    private let kSalt       = "vaultx.salt"        // salt for the PIN-derived wrapping key
    private let kWrappedKey = "vaultx.wrappedkey"  // master vault key, sealed with the PIN-derived key
    private let kVerifier   = "vaultx.verifier"    // legacy: sentinel from before the master key existed
    private let kVaultKey   = "vaultx.vaultkey"    // raw key bytes stored for biometric retrieval

    // MARK: Init

    init() {
        hasPIN = Keychain.load(key: "vaultx.salt") != nil
    }

    // MARK: PIN Setup

    /// Call once when the user creates their PIN for the first time.
    /// Generates a random master vault key and stores it sealed with the PIN.
    /// Returns the master key so the caller can immediately unlock the store.
    @discardableResult
    func setupPIN(_ pin: String) -> SymmetricKey {
        let masterKey = CryptoEngine.generateKey()
        storeMasterKey(masterKey, pin: pin)
        persistKeyForBiometrics(masterKey)
        hasPIN = true
        return masterKey
    }

    // MARK: PIN Change

    /// Re-seals the existing master key with a new PIN.
    /// The master key itself never changes, so every saved item stays readable.
    func changePIN(to newPIN: String, masterKey: SymmetricKey) {
        storeMasterKey(masterKey, pin: newPIN)
    }

    // MARK: PIN Unlock

    /// Validates the PIN and returns the master vault key if correct, else nil.
    func unlockWithPIN(_ pin: String) -> SymmetricKey? {
        guard let salt = Keychain.load(key: kSalt) else { return nil }

        if let wrapped = Keychain.load(key: kWrappedKey) {
            let wrapKey = Self.wrappingKey(from: pin, salt: salt)
            guard
                let box = try? AES.GCM.SealedBox(combined: wrapped),
                let raw = try? AES.GCM.open(box, using: wrapKey)
            else { return nil }
            return SymmetricKey(data: raw)
        }

        // Legacy vault: the key was derived straight from the PIN.
        // Check it against the old verifier, then keep it as the master key
        // and seal it with the PIN so later PIN changes don't lose any data.
        guard let verifier = Keychain.load(key: kVerifier) else { return nil }
        let legacyKey = CryptoEngine.deriveKey(from: pin, salt: salt)
        guard
            let decrypted = try? CryptoEngine.decrypt(verifier, using: legacyKey),
            decrypted == Data("VaultX-OK".utf8)
        else { return nil }

        storeMasterKey(legacyKey, pin: pin)
        return legacyKey
    }

    // MARK: Master key storage

    /// Seals the master key with a key derived from the PIN and a fresh salt.
    /// Uses AES-256-GCM directly so it doesn't depend on the encryption level setting.
    private func storeMasterKey(_ masterKey: SymmetricKey, pin: String) {
        let salt    = CryptoEngine.generateSalt()
        let wrapKey = Self.wrappingKey(from: pin, salt: salt)
        let raw     = masterKey.withUnsafeBytes { Data($0) }
        guard let sealed = try? AES.GCM.seal(raw, using: wrapKey).combined else { return }

        Keychain.save(sealed, key: kWrappedKey)
        Keychain.save(salt, key: kSalt)
        Keychain.delete(key: kVerifier)
    }

    private static func wrappingKey(from pin: String, salt: Data) -> SymmetricKey {
        let pinHash = SHA256.hash(data: Data(pin.utf8))
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(pinHash)),
            salt: salt,
            info: Data("VaultX-wrap-v1".utf8),
            outputByteCount: 32
        )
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
