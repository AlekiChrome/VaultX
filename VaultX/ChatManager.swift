//
//  ChatManager.swift
//  VaultX
//
//  ObservableObject that drives all real-time messaging.
//
//  • Listens to /conversations where the current user is a participant.
//  • Per-conversation listeners on /conversations/{id}/messages.
//  • All plaintext is decrypted in memory using E2ECrypto — nothing hits Firestore
//    without being AES-256-GCM encrypted first.
//

import Foundation
import Combine
import CryptoKit
import FirebaseAuth
import FirebaseFirestore

// MARK: - Chat Manager

@MainActor
final class ChatManager: ObservableObject {

    // MARK: Published

    @Published private(set) var conversations: [VXConversation] = []
    @Published private(set) var messages: [String: [VXMessage]] = [:]  // convID → [VXMessage]

    // MARK: Private

    private let db = Firestore.firestore()
    private var convoListener:   ListenerRegistration?
    private var msgListeners: [String: ListenerRegistration] = [:]

    private var myUID: String? { Auth.auth().currentUser?.uid }

    // MARK: - Lifecycle

    /// Call when the user finishes registration / opens the Messages tab.
    func startListening() {
        guard let uid = myUID else { return }
        stopListening()   // tear down any stale listener

        convoListener = db.collection("conversations")
            .whereField("participants", arrayContains: uid)
            .order(by: "lastTimestamp", descending: true)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, let docs = snapshot?.documents, error == nil else { return }

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    var updated: [VXConversation] = []

                    for doc in docs {
                        guard var convo = try? doc.data(as: VXConversation.self) else { continue }

                        // Resolve the other participant's profile
                        let otherUID = convo.participants.first(where: { $0 != uid }) ?? ""
                        convo.otherUser = try? await FirebaseManager.shared.fetchUser(uid: otherUID)
                        updated.append(convo)
                    }

                    self.conversations = updated
                }
            }
    }

    /// Tear down all Firestore listeners (call on sign-out or scene background).
    func stopListening() {
        convoListener?.remove()
        convoListener = nil
        msgListeners.values.forEach { $0.remove() }
        msgListeners = [:]
        messages = [:]
    }

    // MARK: - Per-Conversation Message Listener

    /// Opens a real-time listener on a specific conversation's messages.
    /// Messages are decrypted in-memory immediately after retrieval.
    func listenToMessages(convID: String) {
        guard msgListeners[convID] == nil else { return }
        let identityKey = E2ECrypto.loadOrCreateIdentityKey()
        let uid = myUID

        let listener = db
            .collection("conversations")
            .document(convID)
            .collection("messages")
            .order(by: "timestamp")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self, let docs = snapshot?.documents, error == nil else { return }

                var decrypted: [VXMessage] = []
                for doc in docs {
                    guard var msg = try? doc.data(as: VXMessage.self) else { continue }

                    // Attempt in-memory decryption
                    if let payload = msg.payload(for: uid) {
                        msg.plaintext = (try? E2ECrypto.decrypt(
                            cipherBase64:       payload.cipherBase64,
                            ephemeralKeyBase64: payload.ephemeralKeyBase64,
                            identityPrivateKey: identityKey
                        )).flatMap { String(data: $0, encoding: .utf8) }
                    }

                    decrypted.append(msg)
                }

                Task { @MainActor [weak self] in
                    self?.messages[convID] = decrypted
                }
            }

        msgListeners[convID] = listener
    }

    /// Remove the per-conversation listener (call on view disappear).
    func stopListeningToMessages(convID: String) {
        msgListeners[convID]?.remove()
        msgListeners.removeValue(forKey: convID)
    }

    // MARK: - Send Message

    /// Encrypts `text` for `recipient` and writes it to Firestore.
    func sendMessage(text: String, to recipient: VXUser) async throws {
        guard let myUID else { throw ChatError.notSignedIn }

        // Decode recipient's Curve25519 public key
        guard
            let pubRaw = Data(base64Encoded: recipient.publicKey),
            let recipientPubKey = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: pubRaw)
        else { throw ChatError.invalidRecipientKey }

        // E2E encrypt
        let plainData = Data(text.utf8)
        let (cipherBase64, ephemeralKeyBase64) = try E2ECrypto.encrypt(
            plaintext: plainData,
            recipientPublicKey: recipientPubKey
        )

        // Second copy for ourselves, since only the recipient can open the first one
        let ownCopy = try E2ECrypto.encrypt(
            plaintext: plainData,
            recipientPublicKey: E2ECrypto.loadOrCreateIdentityKey().publicKey
        )

        let convID  = Self.conversationID(uid1: myUID, uid2: recipient.id ?? "")
        let msgRef  = db.collection("conversations").document(convID)
                       .collection("messages").document()

        // Write encrypted message
        let msgData: [String: Any] = [
            "senderUID":          myUID,
            "cipherBase64":       cipherBase64,
            "ephemeralKeyBase64": ephemeralKeyBase64,
            "senderCipherBase64":       ownCopy.cipherBase64,
            "senderEphemeralKeyBase64": ownCopy.ephemeralKeyBase64,
            "timestamp":          FieldValue.serverTimestamp()
        ]
        try await msgRef.setData(msgData)

        // Upsert conversation metadata
        try await db.collection("conversations").document(convID).setData([
            "id":            convID,
            "participants":  [myUID, recipient.id ?? ""],
            "lastSnippet":   cipherBase64,
            "lastTimestamp": FieldValue.serverTimestamp()
        ], merge: true)
    }

    // MARK: - Start a new conversation

    /// Returns the deterministic conversation ID for two users.
    /// Call this before navigating to ConversationView for a new chat.
    func conversationID(with recipient: VXUser) -> String {
        guard let uid = myUID else { return "" }
        return Self.conversationID(uid1: uid, uid2: recipient.id ?? "")
    }

    /// Returns (or creates in-memory) a VXConversation stub for `recipient`.
    /// Firestore will create the real document when the first message is sent.
    func stubConversation(with recipient: VXUser) -> VXConversation {
        let cid = conversationID(with: recipient)
        if let existing = conversations.first(where: { $0.id == cid }) {
            return existing
        }
        var stub = VXConversation(
            participants: [myUID ?? "", recipient.id ?? ""],
            lastSnippet: "",
            lastTimestamp: nil
        )
        // Manually assign id so ConversationView can use it
        // (Firestore will set @DocumentID on first real read)
        stub.otherUser = recipient
        return stub
    }

    // MARK: - Helpers

    static func conversationID(uid1: String, uid2: String) -> String {
        [uid1, uid2].sorted().joined(separator: "_")
    }

    // MARK: - Errors

    enum ChatError: LocalizedError {
        case notSignedIn, invalidRecipientKey
        var errorDescription: String? {
            switch self {
            case .notSignedIn:         return "You must be signed in to send messages."
            case .invalidRecipientKey: return "Could not load recipient's encryption key."
            }
        }
    }
}
