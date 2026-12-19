//
//  ConversationView.swift
//  VaultX
//
//  Real-time end-to-end encrypted conversation powered by Firebase + Curve25519.
//  Messages are decrypted in memory by ChatManager; this view just displays them.
//

import SwiftUI
import FirebaseAuth
import FirebaseCore

// MARK: - Conversation View

struct ConversationView: View {

    let conversation: VXConversation

    @EnvironmentObject private var chatManager: ChatManager

    @State private var messageText = ""
    @State private var sendError:  String?
    @FocusState private var inputFocused: Bool

    private var convID: String { conversation.id ?? ChatManager.conversationID(uid1: myUID, uid2: otherUID) }
    private var myUID:    String { Auth.auth().currentUser?.uid ?? "" }
    private var otherUID: String { conversation.participants.first(where: { $0 != myUID }) ?? "" }
    private var otherName: String { conversation.otherUser?.displayName ?? "Chat" }

    private var sortedMessages: [VXMessage] {
        (chatManager.messages[convID] ?? []).sorted { ($0.timestamp?.dateValue() ?? Date()) < ($1.timestamp?.dateValue() ?? Date()) }
    }

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 0) {

                // ── Encryption banner ─────────────────────────────────────────
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("End-to-end encrypted · Curve25519 + AES-256-GCM")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(.vxAccent)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .background(Color.vxAccent.opacity(0.08))
                .overlay(
                    Rectangle().fill(Color.vxAccent.opacity(0.15)).frame(height: 1),
                    alignment: .bottom
                )

                // ── Message list ──────────────────────────────────────────────
                ScrollViewReader { proxy in
                    ScrollView {
                        if sortedMessages.isEmpty {
                            emptyState
                        } else {
                            LazyVStack(spacing: 10) {
                                ForEach(sortedMessages) { msg in
                                    E2EMessageBubble(
                                        message: msg,
                                        isMine: msg.senderUID == myUID
                                    )
                                    .id(msg.id)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        }
                    }
                    .onChange(of: sortedMessages.count) {
                        if let last = sortedMessages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                // ── Send error ────────────────────────────────────────────────
                if let err = sendError {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundColor(.vxRed)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 4)
                        .transition(.opacity)
                }

                // ── Input bar ─────────────────────────────────────────────────
                ChatInputBar(text: $messageText, focused: $inputFocused, onSend: sendMessage)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.vxBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(otherName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.vxAccent)
                            .frame(width: 6, height: 6)
                            .shadow(color: Color.vxAccent.opacity(0.8), radius: 3)
                        Text("Encrypted")
                            .font(.system(size: 11))
                            .foregroundColor(.vxAccent)
                    }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 14) {
                    Button(action: {}) {
                        Image(systemName: "video.fill").foregroundColor(.vxAccent)
                    }
                    Button(action: {}) {
                        Image(systemName: "phone.fill").foregroundColor(.vxAccent)
                    }
                }
            }
        }
        .onAppear  { chatManager.listenToMessages(convID: convID) }
        .onDisappear { chatManager.stopListeningToMessages(convID: convID) }
    }

    // MARK: Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 36))
                .foregroundColor(.vxAccent.opacity(0.25))
            VStack(spacing: 6) {
                Text("Say hello to \(otherName)")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.4))
                Text("Every message is encrypted before it leaves your device.")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.22))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
        .padding(.horizontal, 32)
    }

    // MARK: Send action

    private func sendMessage() {
        let trimmed = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let recipient = conversation.otherUser else { return }
        messageText = ""
        sendError   = nil

        Task {
            do {
                try await chatManager.sendMessage(text: trimmed, to: recipient)
            } catch {
                sendError = error.localizedDescription
            }
        }
    }
}

// MARK: - E2E Message Bubble

struct E2EMessageBubble: View {
    let message: VXMessage
    let isMine:  Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if isMine { Spacer(minLength: 64) }

            VStack(alignment: isMine ? .trailing : .leading, spacing: 5) {

                if let plaintext = message.plaintext {
                    // Decrypted content
                    Text(plaintext)
                        .font(.system(size: 15))
                        .foregroundColor(isMine ? .black : .white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(isMine ? Color.vxAccent : Color.vxCard)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(
                            color: isMine ? Color.vxAccent.opacity(0.3) : .clear,
                            radius: 8, y: 2
                        )
                } else {
                    // Could not decrypt (e.g. sent from another device)
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill").font(.system(size: 11))
                        Text("Encrypted message")
                            .font(.system(size: 14))
                            .italic()
                    }
                    .foregroundColor(.white.opacity(0.3))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.vxCard)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                // Timestamp + lock
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill").font(.system(size: 8))
                    Text(message.date, style: .time).font(.system(size: 10))
                }
                .foregroundColor(.white.opacity(0.22))
            }

            if !isMine { Spacer(minLength: 64) }
        }
    }
}

// MARK: - Chat Input Bar

struct ChatInputBar: View {
    @Binding var text:     String
    var focused:           FocusState<Bool>.Binding
    let onSend:            () -> Void

    var body: some View {
        HStack(spacing: 10) {
            // Text field
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.vxAccent.opacity(0.5))
                TextField("Encrypted message…", text: $text)
                    .font(.system(size: 15))
                    .foregroundColor(.white)
                    .focused(focused)
                    .submitLabel(.send)
                    .onSubmit(onSend)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color.vxCard)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(focused.wrappedValue ? Color.vxAccent.opacity(0.45) : Color.clear, lineWidth: 1)
            )
            .animation(.easeInOut(duration: 0.2), value: focused.wrappedValue)

            // Send button
            Button(action: onSend) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.black)
                    .frame(width: 42, height: 42)
                    .background(
                        text.trimmingCharacters(in: .whitespaces).isEmpty
                            ? Color.vxCard : Color.vxAccent
                    )
                    .clipShape(Circle())
                    .shadow(
                        color: text.trimmingCharacters(in: .whitespaces).isEmpty
                            ? .clear : Color.vxAccent.opacity(0.55),
                        radius: 8
                    )
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: text.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Color.vxBackground
                .shadow(color: .black.opacity(0.35), radius: 14, y: -4)
        )
    }
}
