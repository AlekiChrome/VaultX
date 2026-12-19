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

    /// The Face ID / Touch ID switch in Settings. On until the user turns it off.
    @Published private(set) var biometricsEnabled: Bool

    /// Set while PIN entry is blocked after too many wrong attempts.
    @Published private(set) var pinLockedUntil: Date?

    // MARK: Keychain keys

    private let kSalt       = "vaultx.salt"        // salt for the PIN-derived wrapping key
    private let kWrappedKey = "vaultx.wrappedkey"  // master vault key, sealed with the PIN-derived key
    private let kVerifier   = "vaultx.verifier"    // legacy: sentinel from before the master key existed
    private let kVaultKey   = "vaultx.vaultkey.bio"  // raw key bytes, readable only after Face ID / Touch ID
    private let kLegacyVaultKey = "vaultx.vaultkey"  // older unprotected copy, migrated on launch
    private let kPINFailures = "vaultx.pinfailures"  // wrong-PIN count and block time, survives restarts

    private static let kBiometricsEnabled = "vaultx.biometricsEnabled"  // UserDefaults

    // MARK: Init

    init() {
        hasPIN = Keychain.load(key: "vaultx.salt") != nil
        biometricsEnabled = UserDefaults.standard.object(forKey: Self.kBiometricsEnabled) as? Bool ?? true
        pinLockedUntil = loadPINFailures().lockedUntil
        migrateLegacyVaultKey()
    }

    /// Moves a vault key saved by older builds (no biometric protection) into
    /// the biometric-protected item, then removes the unprotected copy.
    private func migrateLegacyVaultKey() {
        guard let raw = Keychain.load(key: kLegacyVaultKey) else { return }
        if biometricsEnabled { Keychain.saveBiometricProtected(raw, key: kVaultKey) }
        Keychain.delete(key: kLegacyVaultKey)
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
        clearPINFailures()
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
    /// Always nil while PIN entry is blocked, even for the right PIN.
    func unlockWithPIN(_ pin: String) -> SymmetricKey? {
        if let until = pinLockedUntil, until > Date() { return nil }

        guard let key = openMasterKey(with: pin) else {
            recordPINFailure()
            return nil
        }
        clearPINFailures()
        return key
    }

    private func openMasterKey(with pin: String) -> SymmetricKey? {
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

    // MARK: Wrong PIN attempts

    private struct PINFailures: Codable {
        var count = 0
        var lockedUntil: Date?
    }

    /// Five free attempts, then each further wrong PIN blocks entry for longer.
    private static func lockout(afterFailures count: Int) -> TimeInterval? {
        switch count {
        case ..<5: return nil
        case 5:    return 30
        case 6:    return 60
        case 7:    return 5 * 60
        case 8:    return 15 * 60
        default:   return 60 * 60
        }
    }

    private func loadPINFailures() -> PINFailures {
        guard let data = Keychain.load(key: kPINFailures),
              let saved = try? JSONDecoder().decode(PINFailures.self, from: data)
        else { return PINFailures() }
        return saved
    }

    private func recordPINFailure() {
        var failures = loadPINFailures()
        failures.count += 1
        failures.lockedUntil = Self.lockout(afterFailures: failures.count).map { Date().addingTimeInterval($0) }
        if let data = try? JSONEncoder().encode(failures) { Keychain.save(data, key: kPINFailures) }
        pinLockedUntil = failures.lockedUntil
    }

    private func clearPINFailures() {
        Keychain.delete(key: kPINFailures)
        pinLockedUntil = nil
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
        guard biometricsEnabled else { return nil }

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

        // Read the protected key with the context Face ID just authenticated,
        // so the Keychain itself enforces biometrics without a second prompt.
        guard let rawKey = Keychain.load(key: kVaultKey, context: ctx) else { return nil }
        return SymmetricKey(data: rawKey)
    }

    // MARK: Persist key for biometrics

    /// Stores the raw vault key bytes in Keychain behind Face ID / Touch ID so
    /// biometrics can retrieve it without the PIN. The item stops working if the
    /// enrolled biometrics change; the next PIN unlock stores it again.
    /// Does nothing while the Face ID / Touch ID switch is off.
    func persistKeyForBiometrics(_ key: SymmetricKey) {
        guard biometricsEnabled else { return }
        let raw = key.withUnsafeBytes { Data($0) }
        Keychain.saveBiometricProtected(raw, key: kVaultKey)
    }

    // MARK: Biometric switch

    /// Turns biometric unlock on. Needs the master key, so the caller asks for the PIN first.
    func enableBiometrics(with masterKey: SymmetricKey) {
        setBiometricsEnabled(true)
        persistKeyForBiometrics(masterKey)
    }

    /// Turns biometric unlock off and removes the key it used.
    func disableBiometrics() {
        setBiometricsEnabled(false)
        Keychain.delete(key: kVaultKey)
    }

    private func setBiometricsEnabled(_ enabled: Bool) {
        biometricsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.kBiometricsEnabled)
    }

    /// True when the switch is on and the device can use Face ID / Touch ID.
    var canUseBiometrics: Bool { biometricsEnabled && biometricsAvailable }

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

    /// Saves data that can only be read after Face ID / Touch ID succeeds with
    /// the currently enrolled biometrics, on this device, while a passcode is set.
    @discardableResult
    static func saveBiometricProtected(_ data: Data, key: String) -> Bool {
        delete(key: key)

        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            .biometryCurrentSet,
            nil
        ) else { return false }

        let query: [CFString: Any] = [
            kSecClass:             kSecClassGenericPassword,
            kSecAttrAccount:       key,
            kSecValueData:         data,
            kSecAttrAccessControl: access
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    /// Reads a biometric-protected item using an already authenticated context.
    static func load(key: String, context: LAContext) -> Data? {
        let query: [CFString: Any] = [
            kSecClass:                    kSecClassGenericPassword,
            kSecAttrAccount:              key,
            kSecReturnData:               true,
            kSecMatchLimit:               kSecMatchLimitOne,
            kSecUseAuthenticationContext: context
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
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
