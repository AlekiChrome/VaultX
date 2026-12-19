//
//  CryptoEngine.swift
//  VaultX
//
//  Level-aware encryption engine.
//
//  Blob format:  [1 byte: level marker] [encrypted payload]
//
//  Level markers:
//    0x01  Standard          — AES-128-GCM
//    0x02  High              — AES-256-GCM
//    0x03  Maximum           — AES-256-GCM → ChaCha20-Poly1305
//    0x04  Custom: ChaCha20  — ChaCha20-Poly1305 only
//    0x05  Custom: Cha→AES   — ChaCha20-Poly1305 → AES-256-GCM
//
//  Decrypt reads the first byte and chooses the correct algorithm automatically,
//  so items encrypted at one level can still be decrypted after the user changes level.
//

import Foundation
import CryptoKit
import Security

// MARK: - Errors

enum CryptoError: LocalizedError {
    case encryptionFailed
    case decryptionFailed
    case unknownLevel

    var errorDescription: String? {
        switch self {
        case .encryptionFailed: return "Encryption failed."
        case .decryptionFailed: return "Decryption failed — wrong PIN or corrupt data."
        case .unknownLevel:     return "Unknown encryption level marker."
        }
    }
}

// MARK: - Level Markers

private enum LevelMarker: UInt8 {
    case standard    = 0x01   // AES-128-GCM
    case high        = 0x02   // AES-256-GCM
    case maximum     = 0x03   // AES-256-GCM → ChaCha20-Poly1305
    case chacha      = 0x04   // ChaCha20-Poly1305 only
    case chachaAndAES = 0x05  // ChaCha20-Poly1305 → AES-256-GCM

    /// Resolves which marker to use given the current settings level.
    init(level: EncryptionLevel) {
        switch level {
        case .standard: self = .standard
        case .high:     self = .high
        case .maximum:  self = .maximum
        case .custom:
            let cfg = EncryptionSettings.shared.customConfig
            switch (cfg.primaryCipher, cfg.doubleLayer) {
            case (.aes256,   false): self = .high        // AES-256 only
            case (.aes256,   true):  self = .maximum     // AES-256 → ChaCha20
            case (.chacha20, false): self = .chacha      // ChaCha20 only
            case (.chacha20, true):  self = .chachaAndAES // ChaCha20 → AES-256
            }
        }
    }
}

// MARK: - CryptoEngine

struct CryptoEngine {

    // MARK: - Salt

    /// 32 cryptographically random bytes.
    static func generateSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    // MARK: - Key Derivation

