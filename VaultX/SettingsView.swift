//
//  SettingsView.swift
//  VaultX
//
//  App settings: encryption level, biometrics, account, about.
//  Presented as a sheet from HomeView's bell/settings button.
//

import SwiftUI
import UIKit
import LocalAuthentication
import CryptoKit

struct SettingsView: View {

    @EnvironmentObject private var settings:    EncryptionSettings
    @EnvironmentObject private var authManager: AuthManager
    @EnvironmentObject private var firebase:    FirebaseManager
    @StateObject private var voiceEngine = VoiceModifierEngine.shared

    @Environment(\.dismiss) private var dismiss

    @State private var showSignOutConfirm    = false
    @State private var showModifierPicker    = false
    @State private var showCustomSheet       = false
    @State private var showChangePIN         = false
    @State private var showEncryptionKeys    = false
    @State private var showLibraries         = false
    @State private var toastMessage          = ""
    @State private var showToast             = false
    @State private var appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {

                        // ── Profile ────────────────────────────────────────────
                        if let user = firebase.currentUser {
                            profileCard(user: user)
                        }

                        // ── Encryption ─────────────────────────────────────────
                        settingsSection(title: "ENCRYPTION") {
                            VStack(spacing: 0) {
                                let presets: [EncryptionLevel] = [.standard, .high, .maximum]
                                ForEach(presets, id: \.rawValue) { level in
                                    EncryptionLevelRow(
                                        level: level,
                                        isSelected: settings.level == level
                                    ) {
                                        withAnimation { settings.level = level }
                                    }
                                    if level != presets.last {
                                        Divider().background(Color.white.opacity(0.06)).padding(.leading, 56)
                                    }
                                }
                            }
                        }

                        // ── Custom Encryption ──────────────────────────────────
                        settingsSection(title: "CUSTOM ENCRYPTION") {
                            customEncryptionRow
                        }

                        // ── Security ───────────────────────────────────────────
                        settingsSection(title: "SECURITY") {
                            VStack(spacing: 0) {

                                // Biometrics toggle
                                BiometricsRow(authManager: authManager)

                                Divider().background(Color.white.opacity(0.06)).padding(.leading, 56)

                                SettingsRow(
                                    icon:      "lock.rotation",
                                    iconColor: .vxPurple,
                                    title:     "Change PIN",
                                    subtitle:  "Update your vault PIN",
                                    action:    { showChangePIN = true }
                                )

                                Divider().background(Color.white.opacity(0.06)).padding(.leading, 56)

                                SettingsRow(
                                    icon:      "key.fill",
                                    iconColor: .vxOrange,
                                    title:     "Encryption Keys",
                                    subtitle:  "Curve25519 identity key",
                                    action:    { showEncryptionKeys = true }
                                )
                            }
                        }

                        // ── Voice Identity ─────────────────────────────────────
                        settingsSection(title: "VOICE IDENTITY") {
                            Button(action: { showModifierPicker = true }) {
                                HStack(spacing: 14) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(Color.vxAccent.opacity(0.12))
                                            .frame(width: 38, height: 38)
                                        Image(systemName: voiceEngine.currentModifier.icon)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(.vxAccent)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Voice Modifier")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text(voiceEngine.currentModifier.description)
                                            .font(.system(size: 12))
                                            .foregroundColor(.white.opacity(0.4))
                                    }
                                    Spacer()
                                    Text(voiceEngine.currentModifier.label)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(voiceEngine.currentModifier == .none
                                                         ? .white.opacity(0.3) : .vxAccent)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.white.opacity(0.2))
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            }
                            .buttonStyle(.plain)
                        }

                        // ── About ──────────────────────────────────────────────
                        settingsSection(title: "ABOUT") {
                            VStack(spacing: 0) {
                                // VaultX row — uses real app icon
                                HStack(spacing: 14) {
                                    Image("AppLogo")
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 38, height: 38)
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("VaultX")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text("Version \(appVersion)")
                                            .font(.system(size: 12))
                                            .foregroundColor(.white.opacity(0.4))
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                Divider().background(Color.white.opacity(0.06)).padding(.leading, 56)
                                SettingsRow(
                                    icon:      "doc.text.fill",
                                    iconColor: .white.opacity(0.5),
                                    title:     "Privacy Policy",
                                    subtitle:  nil,
                                    action:    {
                                        if let url = URL(string: "https://vaultx.app/privacy") {
                                            UIApplication.shared.open(url)
                                        }
                                    }
                                )
                                Divider().background(Color.white.opacity(0.06)).padding(.leading, 56)
                                SettingsRow(
                                    icon:      "checkmark.seal.fill",
                                    iconColor: .white.opacity(0.5),
                                    title:     "Open Source Libraries",
                                    subtitle:  "WebRTC, Firebase, CryptoKit",
                                    action:    { showLibraries = true }
                                )
                            }
                        }

                        // ── Sign Out ───────────────────────────────────────────
                        if firebase.isRegistered {
                            Button(action: { showSignOutConfirm = true }) {
                                Text("Sign Out of Encrypted Messaging")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.vxRed)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                                    .background(Color.vxCard)
                                    .cornerRadius(16)
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 20)
                        }

                        // Encryption tech note
                        VStack(spacing: 4) {
                            if settings.level == .custom {
                                Text(settings.customConfig.pipelineLabel)
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                Text("Score: \(settings.customConfig.scoreLabel) · \(settings.customConfig.enhancedKDF ? "HKDF-SHA512" : "HKDF-SHA256") · DTLS-SRTP")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            } else {
                                Text("AES-256-GCM · ChaCha20-Poly1305")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                Text("Curve25519 · HKDF-SHA256 · DTLS-SRTP")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            }
                        }
                        .foregroundColor(.white.opacity(0.2))
                        .padding(.top, 4)
                        .padding(.bottom, 20)
                    }
                    .padding(.top, 8)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.vxAccent)
                        .fontWeight(.semibold)
                }
            }
            .confirmationDialog(
                "Sign out of encrypted messaging? Your vault remains locked and protected.",
                isPresented: $showSignOutConfirm,
                titleVisibility: .visible
            ) {
                Button("Sign Out", role: .destructive) {
                    try? firebase.signOut()
                }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showModifierPicker) {
                VoiceModifierSettingsSheet(engine: voiceEngine)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showCustomSheet) {
                CustomEncryptionSheet(
                    settings: settings,
                    onConfigChange: { _ in }
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showChangePIN) {
                ChangePINSheet(authManager: authManager) {
                    showChangePIN = false
                    toastMessage  = "PIN updated successfully"
                    withAnimation { showToast = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        withAnimation { showToast = false }
                    }
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showEncryptionKeys) {
                EncryptionKeysSheet()
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showLibraries) {
                LibrariesSheet()
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
            .overlay(alignment: .bottom) {
                if showToast {
                    ToastBanner(message: toastMessage)
                        .padding(.bottom, 32)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    // MARK: - Profile Card

    private func profileCard(user: VXUser) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.vxPurple.opacity(0.2))
                    .frame(width: 60, height: 60)
                    .overlay(Circle().stroke(Color.vxPurple.opacity(0.3), lineWidth: 1.5))
                Text(user.initials)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundColor(.vxPurple)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(user.displayName)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill").font(.system(size: 10))
                    Text("Messaging active · E2E encrypted")
                        .font(.system(size: 12))
                }
                .foregroundColor(.vxAccent.opacity(0.8))
            }
            Spacer()
        }
        .padding(16)
        .background(Color.vxCard)
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.vxPurple.opacity(0.15), lineWidth: 1))
        .padding(.horizontal, 20)
    }

    // MARK: - Custom Encryption Row

    private var customEncryptionRow: some View {
        let isCustom = settings.level == .custom
        let pink = Color(hex: "FF6FD8")
        let subtitle: String = isCustom ? settings.customConfig.pipelineLabel : "Build your own pipeline"
        return Button {
            withAnimation { settings.level = .custom }
            showCustomSheet = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(pink.opacity(0.15))
                        .frame(width: 38, height: 38)
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(pink)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Custom")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.4))
                        .lineLimit(1)
                }
                Spacer()
                if isCustom {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(pink)
                        .shadow(color: pink.opacity(0.5), radius: 4)
                }
                HStack(spacing: 3) {
                    Text("Configure")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundColor(isCustom ? pink.opacity(0.8) : .white.opacity(0.25))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Settings Section

    private func settingsSection(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.4))
                .tracking(1.2)
                .padding(.leading, 24)

            content()
                .background(Color.vxCard)
                .cornerRadius(16)
                .padding(.horizontal, 20)
        }
    }
}

