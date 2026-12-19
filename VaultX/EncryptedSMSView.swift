//
//  EncryptedSMSView.swift
//  VaultX
//
//  AES-256-GCM encrypted SMS.
//  Flow: type message + passphrase → encrypt → hand off to iOS SMS composer.
//  Recipient: paste ciphertext + same passphrase → decrypt.
//
//  Wire-up format: "VX: <base64(32-byte-salt ‖ AES-GCM-blob)>"
//

import SwiftUI
import MessageUI

// MARK: - Encrypted SMS View

struct EncryptedSMSView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: SMSTab = .compose

    enum SMSTab { case compose, decrypt }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    // Tab picker
                    Picker("", selection: $selectedTab) {
                        Text("Compose").tag(SMSTab.compose)
                        Text("Decrypt").tag(SMSTab.decrypt)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)

                    Divider().background(Color.white.opacity(0.07))

                    switch selectedTab {
                    case .compose: SMSComposeView()
                    case .decrypt: SMSDecryptView()
                    }
                }
            }
            .navigationTitle("Encrypted SMS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.vxAccent)
                }
            }
        }
    }
}

// MARK: - Compose Tab

private struct SMSComposeView: View {
    @State private var recipient      = ""
    @State private var passphrase     = ""
    @State private var autoPassphrase = SMSCrypto.generatePassphrase()
    @State private var messageText    = ""
    @State private var cipherPreview: String?
    @State private var showComposer   = false
    @State private var composerBody   = ""
    @State private var error: String?
    @State private var canSendSMS     = MFMessageComposeViewController.canSendText()

