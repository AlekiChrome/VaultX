//
//  CallView.swift
//  VaultX
//
//  Full-screen active call UI.
//  Shown when callState is .outgoing, .connecting, or .active.
//

import SwiftUI

// MARK: - Call View

struct CallView: View {

    @EnvironmentObject private var callManager: CallManager
    @StateObject private var voiceEngine = VoiceModifierEngine.shared
    let user: VXUser

    @State private var pulse            = false
    @State private var showModifierPicker = false

    private var statusText: String {
        switch callManager.callState {
        case .outgoing:    return "Calling…"
        case .connecting:  return "Connecting…"
        case .active:      return callManager.durationString
        default:           return ""
        }
    }

    private var isActive: Bool {
        if case .active = callManager.callState { return true }
        return false
    }

    var body: some View {
        ZStack {
            // Background gradient
            LinearGradient(
                colors: [Color(hex: "0D0D1A"), Color(hex: "1A1A3E"), Color(hex: "0D0D1A")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                // ── Encryption badge ──────────────────────────────────────────
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.system(size: 11, weight: .semibold))
                    Text("DTLS-SRTP Encrypted · WebRTC")
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(0.3)
                }
                .foregroundColor(.vxAccent)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.vxAccent.opacity(0.1))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.vxAccent.opacity(0.2), lineWidth: 1))
                .padding(.bottom, 40)

                // ── Avatar ────────────────────────────────────────────────────
                ZStack {
                    // Outer pulse
                    Circle()
                        .stroke(Color.vxPurple.opacity(pulse ? 0.0 : 0.3), lineWidth: 2)
                        .frame(width: 160, height: 160)
                        .scaleEffect(pulse ? 1.25 : 1.0)
                        .animation(
                            isActive
                                ? .easeInOut(duration: 1.8).repeatForever(autoreverses: true)
                                : .default,
                            value: pulse
                        )

                    // Inner pulse
                    Circle()
                        .stroke(Color.vxPurple.opacity(pulse ? 0.0 : 0.2), lineWidth: 2)
                        .frame(width: 140, height: 140)
                        .scaleEffect(pulse ? 1.15 : 1.0)
                        .animation(
                            isActive
                                ? .easeInOut(duration: 1.8).repeatForever(autoreverses: true).delay(0.3)
                                : .default,
                            value: pulse
                        )

                    // Avatar circle
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.vxPurple.opacity(0.5), Color.vxPurple.opacity(0.2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 120, height: 120)
                        .overlay(Circle().stroke(Color.vxPurple.opacity(0.4), lineWidth: 1.5))
                        .shadow(color: Color.vxPurple.opacity(0.6), radius: 20)

                    Text(user.initials)
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .padding(.bottom, 28)

                // ── Name & status ─────────────────────────────────────────────
                VStack(spacing: 8) {
                    Text(user.displayName)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundColor(.white)

                    Text(statusText)
                        .font(.system(size: 16, weight: .medium, design: .monospaced))
                        .foregroundColor(isActive ? .vxAccent : .white.opacity(0.5))
                        .contentTransition(.numericText())
                        .animation(.easeInOut, value: statusText)
                }
                .padding(.bottom, 60)

                Spacer()

                // ── Controls ──────────────────────────────────────────────────
                HStack(spacing: 32) {
                    // Mute
                    CallControlButton(
                        icon:    callManager.isMuted ? "mic.slash.fill" : "mic.fill",
                        label:   callManager.isMuted ? "Unmute" : "Mute",
                        color:   callManager.isMuted ? .vxRed : .white,
                        bgColor: Color.white.opacity(0.1)
                    ) {
                        callManager.toggleMute()
                    }

                    // End call
                    CallControlButton(
                        icon:    "phone.down.fill",
                        label:   "End",
                        color:   .white,
                        bgColor: .vxRed,
                        size:    72
                    ) {
                        callManager.endCall()
                    }

                    // Speaker
                    CallControlButton(
                        icon:    callManager.isSpeaker ? "speaker.wave.3.fill" : "speaker.fill",
                        label:   "Speaker",
                        color:   callManager.isSpeaker ? .vxAccent : .white,
                        bgColor: Color.white.opacity(0.1)
                    ) {
                        callManager.toggleSpeaker()
                    }
                }
                .padding(.bottom, 20)

                // ── Voice modifier row ─────────────────────────────────────────
                Button(action: { showModifierPicker = true }) {
                    HStack(spacing: 8) {
                        Image(systemName: voiceEngine.currentModifier.icon)
                            .font(.system(size: 13, weight: .semibold))
                        Text(voiceEngine.currentModifier == .none
                             ? "Voice Modifier"
                             : voiceEngine.currentModifier.label)
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(voiceEngine.currentModifier == .none
                                     ? .white.opacity(0.35)
                                     : .vxAccent)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.07))
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(
                            voiceEngine.currentModifier == .none
                                ? Color.white.opacity(0.1)
                                : Color.vxAccent.opacity(0.35),
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(.plain)
                .padding(.bottom, 44)
            }
        }
        .onAppear { pulse = isActive }
        .onChange(of: isActive) { pulse = isActive }
        .sheet(isPresented: $showModifierPicker) {
            VoiceModifierPickerSheet(engine: voiceEngine)
                .presentationDetents([.height(420)])
                .presentationDragIndicator(.visible)
        }
    }
}