    /// Derives a symmetric key from a PIN + salt using HKDF-SHA256.
    /// Key size matches the current encryption level.
    static func deriveKey(from pin: String, salt: Data) -> SymmetricKey {
        let pinHash  = SHA256.hash(data: Data(pin.utf8))
        let inputKey = SymmetricKey(data: Data(pinHash))
        // Always derive 32 bytes; AES-128 mode just uses the first 16.
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: inputKey,
            salt: salt,
            info: Data("VaultX-v2".utf8),
            outputByteCount: 32
        )
    }

    // MARK: - Encrypt (level-aware)

    /// Encrypts `plaintext` using the current `EncryptionSettings.shared.level`.
    /// Prepends a 1-byte level marker so decrypt always knows which algorithm was used.
    static func encrypt(_ plaintext: Data, using key: SymmetricKey) throws -> Data {
        let level  = EncryptionSettings.shared.level
        let marker = LevelMarker(level: level)
        let payload: Data

        // Derive key with optional enhanced KDF (SHA-512) for custom mode
        let effectiveKey: SymmetricKey
        if level == .custom && EncryptionSettings.shared.customConfig.enhancedKDF {
            effectiveKey = enhancedKey(from: key)
        } else {
            effectiveKey = key
        }

        switch marker {

        case .standard:
            let key128 = SymmetricKey(data: effectiveKey.withUnsafeBytes { Data($0).prefix(16) })
            payload = try aesGCMEncrypt(plaintext, key: key128)

        case .high:
            payload = try aesGCMEncrypt(plaintext, key: effectiveKey)

        case .maximum:
            // AES-256 → ChaCha20
            let aesBlob = try aesGCMEncrypt(plaintext, key: effectiveKey)
            let key2    = chachaKey(from: effectiveKey)
            payload     = try chachaEncrypt(aesBlob, key: key2)

        case .chacha:
            // ChaCha20-Poly1305 only
            let key2 = chachaKey(from: effectiveKey)
            payload  = try chachaEncrypt(plaintext, key: key2)

        case .chachaAndAES:
            // ChaCha20 → AES-256 (reversed double layer)
            let key2      = chachaKey(from: effectiveKey)
            let chachaBlob = try chachaEncrypt(plaintext, key: key2)
            payload        = try aesGCMEncrypt(chachaBlob, key: effectiveKey)
        }

        return Data([marker.rawValue]) + payload
    }

    // MARK: - Decrypt (level-aware)

    /// Reads the 1-byte level marker and decrypts accordingly.
    static func decrypt(_ blob: Data, using key: SymmetricKey) throws -> Data {
        guard blob.count > 1 else { throw CryptoError.decryptionFailed }

        let markerByte = blob[blob.startIndex]
        let payload    = blob.dropFirst()

        guard let marker = LevelMarker(rawValue: markerByte) else {
            // Legacy blob (no marker) — treat as AES-256-GCM
            return try aesGCMDecrypt(blob, key: key)
        }

        // Re-derive enhanced key if the blob was encrypted with SHA-512 KDF.
        // For simplicity we attempt both; enhanced key derivation is opt-in.
        switch marker {

        case .standard:
            let key128 = SymmetricKey(data: key.withUnsafeBytes { Data($0).prefix(16) })
            return try aesGCMDecrypt(Data(payload), key: key128)

        case .high:
            // Try the standard key first, then enhanced (forward compat)
            if let result = try? aesGCMDecrypt(Data(payload), key: key) { return result }
            return try aesGCMDecrypt(Data(payload), key: enhancedKey(from: key))

        case .maximum:
            let k = key
            let key2    = chachaKey(from: k)
            let aesBlob = try chachaDecrypt(Data(payload), key: key2)
            return try aesGCMDecrypt(aesBlob, key: k)

        case .chacha:
            // Try both key variants for forward compat
            let key2 = chachaKey(from: key)
            if let result = try? chachaDecrypt(Data(payload), key: key2) { return result }
            return try chachaDecrypt(Data(payload), key: chachaKey(from: enhancedKey(from: key)))

        case .chachaAndAES:
            let key2       = chachaKey(from: key)
            let chachaBlob = try aesGCMDecrypt(Data(payload), key: key)
            return try chachaDecrypt(chachaBlob, key: key2)
        }
    }

    // MARK: - Random Key

    /// Generates a fresh random AES-256 key (used for per-file envelope encryption).
    static func generateKey() -> SymmetricKey {
        SymmetricKey(size: .bits256)
    }

    // MARK: - Private: AES-128/256-GCM

    private static func aesGCMEncrypt(_ plaintext: Data, key: SymmetricKey) throws -> Data {
        do {
            let sealed = try AES.GCM.seal(plaintext, using: key)
            guard let combined = sealed.combined else { throw CryptoError.encryptionFailed }
            return combined
        } catch is CryptoKitError {
            throw CryptoError.encryptionFailed
        }
    }

    private static func aesGCMDecrypt(_ blob: Data, key: SymmetricKey) throws -> Data {
        do {
            let box = try AES.GCM.SealedBox(combined: blob)
            return try AES.GCM.open(box, using: key)
        } catch {
            throw CryptoError.decryptionFailed
        }
    }

    // MARK: - Private: ChaCha20-Poly1305

    private static func chachaEncrypt(_ plaintext: Data, key: SymmetricKey) throws -> Data {
        do {
            let sealed = try ChaChaPoly.seal(plaintext, using: key)
            return sealed.combined
        } catch {
            throw CryptoError.encryptionFailed
        }
    }

    private static func chachaDecrypt(_ blob: Data, key: SymmetricKey) throws -> Data {
        do {
            let box = try ChaChaPoly.SealedBox(combined: blob)
            return try ChaChaPoly.open(box, using: key)
        } catch {
            throw CryptoError.decryptionFailed
        }
    }

    // MARK: - Private: Second key for Maximum mode

    /// Derives the ChaCha20 layer key from the master key using SHA-256.
    private static func chachaKey(from master: SymmetricKey) -> SymmetricKey {
        let masterBytes = master.withUnsafeBytes { Data($0) }
        let info        = Data("vaultx.chacha20.layer2.v1".utf8)
        let hash        = SHA256.hash(data: masterBytes + info)
        return SymmetricKey(data: Data(hash))
    }

    /// Re-derives the master key through HKDF-SHA512 for enhanced KDF mode.
    /// Called only for Custom level with `enhancedKDF = true`.
    private static func enhancedKey(from key: SymmetricKey) -> SymmetricKey {
        let keyData = key.withUnsafeBytes { Data($0) }
        return HKDF<SHA512>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: keyData),
            salt: Data("vaultx.enhanced.kdf.v1".utf8),
            info: Data("VaultX-v2".utf8),
            outputByteCount: 32
        )
    }
}
