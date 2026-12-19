//
//  UserRegistrationView.swift
//  VaultX
//
//  Three-step phone OTP registration flow:
//    1. Enter phone number  →  Firebase sends 6-digit code
//    2. Enter OTP code      →  Firebase verifies, signs user in
//    3. Enter display name  →  VaultX creates Firestore profile + Curve25519 key
//

import SwiftUI

// MARK: - Registration Steps

private enum RegStep { case phone, otp, name }

// MARK: - User Registration View

struct UserRegistrationView: View {
    @EnvironmentObject private var firebase: FirebaseManager
    var onComplete: () -> Void

    @State private var step:        RegStep = .phone
    @State private var phone:       String  = ""
    @State private var otp:         String  = ""
    @State private var displayName: String  = ""
    @State private var isLoading:   Bool    = false
    @State private var errorMsg:    String?

    // Resend countdown
    @State private var resendSeconds = 0
    @State private var resendTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 0) {

                // ── Header ──────────────────────────────────────────────────
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.vxPurple.opacity(0.12))
                            .frame(width: 100, height: 100)
                        Circle()
                            .fill(Color.vxPurple.opacity(0.2))
                            .frame(width: 72, height: 72)
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 32, weight: .medium))
                            .foregroundColor(.vxPurple)
                            .shadow(color: Color.vxPurple.opacity(0.8), radius: 10)
                    }
                    Text("VaultX Messaging")
                        .font(.system(size: 26, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                    Text("Zero-knowledge · End-to-end encrypted")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.38))
                }
                .padding(.top, 52)
                .padding(.bottom, 40)

                // ── Step indicator ───────────────────────────────────────────
                StepIndicator(current: stepIndex)
                    .padding(.bottom, 32)

                // ── Step content ─────────────────────────────────────────────
                Group {
                    switch step {
                    case .phone: phoneStep
                    case .otp:   otpStep
                    case .name:  nameStep
                    }
                }
                .padding(.horizontal, 28)
                .animation(.easeInOut(duration: 0.25), value: step)

                Spacer()

                // ── Error banner ──────────────────────────────────────────────
                if let err = errorMsg {
                    ErrorBanner(message: err) { withAnimation { errorMsg = nil } }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // ── Footer note ───────────────────────────────────────────────
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill").font(.system(size: 10))
                    Text("Messages are encrypted before leaving your device")
                        .font(.system(size: 11))
                }
                .foregroundColor(.white.opacity(0.22))
                .padding(.bottom, 28)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: errorMsg)
    }

    // MARK: - Step Views

    private var phoneStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("Enter your phone number")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
                Text("Include your country code (e.g. +1 for US/Canada)")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.4))
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 6) {
                TextField("+1 (555) 000-0000", text: $phone)
                    .keyboardType(.phonePad)
                    .font(.system(size: 22, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 16)
                    .background(Color.vxCard)
                    .cornerRadius(14)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.vxPurple.opacity(0.35), lineWidth: 1)
                    )
                    .onChange(of: phone) { _, new in
                        // Keep only digits, +, spaces, dashes, parens
                        let allowed = CharacterSet.decimalDigits.union(.init(charactersIn: "+- ()"))
                        phone = String(new.unicodeScalars.filter { allowed.contains($0) })
                    }

                // Show normalized preview
                let e164 = normalizedE164(phone)
                if !e164.isEmpty && e164 != phone {
                    Text("Will send to: \(e164)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.vxAccent.opacity(0.7))
                }
            }

            VXPrimaryButton(title: "Send Code", isLoading: isLoading, action: sendOTP)
        }
    }

    private var otpStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("Enter the 6-digit code")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
                Text("Sent to \(normalizedE164(phone))")
                    .font(.system(size: 13))
                    .foregroundColor(.vxAccent)
            }

            OTPBoxes(otp: $otp)
                .onChange(of: otp) { _, new in
                    otp = String(new.filter(\.isNumber).prefix(6))
                    if otp.count == 6 { verifyOTP() }
                }

            VXPrimaryButton(title: "Verify Code", isLoading: isLoading, action: verifyOTP)

            // Resend / change number
            HStack(spacing: 20) {
                Button("← Change number") {
                    withAnimation { step = .phone }
                    otp = ""
                    errorMsg = nil
                    stopResendCountdown()
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.35))

                if resendSeconds > 0 {
                    Text("Resend in \(resendSeconds)s")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.3))
                } else {
                    Button("Resend code") { sendOTP() }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.vxAccent)
                }
            }
        }
    }

    private var nameStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("One last thing")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(.white)
                Text("Choose how you appear to other VaultX users.")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.4))
                    .multilineTextAlignment(.center)
            }

            TextField("Display name", text: $displayName)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .padding(.vertical, 16)
                .background(Color.vxCard)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.vxPurple.opacity(0.35), lineWidth: 1)
                )

            HStack(spacing: 6) {
                Image(systemName: "key.fill").font(.system(size: 11))
                Text("Your encryption key pair will be generated on this device.")
                    .font(.system(size: 12))
            }
            .foregroundColor(.white.opacity(0.3))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)

            VXPrimaryButton(
                title: "Set Up Encrypted Messaging",
                isLoading: isLoading,
                action: finishRegistration
            )
        }
    }

    // MARK: - Actions

    private func sendOTP() {
        let e164 = normalizedE164(phone)
        guard !e164.isEmpty else {
            withAnimation { errorMsg = "Please enter a valid phone number." }
            return
        }
        guard e164.count >= 8 else {
            withAnimation { errorMsg = "Phone number seems too short. Include your country code (e.g. +1)." }
            return
        }

        isLoading = true
        errorMsg  = nil

        Task { @MainActor in
            do {
                try await firebase.sendOTP(to: e164)
                withAnimation { step = .otp }
                startResendCountdown()
            } catch {
                withAnimation { errorMsg = friendlyError(error) }
            }
            isLoading = false
        }
    }

    private func verifyOTP() {
        guard otp.count == 6 else {
            withAnimation { errorMsg = "Please enter the full 6-digit code." }
            return
        }
        isLoading = true
        errorMsg  = nil

        Task { @MainActor in
            do {
                let isNew = try await firebase.verifyOTP(code: otp, displayName: displayName)
                stopResendCountdown()
                if isNew || displayName.isEmpty {
                    withAnimation { step = .name }
                } else {
                    onComplete()
                }
            } catch {
                withAnimation { errorMsg = friendlyError(error) }
                otp = ""
            }
            isLoading = false
        }
    }

    private func finishRegistration() {
        let trimmed = displayName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            withAnimation { errorMsg = "Please enter a display name." }
            return
        }
        isLoading = true
        errorMsg  = nil

        Task { @MainActor in
            do {
                try await firebase.verifyOTP(code: otp, displayName: trimmed)
                onComplete()
            } catch {
                withAnimation { errorMsg = friendlyError(error) }
            }
            isLoading = false
        }
    }

    // MARK: - Phone normalization

    /// Strips formatting and ensures E.164 format (+[country][number]).
    private func normalizedE164(_ raw: String) -> String {
        let digits = raw.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }

        if raw.hasPrefix("+") {
            return "+" + digits
        }
        // US/Canada 10 digits → prepend +1
        if digits.count == 10 { return "+1" + digits }
        // 11 digits starting with 1 → prepend +
        if digits.count == 11 && digits.hasPrefix("1") { return "+" + digits }
        // Assume they forgot the + but included country code
        return "+" + digits
    }

    // MARK: - Resend countdown (Task-based, always on MainActor)

    private func startResendCountdown() {
        resendTask?.cancel()
        resendSeconds = 60
        resendTask = Task { @MainActor in
            while resendSeconds > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                resendSeconds -= 1
            }
        }
    }

    private func stopResendCountdown() {
        resendTask?.cancel()
        resendTask = nil
        resendSeconds = 0
    }

    // MARK: - Error mapping

    private func friendlyError(_ error: Error) -> String {
        let msg = error.localizedDescription.lowercased()
        if msg.contains("too many") || msg.contains("quota") {
            return "Too many attempts. Please wait a few minutes and try again."
        }
        if msg.contains("invalid") && msg.contains("phone") {
            return "Invalid phone number. Make sure to include your country code (e.g. +1 for US)."
        }
        if msg.contains("network") || msg.contains("connection") {
            return "Network error. Check your connection and try again."
        }
        if msg.contains("credential") || msg.contains("code") || msg.contains("invalid") {
            return "Incorrect code. Please check the SMS and try again."
        }
        if msg.contains("expired") {
            return "Code expired. Tap 'Resend code' to get a new one."
        }
        if msg.contains("blocked") || msg.contains("captcha") || msg.contains("apns") || msg.contains("push") {
            return "Verification unavailable on this device. Use a physical device with an active SIM, or use a test number in Firebase Console."
        }
        return error.localizedDescription
    }

    // MARK: - Helpers

    private var stepIndex: Int {
        switch step {
        case .phone: return 0
        case .otp:   return 1
        case .name:  return 2
        }
    }
}