// MARK: - Voice Modifier Picker Sheet

private struct VoiceModifierPickerSheet: View {
    @ObservedObject var engine: VoiceModifierEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // Header
                VStack(spacing: 6) {
                    Image(systemName: "theatermasks.fill")
                        .font(.system(size: 22))
                        .foregroundColor(.vxAccent)
                    Text("Voice Modifier")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Text("Protect your identity during calls")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.4))
                }
                .padding(.top, 28)
                .padding(.bottom, 24)

                // Modifier grid
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                          spacing: 12) {
                    ForEach(VoiceModifier.allCases) { modifier in
                        ModifierCell(modifier: modifier,
                                     isSelected: engine.currentModifier == modifier) {
                            engine.apply(modifier)
                            // Short delay so user sees the selection, then dismiss
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { dismiss() }
                        }
                    }
                }
                .padding(.horizontal, 20)

                Spacer()

                // Warning note
                HStack(spacing: 5) {
                    Image(systemName: "info.circle").font(.system(size: 10))
                    Text("Voice modification applies to both VaultX and regular calls")
                        .font(.system(size: 11))
                }
                .foregroundColor(.white.opacity(0.2))
                .padding(.bottom, 28)
            }
        }
    }
}

// MARK: - Modifier Cell

private struct ModifierCell: View {
    let modifier:   VoiceModifier
    let isSelected: Bool
    let onTap:      () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isSelected ? Color.vxAccent.opacity(0.18) : Color.white.opacity(0.06))
                        .frame(width: 52, height: 52)
                        .overlay(
                            Circle().stroke(
                                isSelected ? Color.vxAccent.opacity(0.6) : Color.clear,
                                lineWidth: 1.5
                            )
                        )
                    Image(systemName: modifier.icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(isSelected ? .vxAccent : .white.opacity(0.45))
                }

                VStack(spacing: 2) {
                    Text(modifier.label)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(isSelected ? .white : .white.opacity(0.6))
                    Text(modifier.description)
                        .font(.system(size: 10))
                        .foregroundColor(.white.opacity(0.28))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Color.vxAccent.opacity(0.08) : Color.vxCard)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isSelected ? Color.vxAccent.opacity(0.25) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Call Control Button

struct CallControlButton: View {
    let icon:    String
    let label:   String
    let color:   Color
    let bgColor: Color
    var size:    CGFloat = 58
    let action:  () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(bgColor)
                        .frame(width: size, height: size)
                        .shadow(color: bgColor == .vxRed ? Color.vxRed.opacity(0.5) : .clear, radius: 12)
                    Image(systemName: icon)
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundColor(color)
                }
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.55))
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Duration Formatter

extension CallManager {
    var durationString: String {
        let h = Int(callDuration) / 3600
        let m = (Int(callDuration) % 3600) / 60
        let s = Int(callDuration) % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }
}