    /// Uses the user's passphrase if provided, otherwise the auto-generated one.
    private var effectivePassphrase: String {
        passphrase.isEmpty ? autoPassphrase : passphrase
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {

                // How it works banner
                howItWorksBanner

                // Recipient
                VaultXField(
                    icon: "phone.fill", iconColor: .vxAccent,
                    label: "Recipient", placeholder: "Phone number",
                    text: $recipient
                )
                .keyboardType(.phonePad)

                // Passphrase (optional)
                VaultXField(
                    icon: "key.fill", iconColor: .vxPurple,
                    label: "Shared Passphrase (optional)",
                    placeholder: "Leave blank to auto-generate",
                    text: $passphrase,
                    isSecure: true
                )

                // Auto-passphrase card — shown when user leaves passphrase blank
                if passphrase.isEmpty {
                    autoPassphraseCard
                }

                // Message
                messageField

                // Error
                if let err = error {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                        Text(err).font(.system(size: 13))
                    }
                    .foregroundColor(.vxRed)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }

                // Cipher preview
                if let preview = cipherPreview {
                    cipherPreviewCard(preview)
                }

                // Encrypt & Send button
                sendButton

                if !canSendSMS {
                    Text("SMS not available on this device/simulator.\nThe encrypted text is shown above — copy & send manually.")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.3))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                }

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
        }
        .sheet(isPresented: $showComposer) {
            MessageComposerView(recipient: recipient, body: composerBody)
        }
    }

    // MARK: - Sub-views

    private var autoPassphraseCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12))
                    .foregroundColor(.vxOrange)
                Text("Auto-generated passphrase")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.vxOrange)
            }

            HStack(spacing: 12) {
                Text(autoPassphrase)
                    .font(.system(size: 18, weight: .black, design: .monospaced))
                    .foregroundColor(.white)
                    .tracking(2)

                Spacer()

                // Copy
                Button(action: { UIPasteboard.general.string = autoPassphrase }) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc.fill").font(.system(size: 10))
                        Text("Copy").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(.vxOrange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.vxOrange.opacity(0.12))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)

                // Regenerate
                Button(action: { autoPassphrase = SMSCrypto.generatePassphrase(); cipherPreview = nil }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white.opacity(0.4))
                }
                .buttonStyle(.plain)
            }

            Text("Share this with the recipient separately — don't include it in the SMS.")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.4))
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.vxOrange.opacity(0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.vxOrange.opacity(0.25), lineWidth: 1)
                )
        )
        .transition(.move(edge: .top).combined(with: .opacity))
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: passphrase.isEmpty)
    }

    private var howItWorksBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.doc.fill")
                    .foregroundColor(.vxPurple)
                    .font(.system(size: 15))
                Text("How it works")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
            }
            VStack(alignment: .leading, spacing: 5) {
                BannerStep(number: "1", text: "Your message is AES-256 encrypted locally")
                BannerStep(number: "2", text: "The ciphertext is sent as a regular SMS")
                BannerStep(number: "3", text: "Recipient decrypts using the same passphrase in VaultX")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.vxPurple.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.vxPurple.opacity(0.2), lineWidth: 1)
                )
        )
    }

    private var messageField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Message", systemImage: "text.bubble.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.4))

            ZStack(alignment: .topLeading) {
                if messageText.isEmpty {
                    Text("Type your secret message…")
                        .font(.system(size: 15))
                        .foregroundColor(.white.opacity(0.22))
                        .padding(.top, 8)
                        .padding(.leading, 4)
                }
                TextEditor(text: $messageText)
                    .font(.system(size: 15))
                    .foregroundColor(.white)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 100)
                    .onChange(of: messageText) { _, _ in cipherPreview = nil }
            }
            .padding(12)
            .background(Color.vxCard)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.vxPurple.opacity(0.2), lineWidth: 1)
            )

            HStack {
                Spacer()
                Text("\(messageText.count) chars")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.25))
            }
        }
    }

    private func cipherPreviewCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.vxAccent)
                Text("Encrypted Ciphertext")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.vxAccent)
                Spacer()
                Button(action: { UIPasteboard.general.string = text }) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc.fill").font(.system(size: 10))
                        Text("Copy").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(.vxAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.vxAccent.opacity(0.12))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }

            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(6)
                .truncationMode(.middle)
        }
        .padding(14)
        .background(Color.vxCard)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.vxAccent.opacity(0.2), lineWidth: 1)
        )
    }

    private var sendButton: some View {
        Button(action: encryptAndSend) {
            HStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16, weight: .semibold))
                Text("Encrypt & Send via SMS")
                    .font(.system(size: 16, weight: .bold))
            }
            .foregroundColor(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
            .background(
                LinearGradient(
                    colors: [Color.vxPurple, Color(hex: "9B81FF")],
                    startPoint: .leading, endPoint: .trailing
                )
            )
            .cornerRadius(16)
            .shadow(color: Color.vxPurple.opacity(0.55), radius: 16)
        }
        .buttonStyle(.plain)
        .disabled(messageText.isEmpty)
        .opacity(messageText.isEmpty ? 0.45 : 1.0)
    }

    // MARK: - Logic

    private func encryptAndSend() {
        error = nil
        do {
            let cipher = try SMSCrypto.encrypt(text: messageText, passphrase: effectivePassphrase)
            cipherPreview = cipher
            composerBody  = cipher

            if canSendSMS {
                showComposer = true
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Decrypt Tab

private struct SMSDecryptView: View {
    @State private var ciphertext  = ""
    @State private var passphrase  = ""
    @State private var decrypted:   String?
    @State private var error:       String?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 18) {

                // Paste ciphertext
                VStack(alignment: .leading, spacing: 8) {
                    Label("Paste Encrypted SMS", systemImage: "lock.doc.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white.opacity(0.4))

                    ZStack(alignment: .topLeading) {
                        if ciphertext.isEmpty {
                            Text("Paste the VX: message here…")
                                .font(.system(size: 15))
                                .foregroundColor(.white.opacity(0.22))
                                .padding(.top, 8)
                                .padding(.leading, 4)
                        }
                        TextEditor(text: $ciphertext)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundColor(.white.opacity(0.75))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 110)
                            .onChange(of: ciphertext) { _, _ in
                                decrypted = nil; error = nil
                            }
                    }
                    .padding(12)
                    .background(Color.vxCard)
                    .cornerRadius(14)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.vxPurple.opacity(0.2), lineWidth: 1)
                    )

                    // Paste from clipboard shortcut
                    Button(action: {
                        ciphertext = UIPasteboard.general.string ?? ""
                    }) {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 11))
                            Text("Paste from Clipboard")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.vxPurple)
                    }
                    .buttonStyle(.plain)
                }

                // Passphrase
                VaultXField(
                    icon: "key.fill", iconColor: .vxPurple,
                    label: "Shared Passphrase",
                    placeholder: "Enter the shared passphrase",
                    text: $passphrase,
                    isSecure: true
                )

                // Error
                if let err = error {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12))
                        Text(err).font(.system(size: 13))
                    }
                    .foregroundColor(.vxRed)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                }

                // Decrypt button
                Button(action: decrypt) {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.open.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Decrypt Message")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 17)
                    .background(
                        LinearGradient(
                            colors: [Color.vxAccent, Color(hex: "00C87A")],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                    .cornerRadius(16)
                    .shadow(color: Color.vxAccent.opacity(0.45), radius: 16)
                }
                .buttonStyle(.plain)
                .disabled(ciphertext.isEmpty || passphrase.isEmpty)
                .opacity(ciphertext.isEmpty || passphrase.isEmpty ? 0.45 : 1.0)

                // Decrypted result
                if let plain = decrypted {
                    decryptedCard(plain)
                }

                Spacer(minLength: 40)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
        }
    }

    private func decryptedCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield.fill")
                    .foregroundColor(.vxAccent)
                Text("Decrypted Message")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.vxAccent)
                Spacer()
                Button(action: { UIPasteboard.general.string = text }) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc.fill").font(.system(size: 10))
                        Text("Copy").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(.vxAccent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.vxAccent.opacity(0.12))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }

            Text(text)
                .font(.system(size: 16))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.vxCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.vxAccent.opacity(0.25), lineWidth: 1)
                )
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func decrypt() {
        error    = nil
        decrypted = nil
        do {
            let plain = try SMSCrypto.decrypt(cipher: ciphertext.trimmingCharacters(in: .whitespacesAndNewlines),
                                              passphrase: passphrase)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                decrypted = plain
            }
        } catch let e as SMSCryptoError {
            error = e.errorDescription
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Crypto Engine (SMS)

enum SMSCryptoError: LocalizedError {
    case invalidFormat
    case wrongPassphrase
    case payloadTooShort

    var errorDescription: String? {
        switch self {
        case .invalidFormat:    return "Not a valid VaultX encrypted SMS."
        case .wrongPassphrase:  return "Wrong passphrase — decryption failed."
        case .payloadTooShort:  return "Message appears truncated or corrupted."
        }
    }
}

struct SMSCrypto {
    private static let prefix = "VX: "

    /// Generates a random 8-character alphanumeric passphrase (e.g. "VX-3KM9PQZR").
    /// Easy to read aloud or send in a separate message.
    static func generatePassphrase() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code  = (0..<8).compactMap { _ in chars.randomElement() }.map { String($0) }.joined()
        return "VX-\(code)"
    }

    /// Encrypt plaintext → "VX: <base64(32-byte-salt + AES-256-GCM-blob)>"
    static func encrypt(text: String, passphrase: String) throws -> String {
        let salt      = CryptoEngine.generateSalt()                       // 32 bytes
        let key       = CryptoEngine.deriveKey(from: passphrase, salt: salt)
        let blob      = try CryptoEngine.encrypt(Data(text.utf8), using: key)
        let payload   = salt + blob                                        // 32 + (12 + ct + 16)
        return prefix + payload.base64EncodedString()
    }

    /// Decrypt "VX: <base64>" → plaintext
    static func decrypt(cipher: String, passphrase: String) throws -> String {
        guard cipher.hasPrefix(prefix) else { throw SMSCryptoError.invalidFormat }
        let b64     = String(cipher.dropFirst(prefix.count))
        guard let payload = Data(base64Encoded: b64) else { throw SMSCryptoError.invalidFormat }
        guard payload.count > 32 else { throw SMSCryptoError.payloadTooShort }

        let salt    = Data(payload.prefix(32))
        let blob    = Data(payload.dropFirst(32))
        let key     = CryptoEngine.deriveKey(from: passphrase, salt: salt)

        do {
            let plain = try CryptoEngine.decrypt(blob, using: key)
            guard let text = String(data: plain, encoding: .utf8) else {
                throw SMSCryptoError.wrongPassphrase
            }
            return text
        } catch {
            throw SMSCryptoError.wrongPassphrase
        }
    }
}

