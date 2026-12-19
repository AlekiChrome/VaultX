//
//  E2ECrypto.swift
//  VaultX
//
//  Curve25519 ECDH + HKDF-SHA256 for end-to-end encrypted messaging.
//  Each message uses an ephemeral Curve25519 key pair (ECIES), so no two
//  messages share a key. This is not forward secrecy: anyone who gets the
//  recipient's identity private key can open past messages sent to them.
//
//  Wire format stored in Firestore:
//    cipherBase64       — AES-256-GCM(plaintext), base64
//    ephemeralKeyBase64 — sender's ephemeral Curve25519 public key, base64
//
//  Decryption:
//    sharedSecret = ECDH(recipientPrivateKey, ephemeralPublicKey)
//    aesKey       = HKDF-SHA256(sharedSecret, salt:"VaultX-E2E-v1", info:ephemeralPublicKey)
//    plaintext    = AES-256-GCM.open(cipherBlob, key:aesKey)
//

import Foundation
import CryptoKit

// MARK: - E2E Crypto Engine

struct E2ECrypto {

    // MARK: - Keychain key

    private static let kIdentityPrivateKey = "vaultx.e2e.identityPrivateKey"

    // MARK: - Identity Key Management

    /// Returns the device's Curve25519 identity private key, creating and
    /// persisting it the first time it is called.
    static func loadOrCreateIdentityKey() -> Curve25519.KeyAgreement.PrivateKey {
        if let raw = Keychain.load(key: kIdentityPrivateKey),
           let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) {
            return key
        }
        let newKey = Curve25519.KeyAgreement.PrivateKey()
        Keychain.save(newKey.rawRepresentation, key: kIdentityPrivateKey)
        return newKey
    }

    /// Base64-encoded Curve25519 public key for the current device.
    /// This is uploaded to Firestore on registration so others can encrypt to us.
    static func identityPublicKeyBase64() -> String {
        loadOrCreateIdentityKey().publicKey.rawRepresentation.base64EncodedString()
    }

    // MARK: - Encrypt

    /// Encrypts `plaintext` for a recipient.
    /// - Parameter plaintext: Raw message bytes.
    /// - Parameter recipientPublicKey: Recipient's Curve25519 public key (from Firestore).
    /// - Returns: (cipherBase64, ephemeralKeyBase64) — both stored as Firestore fields.
    static func encrypt(
        plaintext: Data,
        recipientPublicKey: Curve25519.KeyAgreement.PublicKey
    ) throws -> (cipherBase64: String, ephemeralKeyBase64: String) {

        // 1. Ephemeral key pair — new for every message, so each has its own AES key
        let ephemeralPrivate = Curve25519.KeyAgreement.PrivateKey()
        let ephemeralPublic  = ephemeralPrivate.publicKey

        // 2. X25519 shared secret
        let sharedSecret = try ephemeralPrivate.sharedSecretFromKeyAgreement(with: recipientPublicKey)

        // 3. HKDF-SHA256 → 256-bit AES key
        let aesKey: SymmetricKey = sharedSecret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data("VaultX-E2E-v1".utf8),
            sharedInfo: ephemeralPublic.rawRepresentation,
            outputByteCount: 32
        )

        // 4. AES-256-GCM encrypt (delegates to existing CryptoEngine)
        let cipherData = try CryptoEngine.encrypt(plaintext, using: aesKey)

        return (
            cipherBase64:       cipherData.base64EncodedString(),
            ephemeralKeyBase64: ephemeralPublic.rawRepresentation.base64EncodedString()
        )
    }

    // MARK: - Decrypt

    /// Decrypts a message using our identity private key.
    /// - Parameter cipherBase64:       AES-GCM blob, base64.
    /// - Parameter ephemeralKeyBase64: Sender's ephemeral public key, base64.
    /// - Parameter identityPrivateKey: Our Curve25519 identity private key.
    static func decrypt(
        cipherBase64: String,
        ephemeralKeyBase64: String,
        identityPrivateKey: Curve25519.KeyAgreement.PrivateKey
    ) throws -> Data {

        guard
            let cipherData      = Data(base64Encoded: cipherBase64),
            let ephemeralRaw    = Data(base64Encoded: ephemeralKeyBase64),
            let ephemeralPublic = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: ephemeralRaw)
        else { throw E2EError.invalidPayload }

        // 1. X25519 shared secret
        let sharedSecret = try identityPrivateKey.sharedSecretFromKeyAgreement(with: ephemeralPublic)

        // 2. HKDF-SHA256 → AES key (must match encryption parameters exactly)
        let aesKey: SymmetricKey = sharedSecret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: Data("VaultX-E2E-v1".utf8),
            sharedInfo: ephemeralPublic.rawRepresentation,
            outputByteCount: 32
        )

        // 3. AES-256-GCM decrypt
        return try CryptoEngine.decrypt(cipherData, using: aesKey)
    }

    // MARK: - Errors

    enum E2EError: LocalizedError {
        case invalidPayload
        var errorDescription: String? { "Invalid encrypted payload — cannot decrypt." }
    }
}