// MARK: - OTP Boxes

private struct OTPBoxes: View {
    @Binding var otp: String

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<6, id: \.self) { i in
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.vxCard)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(
                                    i < otp.count ? Color.vxAccent : Color.white.opacity(0.1),
                                    lineWidth: i < otp.count ? 1.5 : 1
                                )
                        )
                        .frame(height: 52)

                    if i < otp.count {
                        let idx = otp.index(otp.startIndex, offsetBy: i)
                        Text(String(otp[idx]))
                            .font(.system(size: 22, weight: .bold, design: .monospaced))
                            .foregroundColor(.vxAccent)
                    } else if i == otp.count {
                        // Blinking cursor on active box
                        BlinkingCursor()
                    }
                }
            }
        }
        // Invisible text field driving input
        .overlay(
            TextField("", text: Binding(
                get: { otp },
                set: { otp = String($0.filter(\.isNumber).prefix(6)) }
            ))
            .keyboardType(.numberPad)
            .opacity(0.01)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        )
    }
}

private struct BlinkingCursor: View {
    @State private var visible = true
    var body: some View {
        Rectangle()
            .fill(Color.vxAccent.opacity(0.6))
            .frame(width: 2, height: 22)
            .opacity(visible ? 1 : 0)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.5).repeatForever()) {
                    visible = false
                }
            }
    }
}