// MARK: - MessageUI Bridge

struct MessageComposerView: UIViewControllerRepresentable {
    let recipient: String
    let body: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        vc.recipients        = recipient.isEmpty ? nil : [recipient]
        vc.body              = body
        vc.messageComposeDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: MFMessageComposeViewController, context: Context) {}

    class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        func messageComposeViewController(
            _ controller: MFMessageComposeViewController,
            didFinishWith result: MessageComposeResult
        ) {
            controller.dismiss(animated: true)
        }
    }
}

// MARK: - Shared Sub-components

private struct VaultXField: View {
    let icon: String
    let iconColor: Color
    let label: String
    let placeholder: String
    @Binding var text: String
    var isSecure: Bool = false
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(label, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.4))

            HStack(spacing: 10) {
                Group {
                    if isSecure && !revealed {
                        SecureField(placeholder, text: $text)
                    } else {
                        TextField(placeholder, text: $text)
                    }
                }
                .font(.system(size: 15))
                .foregroundColor(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

                if isSecure {
                    Button(action: { revealed.toggle() }) {
                        Image(systemName: revealed ? "eye.slash.fill" : "eye.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.35))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(Color.vxCard)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(iconColor.opacity(0.2), lineWidth: 1)
            )
        }
    }
}

private struct BannerStep: View {
    let number: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.system(size: 11, weight: .black))
                .foregroundColor(.black)
                .frame(width: 18, height: 18)
                .background(Color.vxPurple)
                .clipShape(Circle())
            Text(text)
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.65))
        }
    }
}