// MARK: - Encryption Level Row

private struct EncryptionLevelRow: View {
    let level:      EncryptionLevel
    let isSelected: Bool
    let action:     () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(level.color.opacity(0.15))
                        .frame(width: 38, height: 38)
                    Image(systemName: isSelected ? "lock.fill" : "lock.open.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(level.color)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(level.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text(level.algorithm)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.white.opacity(0.4))
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(level.color)
                        .shadow(color: level.color.opacity(0.5), radius: 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Voice Modifier Settings Sheet

private struct VoiceModifierSettingsSheet: View {
    @ObservedObject var engine: VoiceModifierEngine
    @Environment(\.dismiss) private var dismiss

    // Local selection — committed to engine only when Done is tapped
    @State private var selected: VoiceModifier = .none

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 0) {

                // ── Custom header with Done button ───────────────────
                HStack {
                    Spacer()
                    Text("Voice Modifier")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                }
                .overlay(alignment: .trailing) {
                    Button {
                        engine.select(selected)
                        dismiss()
                    } label: {
                        Text("Done")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.vxAccent)
                            .padding(.horizontal, 20)
                    }
                }
                .padding(.top, 20)
                .padding(.bottom, 4)

                Text("Active on all VaultX encrypted calls")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.4))
                    .padding(.bottom, 20)

