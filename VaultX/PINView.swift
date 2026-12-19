//
//  PINView.swift
//  VaultX
//
//  PIN setup (first-time) and PIN entry (unlock) views with a custom numpad.
//

import SwiftUI
import Combine

// MARK: - PIN Setup View

/// Guides the user through creating and confirming a new 6-digit PIN.
struct PINSetupView: View {
    /// Called once the user has entered and confirmed a matching PIN.
    let onComplete: (String) -> Void

    @State private var step: SetupStep = .create
    @State private var firstPIN  = ""
    @State private var confirmPIN = ""
    @State private var shakeOffset: CGFloat = 0
    @State private var mismatch = false

    enum SetupStep { case create, confirm }

    private var currentPIN: Binding<String> {
        step == .create ? $firstPIN : $confirmPIN
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // Icon + title
            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.vxAccent.opacity(0.1))
                        .frame(width: 88, height: 88)
                    Image(systemName: "key.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundColor(.vxAccent)
                        .shadow(color: .vxAccent.opacity(0.7), radius: 10)
                }

                Text(step == .create ? "Create PIN" : "Confirm PIN")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                Text(step == .create
                     ? "Choose a 6-digit PIN to secure your vault"
                     : "Re-enter your PIN to confirm")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.4))
                    .multilineTextAlignment(.center)

                if mismatch {
                    Text("PINs don't match — try again")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.vxRed)
                        .transition(.opacity)
                }
            }
            .padding(.bottom, 36)

            // Dots
            PINDots(filled: step == .create ? firstPIN.count : confirmPIN.count)
                .offset(x: shakeOffset)
                .padding(.bottom, 36)

            // Numpad
            PINPad(pin: currentPIN, maxDigits: 6, onComplete: handleComplete)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.vxBackground)
    }

    private func handleComplete() {
        if step == .create {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                step = .confirm
            }
        } else {
            if confirmPIN == firstPIN {
                onComplete(firstPIN)
            } else {
                // Mismatch — shake and reset confirm
                mismatch = true
                shakeAnimation()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    confirmPIN = ""
                    withAnimation { mismatch = false }
                }
            }
        }
    }

    private func shakeAnimation() {
        let offsets: [CGFloat] = [12, -12, 9, -9, 6, -6, 0]
        for (i, offset) in offsets.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.07) {
                withAnimation(.easeOut(duration: 0.06)) { shakeOffset = offset }
            }
        }
    }
}

// MARK: - PIN Entry View

/// Presents the numpad for the user to enter their existing PIN.
struct PINEntryView: View {
    /// Return `true` if the PIN is correct (vault will unlock), `false` to shake + retry.
    let validate:  (String) -> Bool
    let onCancel:  (() -> Void)?
    /// Optional: called after a successful validation (for flows that don't remove the view).
    var onSuccess: (() -> Void)? = nil

    @EnvironmentObject private var auth: AuthManager

    @State private var pin = ""
    @State private var shakeOffset: CGFloat = 0
    @State private var showError = false
    @State private var now = Date()

    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// Seconds left before another PIN can be tried, or 0.
    private var secondsBlocked: Int {
        guard let until = auth.pinLockedUntil else { return 0 }
        return max(0, Int(until.timeIntervalSince(now).rounded(.up)))
    }

    private var blockedMessage: String {
        let time = Duration.seconds(secondsBlocked).formatted(.time(pattern: .minuteSecond))
        return "Too many attempts. Try again in \(time)"
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.vxPurple.opacity(0.1))
                        .frame(width: 88, height: 88)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundColor(.vxPurple)
                        .shadow(color: .vxPurple.opacity(0.7), radius: 10)
                }

                Text("Enter PIN")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundColor(.white)

                if showError || secondsBlocked > 0 {
                    Text(secondsBlocked > 0 ? blockedMessage : "Incorrect PIN")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.vxRed)
                        .transition(.opacity)
                }
            }
            .padding(.bottom, 36)

            PINDots(filled: pin.count)
                .offset(x: shakeOffset)
                .padding(.bottom, 36)

            PINPad(pin: $pin, maxDigits: 6, onComplete: handleComplete)
                .disabled(secondsBlocked > 0)
                .opacity(secondsBlocked > 0 ? 0.35 : 1)

            if let cancel = onCancel {
                Button("Use Face ID instead", action: cancel)
                    .font(.system(size: 14))
                    .foregroundColor(.vxAccent)
                    .padding(.top, 28)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.vxBackground)
        .onReceive(clock) { now = $0 }
    }

    private func handleComplete() {
        let entered = pin

        if validate(entered) {
            onSuccess?()
            // If no onSuccess provided, parent handles unlock by removing this view
        } else {
            now = Date()
            showError = true
            shakeAnimation()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                pin = ""
            }
        }
    }

    private func shakeAnimation() {
        let offsets: [CGFloat] = [12, -12, 9, -9, 6, -6, 0]
        for (i, offset) in offsets.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.07) {
                withAnimation(.easeOut(duration: 0.06)) { shakeOffset = offset }
            }
        }
    }
}

// MARK: - PIN Dots

private struct PINDots: View {
    let filled: Int
    private let total = 6

    var body: some View {
        HStack(spacing: 16) {
            ForEach(0..<total, id: \.self) { i in
                Circle()
                    .fill(i < filled ? Color.vxPurple : Color.white.opacity(0.15))
                    .frame(width: 14, height: 14)
                    .shadow(color: i < filled ? Color.vxPurple.opacity(0.8) : .clear, radius: 6)
                    .scaleEffect(i < filled ? 1.1 : 1.0)
                    .animation(.spring(response: 0.2, dampingFraction: 0.6), value: filled)
            }
        }
    }
}

// MARK: - PIN Pad

private struct PINPad: View {
    @Binding var pin: String
    let maxDigits: Int
    let onComplete: () -> Void

    private let rows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"],
        ["",  "0", "⌫"]
    ]

    var body: some View {
        VStack(spacing: 14) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 14) {
                    ForEach(row, id: \.self) { key in
                        PINKey(label: key, isVisible: !key.isEmpty) {
                            tapped(key)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 44)
    }

    private func tapped(_ key: String) {
        switch key {
        case "⌫":
            guard !pin.isEmpty else { return }
            pin.removeLast()
        case "":
            break
        default:
            guard pin.count < maxDigits else { return }
            pin.append(key)
            if pin.count == maxDigits {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    onComplete()
                }
            }
        }
    }
}

// MARK: - PIN Key

private struct PINKey: View {
    let label: String
    let isVisible: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.vxCard)
                    .overlay(Circle().stroke(Color.white.opacity(0.07), lineWidth: 1))
                    .frame(width: 78, height: 78)

                if isVisible {
                    Text(label)
                        .font(.system(
                            size: label == "⌫" ? 22 : 28,
                            weight: .semibold,
                            design: label == "⌫" ? .default : .rounded
                        ))
                        .foregroundColor(.white)
                }
            }
        }
        .buttonStyle(PINKeyStyle())
        .disabled(!isVisible)
        .opacity(isVisible ? 1 : 0)
    }
}

private struct PINKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1.0)
            .brightness(configuration.isPressed ? 0.05 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
