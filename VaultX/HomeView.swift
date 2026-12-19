//
//  HomeView.swift
//  VaultX
//

import SwiftUI

struct HomeView: View {

    @EnvironmentObject private var settings:    EncryptionSettings
    @EnvironmentObject private var firebase:    FirebaseManager
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var chatManager: ChatManager

    @State private var showSettings    = false
    @State private var showCustomSheet = false
    @State private var showEncrypt     = false
    @State private var showDecrypt     = false

    private let customPink = Color(hex: "FF6FD8")

    var body: some View {
        NavigationStack {
            ZStack {
                // ── Background ───────────────────────────────────────
                Color.vxBackground.ignoresSafeArea()

                // Subtle ambient glow behind encryption card
                GeometryReader { geo in
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [activeColor.opacity(0.18), Color.clear],
                                center: .center,
                                startRadius: 0,
                                endRadius: 220
                            )
                        )
                        .frame(width: 440, height: 440)
                        .position(x: geo.size.width / 2, y: 260)
                        .animation(.easeInOut(duration: 0.6), value: settings.level)
                }
                .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {

                        // ── Status hero ──────────────────────────────
                        statusHero

                        // ── Encryption selector ──────────────────────
                        encryptionCard

                        // ── Quick access ─────────────────────────────
                        quickAccessGrid

                        Spacer(minLength: 24)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showEncrypt) {
                EncryptView().environmentObject(settings)
            }
            .sheet(isPresented: $showDecrypt) {
                DecryptView()
            }
            .sheet(isPresented: $showCustomSheet) {
                CustomEncryptionSheet(settings: settings, onConfigChange: { _ in })
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            HStack(spacing: 8) {
                Image("AppLogo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 30, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("VaultX")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundColor(.white)
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Button { showSettings = true } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.07))
                        .frame(width: 34, height: 34)
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                }
            }
        }
    }

    // MARK: - Status Hero

    private var statusHero: some View {
        HStack(spacing: 14) {
            // Avatar / initials
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.vxPurple.opacity(0.6), Color.vxAccent.opacity(0.4)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 52, height: 52)
                Text(firebase.currentUser?.initials ?? "VX")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(greeting)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.45))
                Text(firebase.currentUser?.displayName ?? "VaultX User")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
            }

            Spacer()

            // Protected badge
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.vxAccent)
                    .frame(width: 7, height: 7)
                    .shadow(color: .vxAccent, radius: 4)
                Text("Protected")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.vxAccent)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.vxAccent.opacity(0.1))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.vxAccent.opacity(0.2), lineWidth: 1))
        }
        .padding(14)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Encryption Card

    private var encryptionCard: some View {
        VStack(spacing: 16) {

            // Header row
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("ENCRYPTION LEVEL")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.3))
                        .tracking(1.4)
                    Text(levelDescription)
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
                Spacer()
                // Active badge with glow
                Text(settings.level.title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(activeColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(activeColor.opacity(0.15))
                    .clipShape(Capsule())
                    .shadow(color: activeColor.opacity(0.4), radius: 6)
            }

            // Three preset buttons
            HStack(spacing: 8) {
                ForEach([EncryptionLevel.standard, .high, .maximum], id: \.rawValue) { level in
                    presetButton(level: level)
                }
            }

            // Custom row
            customRow

            // Cipher tech line
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 11))
                    .foregroundColor(activeColor.opacity(0.7))
                Text(cipherLine)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.25))
                    .lineLimit(1)
            }
        }
        .padding(16)
        .background(
            ZStack {
                Color.vxCard
                // Inner glow tinted to active level
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(activeColor.opacity(0.04))
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [activeColor.opacity(0.35), activeColor.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: activeColor.opacity(0.08), radius: 16, y: 4)
        .animation(.easeInOut(duration: 0.3), value: settings.level)
    }

    private func presetButton(level: EncryptionLevel) -> some View {
        let isSelected = settings.level == level
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                settings.level = level
            }
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(level.color.opacity(isSelected ? 0.22 : 0.07))
                        .frame(width: 46, height: 46)
                    if isSelected {
                        Circle()
                            .stroke(level.color.opacity(0.5), lineWidth: 1.5)
                            .frame(width: 46, height: 46)
                    }
                    Image(systemName: isSelected ? "lock.fill" : "lock.open.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(isSelected ? level.color : .white.opacity(0.3))
                        .shadow(color: isSelected ? level.color.opacity(0.6) : .clear, radius: 6)
                }
                Text(level.title)
                    .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                    .foregroundColor(isSelected ? level.color : .white.opacity(0.4))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(isSelected ? level.color.opacity(0.07) : Color.white.opacity(0.03))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? level.color.opacity(0.3) : Color.white.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var customRow: some View {
        let isCustom = settings.level == .custom
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                settings.level = .custom
            }
            showCustomSheet = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(customPink.opacity(isCustom ? 0.18 : 0.09))
                        .frame(width: 36, height: 36)
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(customPink)
                        .shadow(color: isCustom ? customPink.opacity(0.5) : .clear, radius: 4)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Custom Pipeline")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(isCustom ? .white : .white.opacity(0.75))
                    Text(isCustom ? settings.customConfig.pipelineLabel : "Build your own encryption stack")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.38))
                        .lineLimit(1)
                }
                Spacer()
                if isCustom {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(customPink)
                        .shadow(color: customPink.opacity(0.5), radius: 4)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(isCustom ? customPink.opacity(0.6) : .white.opacity(0.18))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(isCustom ? customPink.opacity(0.08) : Color.white.opacity(0.03))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isCustom ? customPink.opacity(0.35) : Color.white.opacity(0.07), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Quick Access Grid

    private var quickAccessGrid: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                quickCard(
                    title: "Messages",
                    subtitle: "Encrypted chats",
                    icon: "bubble.left.and.bubble.right.fill",
                    color: .vxAccent,
                    badge: unreadCount,
                    action: nil
                )
                quickCard(
                    title: "Calls",
                    subtitle: "Secure voice",
                    icon: "phone.fill",
                    color: .vxPurple,
                    badge: nil,
                    action: nil
                )
            }
            HStack(spacing: 10) {
                quickCard(
                    title: "Vault",
                    subtitle: "Passwords & notes",
                    icon: "lock.fill",
                    color: .vxOrange,
                    badge: nil,
                    action: nil
                )
                quickCard(
                    title: "Photo Vault",
                    subtitle: "Encrypted media",
                    icon: "photo.stack.fill",
                    color: Color(hex: "FF6FD8"),
                    badge: nil,
                    action: nil
                )
            }
            HStack(spacing: 10) {
                quickCard(
                    title: "Encrypt",
                    subtitle: "Lock your text",
                    icon: "lock.doc.fill",
                    color: .vxAccent,
                    badge: nil,
                    action: { showEncrypt = true }
                )
                quickCard(
                    title: "Decrypt",
                    subtitle: "Unlock your text",
                    icon: "lock.open.fill",
                    color: .vxPurple,
                    badge: nil,
                    action: { showDecrypt = true }
                )
            }
        }
    }

    private func quickCard(title: String, subtitle: String, icon: String, color: Color, badge: Int?, action: (() -> Void)?) -> some View {
        Button(action: { action?() }) {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(color.opacity(0.15))
                        .frame(width: 42, height: 42)
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(color)
                        .shadow(color: color.opacity(0.4), radius: 4)
                }
                Spacer()
                if let count = badge, count > 0 {
                    Text("\(min(count, 99))")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(color)
                        .clipShape(Capsule())
                        .shadow(color: color.opacity(0.5), radius: 4)
                }
            }
            .padding(.bottom, 12)

            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.38))
                .padding(.top, 1)
        }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.vxCard)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.09), Color.white.opacity(0.03)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }

    // MARK: - Helpers

    private var activeColor: Color {
        settings.level == .custom ? customPink : settings.level.color
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 0..<12:  return "Good morning"
        case 12..<17: return "Good afternoon"
        default:      return "Good evening"
        }
    }

    private var levelDescription: String {
        switch settings.level {
        case .standard: return "Balanced security for everyday use"
        case .high:     return "Enhanced protection with HKDF"
        case .maximum:  return "Military-grade double cipher"
        case .custom:   return settings.customConfig.pipelineLabel
        }
    }

    private var cipherLine: String {
        settings.level == .custom
            ? "\(settings.customConfig.pipelineLabel) · Curve25519"
            : "\(settings.level.algorithm) · Curve25519 · DTLS-SRTP"
    }

    private var unreadCount: Int {
        chatManager.conversations.count
    }
}
