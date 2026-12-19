//
//  FindUserView.swift
//  VaultX
//
//  Search for another VaultX user by phone number to start an encrypted conversation.
//  Presented as a sheet from MessagesView when the user taps the compose button.
//

import SwiftUI

// MARK: - Find User View

struct FindUserView: View {

    @EnvironmentObject private var firebase:     FirebaseManager
    @EnvironmentObject private var chatManager:  ChatManager
    @EnvironmentObject private var callManager:  CallManager

    var onStartConversation: (VXConversation) -> Void

    @State private var phone:       String    = ""
    @State private var foundUser:   VXUser?   = nil
    @State private var isSearching: Bool      = false
    @State private var searched:    Bool      = false
    @State private var errorMsg:    String?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                VStack(spacing: 24) {

                    // ── Search field ───────────────────────────────────────────
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Find a VaultX user")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white.opacity(0.45))
                            .padding(.horizontal, 4)

                        HStack(spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "phone.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(.vxAccent.opacity(0.6))
                                TextField("+1 (555) 000-0000", text: $phone)
                                    .keyboardType(.phonePad)
                                    .font(.system(size: 16, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white)
                                    .submitLabel(.search)
                                    .onSubmit(searchUser)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .background(Color.vxCard)
                            .cornerRadius(14)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.vxAccent.opacity(0.25), lineWidth: 1)
                            )

                            Button(action: searchUser) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.black)
                                    .frame(width: 48, height: 48)
                                    .background(Color.vxAccent)
                                    .clipShape(Circle())
                                    .shadow(color: Color.vxAccent.opacity(0.5), radius: 8)
                            }
                            .disabled(isSearching)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)

                    // ── Error ──────────────────────────────────────────────────
                    if let err = errorMsg {
                        Text(err)
                            .font(.system(size: 13))
                            .foregroundColor(.vxRed)
                            .padding(.horizontal, 20)
                            .transition(.opacity)
                    }

                    // ── Loading ────────────────────────────────────────────────
                    if isSearching {
                        ProgressView("Searching…")
                            .tint(.vxAccent)
                            .foregroundColor(.white.opacity(0.5))
                            .padding(.top, 20)
                    }

                    // ── Result ─────────────────────────────────────────────────
                    else if let user = foundUser {
                        UserResultCard(
                            user: user,
                            onChat: { startConversation(with: user) },
                            onCall: { startEncryptedCall(to: user) }
                        )
                        .padding(.horizontal, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // ── Not found — offer regular call ─────────────────────────
                    else if searched {
                        RegularCallCard(phone: phone) {
                            callManager.callPhoneNumber(phone)
                            dismiss()
                        }
                        .padding(.horizontal, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // ── Placeholder ────────────────────────────────────────────
                    else {
                        VStack(spacing: 10) {
                            Image(systemName: "person.2.fill")
                                .font(.system(size: 36))
                                .foregroundColor(.white.opacity(0.07))
                            Text("Enter a phone number to find\nanother VaultX user.")
                                .font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.2))
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 20)
                    }

                    Spacer()

                    // ── Privacy note ───────────────────────────────────────────
                    HStack(spacing: 5) {
                        Image(systemName: "lock.fill").font(.system(size: 10))
                        Text("Phone numbers are never shared with other users")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(.white.opacity(0.2))
                    .padding(.bottom, 20)
                }
            }
            .navigationTitle("New Encrypted Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.vxAccent)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: foundUser == nil)
            .animation(.easeInOut(duration: 0.2), value: searched)
        }
    }

    // MARK: - Actions

    private func searchUser() {
        let trimmed = phone.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { errorMsg = "Enter a phone number to search."; return }
        isSearching = true; searched = false; foundUser = nil; errorMsg = nil

        Task {
            do {
                foundUser = try await firebase.findUser(byPhone: trimmed)
                searched  = true
            } catch {
                errorMsg = error.localizedDescription
            }
            isSearching = false
        }
    }

    private func startConversation(with user: VXUser) {
        let stub = chatManager.stubConversation(with: user)
        dismiss()
        onStartConversation(stub)
    }

    private func startEncryptedCall(to user: VXUser) {
        dismiss()
        Task { try? await callManager.startCall(to: user) }
    }
}

// MARK: - VaultX User Result Card

private struct UserResultCard: View {
    let user:   VXUser
    let onChat: () -> Void
    let onCall: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                // Avatar
                ZStack {
                    Circle()
                        .fill(Color.vxPurple.opacity(0.18))
                        .frame(width: 56, height: 56)
                        .overlay(Circle().stroke(Color.vxPurple.opacity(0.2), lineWidth: 1))
                    Text(user.initials)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundColor(.vxPurple)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(user.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                    HStack(spacing: 5) {
                        Image(systemName: "lock.fill").font(.system(size: 10))
                        Text("VaultX user · Encryption ready")
                            .font(.system(size: 12))
                    }
                    .foregroundColor(.vxAccent.opacity(0.7))
                }

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 14)

            Divider().background(Color.white.opacity(0.07))

            // Action buttons
            HStack(spacing: 0) {
                // Encrypted Message
                Button(action: onChat) {
                    HStack(spacing: 7) {
                        Image(systemName: "bubble.left.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Encrypted Message")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.vxPurple)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                }
                .buttonStyle(.plain)

                Divider()
                    .frame(width: 1)
                    .background(Color.white.opacity(0.07))
                    .padding(.vertical, 8)

                // Encrypted Call
                Button(action: onCall) {
                    HStack(spacing: 7) {
                        Image(systemName: "phone.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Encrypted Call")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.vxAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color.vxCard)
        .cornerRadius(18)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.vxPurple.opacity(0.2), lineWidth: 1)
        )
    }
}

// MARK: - Regular Call Card (non-VaultX users)

private struct RegularCallCard: View {
    let phone:  String
    let onCall: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            // Icon + label
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.06))
                        .frame(width: 64, height: 64)
                    Image(systemName: "person.fill.questionmark")
                        .font(.system(size: 26))
                        .foregroundColor(.white.opacity(0.35))
                }
                Text("Not on VaultX")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.7))
                Text("This number isn't a VaultX user.\nYou can still place a regular call.")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.35))
                    .multilineTextAlignment(.center)
            }

            // Regular call button
            Button(action: onCall) {
                HStack(spacing: 8) {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Call \(phone)")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.green.opacity(0.75))
                .cornerRadius(14)
            }
            .buttonStyle(.plain)

            // Disclaimer
            HStack(spacing: 5) {
                Image(systemName: "lock.open.fill").font(.system(size: 10))
                Text("Standard cellular call · Not end-to-end encrypted")
                    .font(.system(size: 11))
            }
            .foregroundColor(.white.opacity(0.2))
        }
        .padding(20)
        .background(Color.vxCard)
        .cornerRadius(18)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
        )
    }
}
