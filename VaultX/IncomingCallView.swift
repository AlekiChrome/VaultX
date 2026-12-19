//
//  IncomingCallView.swift
//  VaultX
//
//  Shown when a call arrives while the app is in the foreground.
//  CallKit handles the lock-screen / background UI automatically.
//

import SwiftUI

struct IncomingCallView: View {

    @EnvironmentObject private var callManager: CallManager
    let callID: String
    let user:   VXUser

    @State private var pulse   = false
    @State private var isLoading = false

    var body: some View {
        ZStack {
            // Blurred dark backdrop
            Color.black.opacity(0.85).ignoresSafeArea()
                .background(.ultraThinMaterial)

            VStack(spacing: 0) {
                Spacer()

                // ── Encryption badge ──────────────────────────────────────────
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.system(size: 11))
                    Text("Encrypted Call · DTLS-SRTP")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(.vxAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.vxAccent.opacity(0.1))
                .clipShape(Capsule())
                .padding(.bottom, 36)

                // ── Avatar ────────────────────────────────────────────────────
                ZStack {
                    Circle()
                        .stroke(Color.vxPurple.opacity(pulse ? 0.0 : 0.35), lineWidth: 2)
                        .frame(width: 150, height: 150)
                        .scaleEffect(pulse ? 1.3 : 1.0)
                        .animation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true), value: pulse)

                    Circle()
                        .fill(Color.vxPurple.opacity(0.25))
                        .frame(width: 110, height: 110)
                        .overlay(Circle().stroke(Color.vxPurple.opacity(0.4), lineWidth: 1.5))
                        .shadow(color: Color.vxPurple.opacity(0.7), radius: 18)

                    Text(user.initials)
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .padding(.bottom, 24)

                // ── Name & label ──────────────────────────────────────────────
                VStack(spacing: 8) {
                    Text(user.displayName)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(.white)

                    Text("Incoming Encrypted Call")
                        .font(.system(size: 15))
                        .foregroundColor(.white.opacity(0.45))
                }
                .padding(.bottom, 60)

                Spacer()

                // ── Decline / Accept ──────────────────────────────────────────
                HStack(spacing: 56) {
                    // Decline
                    VStack(spacing: 10) {
                        Button(action: { callManager.declineCall(callID: callID) }) {
                            ZStack {
                                Circle()
                                    .fill(Color.vxRed)
                                    .frame(width: 72, height: 72)
                                    .shadow(color: Color.vxRed.opacity(0.55), radius: 14)
                                Image(systemName: "phone.down.fill")
                                    .font(.system(size: 26, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                        }
                        .buttonStyle(.plain)
                        Text("Decline")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                    }

                    // Accept
                    VStack(spacing: 10) {
                        Button(action: acceptCall) {
                            ZStack {
                                Circle()
                                    .fill(Color.vxAccent)
                                    .frame(width: 72, height: 72)
                                    .shadow(color: Color.vxAccent.opacity(0.55), radius: 14)
                                if isLoading {
                                    ProgressView().tint(.black)
                                } else {
                                    Image(systemName: "phone.fill")
                                        .font(.system(size: 26, weight: .semibold))
                                        .foregroundColor(.black)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoading)
                        Text("Accept")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.white.opacity(0.5))
                    }
                }
                .padding(.bottom, 70)
            }
        }
        .onAppear { pulse = true }
    }

    private func acceptCall() {
        isLoading = true
        Task {
            try? await callManager.acceptCall(callID: callID)
            isLoading = false
        }
    }
}
