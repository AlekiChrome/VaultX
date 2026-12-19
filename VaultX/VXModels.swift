//
//  VXModels.swift
//  VaultX
//
//  Phase 3 Firestore-backed data models.
//  All of these are stored / retrieved from Firestore.
//  VXMessage.plaintext is computed in memory after decryption — never persisted.
//
//  Firestore schema:
//
//  /users/{uid}
//      phoneNumber:  String
//      displayName:  String
//      publicKey:    String   (base64 Curve25519)
//      fcmToken:     String?
//
//  /conversations/{convID}          convID = sorted([uid1,uid2]).joined(by:"_")
//      participants:     [String]
//      lastSnippet:      String     (encrypted — displayed as "🔒 New message")
//      lastTimestamp:    Timestamp
//
//  /conversations/{convID}/messages/{msgID}
//      senderUID:          String
//      cipherBase64:       String
//      ephemeralKeyBase64: String
//      senderCipherBase64:       String?  (same text, encrypted for the sender)
//      senderEphemeralKeyBase64: String?
//      timestamp:          Timestamp
//

import Foundation
import FirebaseFirestore

// MARK: - VXUser

struct VXUser: Codable, Identifiable, Hashable {
    @DocumentID var id: String?
    var phoneNumber:  String
    var displayName:  String
    var publicKey:    String    // base64 Curve25519 public key
    var fcmToken:     String?

    // Hashable / Equatable on id
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: VXUser, rhs: VXUser) -> Bool { lhs.id == rhs.id }

    /// Initials derived from displayName (up to 2 chars).
    var initials: String {
        let parts = displayName.split(separator: " ")
        if parts.count >= 2 {
            return String(parts[0].prefix(1) + parts[1].prefix(1)).uppercased()
        }
        return String(displayName.prefix(2)).uppercased()
    }
}

// MARK: - VXConversation

struct VXConversation: Identifiable, Codable, Hashable {
    static func == (lhs: VXConversation, rhs: VXConversation) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    @DocumentID var id: String?
    var participants:     [String]   // UIDs
    var lastSnippet:      String     // always encrypted; we show "🔒 New message" in UI
    @ServerTimestamp var lastTimestamp: Timestamp?

    // Populated client-side after Firestore read — not stored in Firestore
    var otherUser: VXUser?

    var lastDate: Date { lastTimestamp?.dateValue() ?? Date.distantPast }

    // CodingKeys excludes otherUser so Firestore Codable doesn't try to encode it
    enum CodingKeys: String, CodingKey {
        case id, participants, lastSnippet, lastTimestamp
    }
}

// MARK: - VXMessage

struct VXMessage: Identifiable, Codable {
    @DocumentID var id: String?
    var senderUID:          String
    var cipherBase64:       String
    var ephemeralKeyBase64: String
    /// The sender's own copy. Missing on messages sent by older versions.
    var senderCipherBase64:       String?
    var senderEphemeralKeyBase64: String?
    @ServerTimestamp var timestamp: Timestamp?

    // Decrypted in memory — never written to Firestore
    var plaintext: String?

    var date: Date { timestamp?.dateValue() ?? Date() }

    enum CodingKeys: String, CodingKey {
        case id, senderUID, cipherBase64, ephemeralKeyBase64
        case senderCipherBase64, senderEphemeralKeyBase64, timestamp
    }

    /// The encrypted copy that `uid` can open: their own copy if they sent it,
    /// otherwise the recipient's. Nil if an older version sent it without one.
    func payload(for uid: String?) -> (cipherBase64: String, ephemeralKeyBase64: String)? {
        guard senderUID == uid else { return (cipherBase64, ephemeralKeyBase64) }
        guard let senderCipherBase64, let senderEphemeralKeyBase64 else { return nil }
        return (senderCipherBase64, senderEphemeralKeyBase64)
    }
}
