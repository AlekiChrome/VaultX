//
//  DecryptView.swift
//  VaultX
//
//  Standalone text decryption tool.
//  Accepts the Base64(salt[32] + encrypted_blob) produced by EncryptView
//  and recovers the original plaintext using the same passphrase.
//

import SwiftUI
import CryptoKit

struct DecryptView: View {

    @Environment(\.dismiss) private var dismiss

    @State private var ciphertext:   String = ""
    @State private var passphrase:   String = ""
    @State private var plaintext:    String = ""
    @State private var showPass:     Bool   = false
    @State private var isProcessing: Bool   = false
    @State private var errorMsg:     String?
    @State private var copied:       Bool   = false

    private var canDecrypt: Bool {
        !ciphertext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        passphrase.count >= 4
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {

                        // ── Info banner ──────────────────────────────────────
                        infoBanner

                        // ── Ciphertext input ─────────────────────────────────
                        cipherCard

                        // ── Passphrase card ──────────────────────────────────
                        passphraseCard

                        // ── Decrypt button ───────────────────────────────────
                        Button(action: decrypt) {
                            ZStack {
                                LinearGradient(
                                    colors: [Color.vxPurple, Color(hex: "9B81FF")],
                                    startPoint: .leading, endPoint: .trailing
                                )
                                .cornerRadius(16)

                                if isProcessing {
                                    ProgressView().tint(.black)
                                } else {
                                    HStack(spacing: 8) {
                                        Image(systemName: "lock.open.fill")
                                            .font(.system(size: 14, weight: .bold))
                                        Text("Decrypt")
                                            .font(.system(size: 16, weight: .bold))
                                    }
                                    .foregroundColor(.black)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .shadow(color: Color.vxPurple.opacity(0.45), radius: 12)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canDecrypt || isProcessing)
                        .opacity(canDecrypt ? 1 : 0.45)

                        // ── Error ────────────────────────────────────────────
                        if let err = errorMsg {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundColor(.vxRed)
                                Text(err)
                                    .font(.system(size: 13))
                                    .foregroundColor(.vxRed)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        }

                        // ── Output card ──────────────────────────────────────
                        if !plaintext.isEmpty {
                            outputCard
                        }

                        Spacer(minLength: 32)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                }
            }
            .navigationTitle("Decrypt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.vxPurple)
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

    // MARK: - Info Banner

    private var infoBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13))
                .foregroundColor(.vxPurple.opacity(0.7))
            Text("Paste encrypted text from VaultX Encrypt, then enter the same passphrase.")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.4))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.vxPurple.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.vxPurple.opacity(0.18), lineWidth: 1)
        )
    }

    // MARK: - Ciphertext Input

    private var cipherCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Encrypted Text", systemImage: "lock.doc.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.35))
                    .textCase(.uppercase)
                    .tracking(0.8)
                Spacer()
                // Paste button
                Button(action: pasteFromClipboard) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.clipboard.fill")
                            .font(.system(size: 11))
                        Text("Paste")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.white.opacity(0.5))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.07))
                    .clipShape(Capsule())
                }
            }

            TextEditor(text: $ciphertext)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.vxPurple.opacity(0.9))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 120, maxHeight: 200)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: ciphertext) { _, _ in
                    plaintext = ""
                    errorMsg  = nil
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
                        TextField("Same passphrase used to encrypt", text: $passphrase)
                    } else {
                        SecureField("Same passphrase used to encrypt", text: $passphrase)
                    }
                }
                .font(.system(size: 15, design: .monospaced))
                .foregroundColor(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onChange(of: passphrase) { _, _ in
                    plaintext = ""
                    errorMsg  = nil
                }

                Button(action: { showPass.toggle() }) {
                    Image(systemName: showPass ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.3))
                }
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
                Label("Decrypted Text", systemImage: "doc.text")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.vxPurple.opacity(0.8))
                    .textCase(.uppercase)
                    .tracking(0.8)
                Spacer()
                Button(action: copyOutput) {
                    HStack(spacing: 5) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copied ? "Copied!" : "Copy")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(copied ? .vxPurple : .white.opacity(0.6))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.vxPurple.opacity(copied ? 0.15 : 0.08))
                    .clipShape(Capsule())
                    .animation(.easeInOut(duration: 0.2), value: copied)
                }
            }

            ScrollView {
                Text(plaintext)
                    .font(.system(size: 14))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 200)

            // Success indicator
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.vxAccent)
                Text("Decryption successful — integrity verified")
                    .font(.system(size: 11))
                    .foregroundColor(.vxAccent.opacity(0.7))
            }
        }
        .padding(16)
        .background(Color.vxCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.vxPurple.opacity(0.25), lineWidth: 1)
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - Actions

    private func decrypt() {
        let b64 = ciphertext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !b64.isEmpty, passphrase.count >= 4 else { return }

        isProcessing = true
        errorMsg = nil

        Task.detached(priority: .userInitiated) {
            do {
                // Decode base64 → salt[32] + encrypted_blob
                guard let combined = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
                      combined.count > 32 else {
                    await MainActor.run {
                        errorMsg     = "Invalid format. Make sure you pasted the full encrypted text."
                        isProcessing = false
                    }
                    return
                }

                let salt      = combined.prefix(32)
                let encrypted = combined.dropFirst(32)

                let key       = CryptoEngine.deriveKey(from: passphrase, salt: Data(salt))
                let plainData = try CryptoEngine.decrypt(Data(encrypted), using: key)

                guard let text = String(data: plainData, encoding: .utf8) else {
                    await MainActor.run {
                        errorMsg     = "Decrypted data is not valid text."
                        isProcessing = false
                    }
                    return
                }

                await MainActor.run {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        plaintext    = text
                        isProcessing = false
                    }
                }
            } catch {
                await MainActor.run {
                    errorMsg     = "Wrong passphrase or corrupt data. Check the passphrase and try again."
                    isProcessing = false
                }
            }
        }
    }

    private func pasteFromClipboard() {
        if let str = UIPasteboard.general.string {
            ciphertext = str
        }
    }

    private func copyOutput() {
        UIPasteboard.general.string = plaintext
        withAnimation { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(2))
            await MainActor.run { withAnimation { copied = false } }
        }
    }

    private func clearAll() {
        withAnimation {
            ciphertext = ""
            passphrase = ""
            plaintext  = ""
            errorMsg   = nil
            copied     = false
        }
    }
}

#Preview {
    DecryptView()
}