// MARK: - Error Banner

private struct ErrorBanner: View {
    let message:  String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 16))
                .foregroundColor(.vxRed)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.4))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.vxRed.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.vxRed.opacity(0.3), lineWidth: 1))
        )
    }
}

// MARK: - Step Indicator

private struct StepIndicator: View {
    let current: Int
    private let total = 3
    private let labels = ["Phone", "Verify", "Profile"]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<total, id: \.self) { i in
                ZStack {
                    Circle()
                        .fill(i <= current ? Color.vxPurple : Color.vxCard)
                        .frame(width: 28, height: 28)
                    if i < current {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.black)
                    } else {
                        Text("\(i + 1)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(i == current ? .black : .white.opacity(0.35))
                    }
                }
                .overlay(
                    Text(labels[i])
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(i == current ? .vxPurple : .white.opacity(0.3))
                        .offset(y: 20),
                    alignment: .bottom
                )

                if i < total - 1 {
                    Rectangle()
                        .fill(i < current ? Color.vxPurple : Color.vxCard)
                        .frame(height: 2)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 40)
        .padding(.bottom, 14)
    }
}

// MARK: - Reusable Primary Button

struct VXPrimaryButton: View {
    let title:     String
    let isLoading: Bool
    let action:    () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                LinearGradient(
                    colors: [Color.vxPurple, Color(hex: "9B81FF")],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .cornerRadius(16)

                if isLoading {
                    ProgressView().tint(.black)
                } else {
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.black)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .shadow(color: Color.vxPurple.opacity(0.5), radius: 14)
        }
        .buttonStyle(.plain)
        .disabled(isLoading)
        .padding(.top, 4)
    }
}

#Preview {
    UserRegistrationView(onComplete: {})
        .environmentObject(FirebaseManager.shared)
}