                // ── Modifier grid ────────────────────────────────────
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3),
                    spacing: 12
                ) {
                    ForEach(VoiceModifier.allCases) { modifier in
                        SettingsModifierCell(
                            modifier:   modifier,
                            isSelected: selected == modifier
                        ) {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selected = modifier
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)

                Spacer()

                HStack(spacing: 5) {
                    Image(systemName: "info.circle").font(.system(size: 10))
                    Text("Voice alteration starts when a call begins")
                        .font(.system(size: 11))
                }
                .foregroundColor(.white.opacity(0.2))
                .padding(.bottom, 28)
            }
        }
        .onAppear { selected = engine.currentModifier }
    }
}

private struct SettingsModifierCell: View {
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

// MARK: - Settings Row

private struct SettingsRow: View {
    let icon:        String
    let iconColor:   Color
    let title:       String
    let subtitle:    String?
    var action:      (() -> Void)? = nil
    var showChevron: Bool          = true

    var body: some View {
        Group {
            if let action {
                Button(action: action) { rowContent }.buttonStyle(.plain)
            } else {
                rowContent
            }
        }
    }

    private var rowContent: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(iconColor.opacity(0.15))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(iconColor)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                if let sub = subtitle {
                    Text(sub)
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.4))
                }
            }
            Spacer()
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.2))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }
}

// MARK: - Biometrics Row

private struct BiometricsRow: View {
    @ObservedObject var authManager: AuthManager
    @State private var showPINSheet = false

    /// Turning the switch on asks for the PIN first; it only moves once that succeeds.
    private var isOn: Binding<Bool> {
        Binding(
            get: { authManager.biometricsEnabled },
            set: { $0 ? (showPINSheet = true) : authManager.disableBiometrics() }
        )
    }

    private var icon: String {
        authManager.biometricType == .faceID ? "faceid" : "touchid"
    }
    private var label: String {
        authManager.biometricType == .faceID ? "Face ID" : "Touch ID"
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.vxAccent.opacity(0.15))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.vxAccent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Text(authManager.biometricsAvailable
                     ? (authManager.biometricsEnabled ? "Enabled for vault unlock" : "Tap to enable")
                     : "Not available on this device")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.4))
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(.vxAccent)
                .disabled(!authManager.biometricsAvailable)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .sheet(isPresented: $showPINSheet) {
            EnableBiometricsSheet(authManager: authManager, label: label)
        }
    }
}

// MARK: - Enable Biometrics Sheet

private struct EnableBiometricsSheet: View {
    let authManager: AuthManager
    let label:       String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.vxAccent)
                        .fontWeight(.semibold)
                        .padding()
                    Spacer()
                    Text("Turn On \(label)")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Color.clear.frame(width: 70, height: 44)
                }
                .padding(.top, 8)

                PINEntryView(
                    validate: { pin in
                        guard let key = authManager.unlockWithPIN(pin) else { return false }
                        authManager.enableBiometrics(with: key)
                        return true
                    },
                    onCancel: nil,
                    onSuccess: { dismiss() }
                )
            }
        }
    }
}

// MARK: - Change PIN Sheet

private struct ChangePINSheet: View {
    let authManager: AuthManager
    let onSuccess:   () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var step: Step = .verifyOld
    @State private var masterKey: SymmetricKey?

