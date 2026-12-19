//
//  CallsView.swift
//  VaultX
//
//  Phase 4: Encrypted calls tab.
//  WebRTC + CallKit + Firestore signaling.
//

import SwiftUI

struct CallsView: View {

    @EnvironmentObject private var callManager: CallManager
    @EnvironmentObject private var firebase:    FirebaseManager

    @State private var showFindUser = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                // Active / incoming call overlay
                callOverlay

                VStack(spacing: 0) {
                    // Encryption banner
                    EncryptedCallsBanner()
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .padding(.bottom, 8)

                    if callManager.recentCalls.isEmpty {
                        emptyState
                    } else {
                        recentCallsList
                    }
                }
            }
            .navigationTitle("Calls")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showFindUser = true }) {
                        Image(systemName: "phone.badge.plus")
                            .foregroundColor(.vxAccent)
                    }
                }
            }
            .sheet(isPresented: $showFindUser) {
                FindUserView { conversation in
                    if let user = conversation.otherUser {
                        Task { try? await callManager.startCall(to: user) }
                    }
                }
            }
        }
        .onAppear { callManager.startListening() }
    }

    // MARK: - Call Overlay

    @ViewBuilder
    private var callOverlay: some View {
        switch callManager.callState {
        case .incoming(let callID, let user):
            IncomingCallView(callID: callID, user: user)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(10)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: UUID())

        case .outgoing(let user):
            CallView(user: user)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(10)

        case .connecting:
            if case .outgoing(let user) = callManager.callState {
                CallView(user: user).zIndex(10)
            }

        case .active(let user):
            CallView(user: user)
                .transition(.opacity)
                .zIndex(10)

        case .idle:
            EmptyView()
        }
    }

    // MARK: - Recent Calls

    private var recentCallsList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(callManager.recentCalls) { record in
                    CallRecordRow(record: record) {
                        Task { try? await callManager.startCall(to: record.user) }
                    }
                    Divider()
                        .background(Color.white.opacity(0.06))
                        .padding(.leading, 84)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.vxRed.opacity(0.07))
                    .frame(width: 120, height: 120)
                Circle()
                    .fill(Color.vxRed.opacity(0.13))
                    .frame(width: 84, height: 84)
                Image(systemName: "phone.fill")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundColor(.vxRed.opacity(0.5))
            }

            VStack(spacing: 8) {
                Text("No Calls Yet")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text("Start an end-to-end encrypted call\nwith any VaultX user.")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.35))
                    .multilineTextAlignment(.center)
            }

            Button(action: { showFindUser = true }) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").font(.system(size: 13))
                    Text("Start Encrypted Call")
                        .font(.system(size: 14, weight: .semibold))
                    Image(systemName: "arrow.right").font(.system(size: 12))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(
                    LinearGradient(
                        colors: [Color.vxRed, Color(hex: "FF9B9B")],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
                .cornerRadius(16)
                .shadow(color: Color.vxRed.opacity(0.45), radius: 12)
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.system(size: 11))
                Text("WebRTC · DTLS-SRTP · End-to-end encrypted")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundColor(.white.opacity(0.25))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.04))
            .cornerRadius(20)

            Spacer()
        }
        .padding(.horizontal, 32)
    }
}

// MARK: - Encrypted Calls Banner

struct EncryptedCallsBanner: View {
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.vxAccent.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.vxAccent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Encrypted Voice & Video")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Text("WebRTC · DTLS-SRTP · Zero knowledge")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.4))
            }
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundColor(.vxAccent)
                .shadow(color: Color.vxAccent.opacity(0.6), radius: 4)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.vxCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.vxAccent.opacity(0.15), lineWidth: 1)
                )
        )
    }
}

// MARK: - Call Record Row

struct CallRecordRow: View {
    let record: VXCallRecord
    let onCall: () -> Void

    private var iconName: String {
        record.direction == .outgoing
            ? "phone.arrow.up.right.fill"
            : "phone.arrow.down.left.fill"
    }

    private var iconColor: Color {
        switch record.outcome {
        case .connected: return record.direction == .outgoing ? .vxPurple : .vxAccent
        case .missed, .declined: return .vxRed
        }
    }

    private var outcomeLabel: String {
        switch record.outcome {
        case .connected: return record.duration.map { formatDuration($0) } ?? "Connected"
        case .missed:    return "Missed"
        case .declined:  return "Declined"
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(iconColor.opacity(0.15))
                    .frame(width: 52, height: 52)
                Text(record.user.initials)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(iconColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(record.user.displayName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(record.outcome == .missed ? .vxRed : .white)
                HStack(spacing: 6) {
                    Image(systemName: iconName).font(.system(size: 11)).foregroundColor(iconColor)
                    Text(outcomeLabel).font(.system(size: 13)).foregroundColor(iconColor.opacity(0.8))
                    HStack(spacing: 3) {
                        Image(systemName: "lock.fill").font(.system(size: 8, weight: .bold))
                        Text("Encrypted").font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(.vxAccent)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color.vxAccent.opacity(0.1)).cornerRadius(20)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text(record.timestamp, style: .relative)
                    .font(.system(size: 11)).foregroundColor(.white.opacity(0.3))
                Button(action: onCall) {
                    Image(systemName: "phone.fill")
                        .font(.system(size: 14)).foregroundColor(.vxAccent)
                        .frame(width: 36, height: 36)
                        .background(Color.vxAccent.opacity(0.12)).clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .background(Color.vxBackground)
    }

    private func formatDuration(_ t: TimeInterval) -> String {
        String(format: "%d:%02d", Int(t) / 60, Int(t) % 60)
    }
}

#Preview {
    CallsView()
        .environmentObject(CallManager())
        .environmentObject(FirebaseManager.shared)
}
