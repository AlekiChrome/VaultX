//
//  MessagesView.swift
//  VaultX
//
//  Phase 3: Firebase-backed, end-to-end encrypted messaging.
//  Shows the user registration flow if not signed in,
//  then real-time conversations from Firestore.
//

import SwiftUI
import FirebaseCore

// MARK: - Messages View

struct MessagesView: View {

    @EnvironmentObject private var firebase:    FirebaseManager
    @EnvironmentObject private var chatManager: ChatManager

    @State private var searchText        = ""
    @State private var showSMS           = false
    @State private var showFindUser      = false
    @State private var showRegistration  = false
    @State private var pendingConversation: VXConversation?
    @State private var navigateToConvID: String?

    // MARK: Filtered conversations

    var filtered: [VXConversation] {
        guard !searchText.isEmpty else { return chatManager.conversations }
        return chatManager.conversations.filter {
            $0.otherUser?.displayName.localizedCaseInsensitiveContains(searchText) == true
        }
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                if !firebase.isRegistered {
                    notRegisteredState
                } else if chatManager.conversations.isEmpty && searchText.isEmpty {
                    emptyState
                } else {
                    conversationList
                }
            }
            .searchable(text: $searchText, prompt: "Search conversations")
            .navigationTitle("Messages")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        // Encrypted SMS (works without registration)
                        Button(action: { showSMS = true }) {
                            HStack(spacing: 5) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 10, weight: .bold))
                                Image(systemName: "message.fill")
                                    .font(.system(size: 16))
                            }
                            .foregroundColor(.vxPurple)
                        }

                        // New VaultX-to-VaultX conversation
                        Button(action: {
                            if firebase.isRegistered { showFindUser = true }
                            else { showRegistration = true }
                        }) {
                            Image(systemName: "square.and.pencil")
                                .foregroundColor(.vxAccent)
                        }
                    }
                }
            }
            // Navigate to a conversation after finding a user
            .navigationDestination(item: $pendingConversation) { conv in
                ConversationView(conversation: conv)
            }
            .sheet(isPresented: $showSMS) {
                EncryptedSMSView()
            }
            .sheet(isPresented: $showFindUser) {
                FindUserView { conversation in
                    pendingConversation = conversation
                }
            }
            .fullScreenCover(isPresented: $showRegistration) {
                UserRegistrationView {
                    showRegistration = false
                    chatManager.startListening()
                }
            }
        }
        .onAppear {
            if firebase.isRegistered {
                chatManager.startListening()
            }
        }
        .onChange(of: firebase.isRegistered) {
            if firebase.isRegistered { chatManager.startListening() }
            else { chatManager.stopListening() }
        }
    }

    // MARK: - Conversation List

    private var conversationList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(filtered) { conv in
                    NavigationLink(value: conv) {
                        ConversationRow(conversation: conv)
                    }
                    .buttonStyle(.plain)
                    .navigationDestination(for: VXConversation.self) { conv in
                        ConversationView(conversation: conv)
                    }

                    Divider()
                        .background(Color.white.opacity(0.06))
                        .padding(.leading, 86)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
    }

    // MARK: - Not Registered State

    private var notRegisteredState: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.vxPurple.opacity(0.08))
                    .frame(width: 130, height: 130)
                Circle()
                    .fill(Color.vxPurple.opacity(0.14))
                    .frame(width: 90, height: 90)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundColor(.vxPurple.opacity(0.6))
                    .shadow(color: Color.vxPurple.opacity(0.6), radius: 10)
            }

            VStack(spacing: 8) {
                Text("VaultX Messaging")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("Zero-knowledge · End-to-end encrypted\nVerify your phone to get started.")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.35))
                    .multilineTextAlignment(.center)
            }

            Button(action: { showRegistration = true }) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 13))
                    Text("Enable Encrypted Messaging")
                        .font(.system(size: 14, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(
                    LinearGradient(
                        colors: [Color.vxPurple, Color(hex: "9B81FF")],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .cornerRadius(16)
                .shadow(color: Color.vxPurple.opacity(0.5), radius: 12)
            }
            .buttonStyle(.plain)

            // Encrypted SMS fallback
            Button(action: { showSMS = true }) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.system(size: 11))
                    Text("Or send an Encrypted SMS now")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundColor(.white.opacity(0.35))
            }

            Spacer()
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Empty State (registered but no conversations)

    private var emptyState: some View {
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.vxAccent.opacity(0.07))
                    .frame(width: 120, height: 120)
                Circle()
                    .fill(Color.vxAccent.opacity(0.13))
                    .frame(width: 84, height: 84)
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundColor(.vxAccent.opacity(0.5))
            }

            VStack(spacing: 8) {
                Text("No Messages Yet")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("Find a VaultX user to start an\nend-to-end encrypted conversation.")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.35))
                    .multilineTextAlignment(.center)
            }

            Button(action: { showFindUser = true }) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 13))
                    Text("Start Encrypted Chat")
                        .font(.system(size: 14, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(
                    LinearGradient(
                        colors: [Color.vxPurple, Color(hex: "9B81FF")],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .cornerRadius(16)
                .shadow(color: Color.vxPurple.opacity(0.5), radius: 12)
            }
            .buttonStyle(.plain)

            // Encryption badge
            HStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.system(size: 11))
                Text("Curve25519 · AES-256-GCM · Zero knowledge")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundColor(.white.opacity(0.3))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.05))
            .cornerRadius(20)

            Spacer()
        }
        .padding(.horizontal, 32)
    }
}

// MARK: - Conversation Row

struct ConversationRow: View {
    let conversation: VXConversation

    private var timeString: String {
        guard let date = conversation.lastTimestamp?.dateValue() else { return "" }
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            let fmt = DateFormatter(); fmt.timeStyle = .short
            return fmt.string(from: date)
        }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        let fmt = DateFormatter(); fmt.dateFormat = "MMM d"
        return fmt.string(from: date)
    }

    var body: some View {
        HStack(spacing: 14) {
            // Avatar
            ZStack {
                Circle()
                    .fill(Color.vxPurple.opacity(0.18))
                    .frame(width: 52, height: 52)
                    .overlay(Circle().stroke(Color.vxPurple.opacity(0.15), lineWidth: 1))
                Text(conversation.otherUser?.initials ?? "?")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(.vxPurple)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(conversation.otherUser?.displayName ?? "Unknown")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Text(timeString)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.35))
                }

                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.vxAccent)
                    Text("🔒 New message")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.35))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color.vxBackground)
    }
}

#Preview {
    MessagesView()
        .environmentObject(FirebaseManager.shared)
        .environmentObject(ChatManager())
}