    enum Step { case verifyOld, setNew }

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // Nav bar
                HStack {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.vxAccent)
                        .fontWeight(.semibold)
                        .padding()
                    Spacer()
                    Text(step == .verifyOld ? "Verify Current PIN" : "Set New PIN")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                    Spacer()
                    Color.clear.frame(width: 70, height: 44)
                }
                .padding(.top, 8)

                if step == .verifyOld {
                    PINEntryView(
                        validate: { pin in
                            guard let key = authManager.unlockWithPIN(pin) else { return false }
                            masterKey = key
                            return true
                        },
                        onCancel: nil,
                        onSuccess: { withAnimation(.easeInOut) { step = .setNew } }
                    )
                } else {
                    PINSetupView { newPIN in
                        guard let key = masterKey else { return }
                        authManager.changePIN(to: newPIN, masterKey: key)
                        masterKey = nil
                        dismiss()
                        onSuccess()
                    }
                }
            }
        }
    }
}

// MARK: - Encryption Keys Sheet

private struct EncryptionKeysSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var publicKey: String { E2ECrypto.identityPublicKeyBase64() }

    /// Split key into 4-char groups for readability
    private var fingerprint: String {
        let hex = Data(base64Encoded: publicKey)?
            .map { String(format: "%02X", $0) }.joined() ?? publicKey
        return stride(from: 0, to: hex.count, by: 4).map {
            let start = hex.index(hex.startIndex, offsetBy: $0)
            let end   = hex.index(start, offsetBy: min(4, hex.count - $0))
            return String(hex[start..<end])
        }.joined(separator: " ")
    }

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 24) {
                // Header
                VStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Color.vxOrange.opacity(0.12))
                            .frame(width: 64, height: 64)
                        Image(systemName: "key.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundColor(.vxOrange)
                    }
                    Text("Encryption Keys")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                    Text("Your identity key is used for end-to-end encrypted messaging.")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.4))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(.top, 32)

                // Key card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Curve25519 Public Key", systemImage: "lock.open.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.vxOrange.opacity(0.8))
                        Spacer()
                        Text("PUBLIC")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.vxOrange.opacity(0.6))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.vxOrange.opacity(0.1))
                            .cornerRadius(4)
                    }

                    Text(fingerprint)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundColor(.white.opacity(0.75))
                        .lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button(action: {
                        UIPasteboard.general.string = publicKey
                        withAnimation { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            withAnimation { copied = false }
                        }
                    }) {
                        HStack(spacing: 6) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 12, weight: .semibold))
                            Text(copied ? "Copied!" : "Copy Key")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(copied ? .vxAccent : .vxOrange)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(copied ? Color.vxAccent.opacity(0.1) : Color.vxOrange.opacity(0.1))
                        .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                    .animation(.easeInOut(duration: 0.2), value: copied)
                }
                .padding(16)
                .background(Color.vxCard)
                .cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.vxOrange.opacity(0.15), lineWidth: 1))
                .padding(.horizontal, 20)

                // Private key note
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.vxAccent.opacity(0.5))
                    Text("Your private key never leaves this device. It is stored in the secure Keychain and is never uploaded anywhere.")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.3))
                }
                .padding(.horizontal, 24)

                Spacer()
            }
        }
    }
}

// MARK: - Libraries Sheet

private struct LibrariesSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let libs: [(name: String, license: String, desc: String)] = [
        ("WebRTC",     "BSD 3-Clause", "Real-time voice & video communication"),
        ("Firebase",   "Apache 2.0",   "Authentication, Firestore, messaging"),
        ("CryptoKit",  "Apple",        "AES-256-GCM, ChaCha20, Curve25519, HKDF"),
        ("SwiftUI",    "Apple",        "Declarative UI framework"),
    ]

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // Handle + title
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 22))
                        .foregroundColor(.vxAccent)
                    Text("Open Source Libraries")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                }
                .padding(.top, 28)
                .padding(.bottom, 20)

                VStack(spacing: 0) {
                    ForEach(libs, id: \.name) { lib in
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(lib.name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.white)
                                Text(lib.desc)
                                    .font(.system(size: 12))
                                    .foregroundColor(.white.opacity(0.4))
                            }
                            Spacer()
                            Text(lib.license)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.vxAccent.opacity(0.7))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.vxAccent.opacity(0.08))
                                .cornerRadius(6)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)

                        if lib.name != libs.last?.name {
                            Divider().background(Color.white.opacity(0.06)).padding(.leading, 20)
                        }
                    }
                }
                .background(Color.vxCard)
                .cornerRadius(16)
                .padding(.horizontal, 20)

                Spacer()
            }
        }
    }
}

// MARK: - Toast Banner

private struct ToastBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.vxAccent)
            Text(message)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .cornerRadius(24)
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    }
}
