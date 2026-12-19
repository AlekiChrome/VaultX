//
//  EncryptView.swift
//  VaultX
//
//  Standalone text encryption tool.
//  Encrypts any text with a passphrase using the current encryption level.
//  Output is Base64(salt[32] + encrypted_blob) — paste it anywhere.
//

import SwiftUI
import CryptoKit

struct EncryptView: View {

    @EnvironmentObject private var settings: EncryptionSettings
    @Environment(\.dismiss) private var dismiss

    @State private var plaintext:    String = ""
    @State private var passphrase:   String = ""
    @State private var ciphertext:   String = ""
    @State private var showPass:     Bool   = false
    @State private var isProcessing: Bool   = false
    @State private var errorMsg:     String?
    @State private var copied:       Bool   = false

    private var canEncrypt: Bool {
        !plaintext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        passphrase.count >= 4
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {

                        // ── Level badge ──────────────────────────────────────
                        levelBadge

                        // ── Input card ───────────────────────────────────────
                        inputCard

                        // ── Passphrase card ──────────────────────────────────
                        passphraseCard

                        // ── Encrypt button ───────────────────────────────────
                        Button(action: encrypt) {
                            ZStack {
                                LinearGradient(
                                    colors: [Color.vxAccent, Color.vxAccent.opacity(0.7)],
                                    startPoint: .leading, endPoint: .trailing
                                )
                                .cornerRadius(16)

                                if isProcessing {
                                    ProgressView().tint(.black)
                                } else {
                                    HStack(spacing: 8) {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 14, weight: .bold))
                                        Text("Encrypt")
                                            .font(.system(size: 16, weight: .bold))
                                    }
                                    .foregroundColor(.black)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .shadow(color: Color.vxAccent.opacity(0.4), radius: 12)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canEncrypt || isProcessing)
                        .opacity(canEncrypt ? 1 : 0.45)

                        // ── Error ────────────────────────────────────────────
                        if let err = errorMsg {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundColor(.vxRed)
                                Text(err)
                                    .font(.system(size: 13))
                                    .foregroundColor(.vxRed)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        }

                        // ── Output card ──────────────────────────────────────
                        if !ciphertext.isEmpty {
                            outputCard
                        }

                        Spacer(minLength: 32)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                }
            }
            .navigationTitle("Encrypt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.vxAccent)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: clearAll) {
                        Image(systemName: "arrow.counterclockwise")
                            .foregroundColor(.white.opacity(0.4))
                    }
                }
            }
        }
    }

    // MARK: - Level Badge

    private var levelBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: "shield.checkered")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(settings.level.color)
            Text("Using \(settings.level.title) encryption · \(settings.level.algorithm)")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(0.45))
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(settings.level.color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(settings.level.color.opacity(0.2), lineWidth: 1)
        )
    }

    // MARK: - Input Card

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Plaintext", systemImage: "doc.text")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.35))
                    .textCase(.uppercase)
                    .tracking(0.8)
                Spacer()
                if !plaintext.isEmpty {
                    Text("\(plaintext.count) chars")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.25))
                }
            }

            TextEditor(text: $plaintext)
                .font(.system(size: 14, design: .monospaced))
                .foregroundColor(.white)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 120, maxHeight: 200)
                .onChange(of: plaintext) { _, _ in
                    ciphertext = ""
                    errorMsg = nil
                }
        }
        .padding(16)
        .background(Color.vxCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
        )
    }

    // MARK: - Passphrase Card

    private var passphraseCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Passphrase", systemImage: "key.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white.opacity(0.35))
                .textCase(.uppercase)
                .tracking(0.8)

            HStack(spacing: 10) {
                Group {
                    if showPass {
                        TextField("Min 4 characters", text: $passphrase)
                    } else {
                        SecureField("Min 4 characters", text: $passphrase)
                    }
                }
                .font(.system(size: 15, design: .monospaced))
                .foregroundColor(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: passphrase) { _, _ in
                    ciphertext = ""
                    errorMsg = nil
                }

                Button(action: { showPass.toggle() }) {
                    Image(systemName: showPass ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.3))
                }
            }

            if passphrase.count > 0 && passphrase.count < 4 {
                Text("Passphrase must be at least 4 characters")
                    .font(.system(size: 11))
                    .foregroundColor(.vxOrange)
            }
        }
        .padding(16)
        .background(Color.vxCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
        )
    }

    // MARK: - Output Card

    private var outputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Encrypted Output", systemImage: "lock.doc.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.vxAccent.opacity(0.7))
                    .textCase(.uppercase)
                    .tracking(0.8)
                Spacer()
                // Copy button
                Button(action: copyOutput) {
                    HStack(spacing: 5) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copied ? "Copied!" : "Copy")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(copied ? .vxAccent : .white.opacity(0.6))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.vxAccent.opacity(copied ? 0.15 : 0.08))
                    .clipShape(Capsule())
                    .animation(.easeInOut(duration: 0.2), value: copied)
                }
            }

            // Ciphertext display
            ScrollView {
                Text(ciphertext)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.vxAccent.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 120)

            // Share button
            ShareLink(item: ciphertext) {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13))
                    Text("Share encrypted text")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundColor(.white.opacity(0.45))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(16)
        .background(Color.vxCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.vxAccent.opacity(0.2), lineWidth: 1)
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - Actions

    private func encrypt() {
        let text = plaintext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, passphrase.count >= 4 else { return }

        isProcessing = true
        errorMsg = nil

        Task.detached(priority: .userInitiated) {
            do {
                // Derive key from passphrase + random salt
                let salt = CryptoEngine.generateSalt()
                let key  = CryptoEngine.deriveKey(from: passphrase, salt: salt)

                // Encrypt the UTF-8 bytes
                let plainData  = Data(text.utf8)
                let encrypted  = try CryptoEngine.encrypt(plainData, using: key)

                // Output: base64(salt + encrypted_blob)
                let combined   = salt + encrypted
                let b64        = combined.base64EncodedString()

                await MainActor.run {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        ciphertext   = b64
                        isProcessing = false
                    }
                }
            } catch {
                await MainActor.run {
                    errorMsg     = "Encryption failed: \(error.localizedDescription)"
                    isProcessing = false
                }
            }
        }
    }

    private func copyOutput() {
        UIPasteboard.general.string = ciphertext
        withAnimation { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(2))
            await MainActor.run { withAnimation { copied = false } }
        }
    }

    private func clearAll() {
        withAnimation {
            plaintext  = ""
            passphrase = ""
            ciphertext = ""
            errorMsg   = nil
            copied     = false
        }
    }
}

#Preview {
    EncryptView()
        .environmentObject(EncryptionSettings.shared)
}
