//
//  OnboardingView.swift
//  VaultX
//
//  Shown on first launch. Introduces VaultX's four pillars and
//  walks the user into setting up their PIN.
//

import SwiftUI

// MARK: - Onboarding Page Model

private struct OnboardingPage: Identifiable {
    let id           = UUID()
    let icon:        String
    let color:       Color
    let title:       String
    let subtitle:    String
    let detail:      String
}

private let pages: [OnboardingPage] = [
    OnboardingPage(
        icon:     "lock.shield.fill",
        color:    .vxAccent,
        title:    "Zero Knowledge",
        subtitle: "Your data. Your keys.",
        detail:   "VaultX never sees your data. Everything is encrypted on your device before it touches any server. Even we can't read it."
    ),
    OnboardingPage(
        icon:     "key.fill",
        color:    .vxPurple,
        title:    "AES-256 Vault",
        subtitle: "Military-grade encryption.",
        detail:   "Passwords, notes, cards, and photos are protected with the same encryption trusted by governments and banks worldwide."
    ),
    OnboardingPage(
        icon:     "bubble.left.and.bubble.right.fill",
        color:    .vxAccent,
        title:    "E2E Messaging",
        subtitle: "Curve25519 · Forward secrecy.",
        detail:   "Every message uses a fresh key pair. Even if your device is compromised, past messages stay private forever."
    ),
    OnboardingPage(
        icon:     "phone.fill",
        color:    .vxRed,
        title:    "Encrypted Calls",
        subtitle: "WebRTC · DTLS-SRTP.",
        detail:   "Crystal-clear voice calls protected by the same encryption protocol used by Signal and major enterprises."
    )
]

// MARK: - Onboarding View

struct OnboardingView: View {

    var onComplete: () -> Void

    @State private var currentPage = 0
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // Skip button
                HStack {
                    Spacer()
                    if currentPage < pages.count - 1 {
                        Button("Skip") {
                            withAnimation { currentPage = pages.count - 1 }
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white.opacity(0.35))
                        .padding(.trailing, 24)
                        .padding(.top, 16)
                    }
                }
                .frame(height: 48)

                // Page content
                TabView(selection: $currentPage) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        OnboardingPageView(page: page)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut, value: currentPage)

                // Dot indicators
                HStack(spacing: 8) {
                    ForEach(0..<pages.count, id: \.self) { i in
                        Capsule()
                            .fill(i == currentPage ? pages[currentPage].color : Color.white.opacity(0.2))
                            .frame(width: i == currentPage ? 24 : 8, height: 8)
                            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: currentPage)
                    }
                }
                .padding(.bottom, 28)

                // Action button
                Button(action: advance) {
                    ZStack {
                        LinearGradient(
                            colors: [pages[currentPage].color, pages[currentPage].color.opacity(0.7)],
                            startPoint: .leading, endPoint: .trailing
                        )
                        .cornerRadius(16)

                        Text(currentPage == pages.count - 1 ? "Get Started" : "Next")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.black)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .shadow(color: pages[currentPage].color.opacity(0.5), radius: 14)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 28)
                .padding(.bottom, 16)
                .animation(.easeInOut(duration: 0.2), value: currentPage)
            }
        }
    }

    private func advance() {
        if currentPage < pages.count - 1 {
            withAnimation { currentPage += 1 }
        } else {
            onComplete()
        }
    }
}

// MARK: - Individual Page

private struct OnboardingPageView: View {
    let page: OnboardingPage
    @State private var appear = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // Icon
            ZStack {
                Circle()
                    .fill(page.color.opacity(0.08))
                    .frame(width: 160, height: 160)
                Circle()
                    .fill(page.color.opacity(0.15))
                    .frame(width: 110, height: 110)
                    .overlay(Circle().stroke(page.color.opacity(0.2), lineWidth: 1))
                Image(systemName: page.icon)
                    .font(.system(size: 44, weight: .medium))
                    .foregroundColor(page.color)
                    .shadow(color: page.color.opacity(0.8), radius: 14)
            }
            .scaleEffect(appear ? 1.0 : 0.7)
            .opacity(appear ? 1.0 : 0.0)
            .padding(.bottom, 40)

            // Text
            VStack(spacing: 14) {
                Text(page.title)
                    .font(.system(size: 32, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)

                Text(page.subtitle)
                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    .foregroundColor(page.color)

                Text(page.detail)
                    .font(.system(size: 15))
                    .foregroundColor(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
            }
            .opacity(appear ? 1.0 : 0.0)
            .offset(y: appear ? 0 : 20)

            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.72).delay(0.1)) {
                appear = true
            }
        }
        .onDisappear { appear = false }
    }
}
