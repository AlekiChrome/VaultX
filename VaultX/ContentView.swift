//
//  ContentView.swift
//  VaultX
//
//  Root coordinator view.
//  Flow:
//    1. No PIN yet       → Onboarding → PINSetupView
//    2. PIN set, locked  → PINEntryView
//    3. Unlocked         → MainTabView
//

import SwiftUI
import LocalAuthentication

// MARK: - Content View

struct ContentView: View {

    @StateObject private var authManager = AuthManager()
    @StateObject private var settings    = EncryptionSettings.shared
    @StateObject private var firebase    = FirebaseManager.shared
    @StateObject private var vaultStore  = VaultStore()
    @StateObject private var chatManager = ChatManager()
    @StateObject private var callManager = CallManager()

    @State private var isUnlocked  = false
    @State private var isSettingPIN = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if !authManager.hasPIN {
                if isSettingPIN {
                    PINSetupView { pin in
                        isUnlocked = true
                        vaultStore.unlock(with: authManager.setupPIN(pin))
                    }
                } else {
                    OnboardingView {
                        withAnimation(.easeInOut(duration: 0.3)) { isSettingPIN = true }
                    }
                }
            } else if !isUnlocked {
                lockScreen
            } else {
                MainTabView()
            }
        }
        .environmentObject(authManager)
        .environmentObject(settings)
        .environmentObject(firebase)
        .environmentObject(vaultStore)
        .environmentObject(chatManager)
        .environmentObject(callManager)
        .preferredColorScheme(.dark)
        // Pause all network listeners when backgrounded; resume when active
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                if firebase.isRegistered {
                    chatManager.startListening()
                    callManager.startListening()
                }
            case .background, .inactive:
                chatManager.stopListening()
                callManager.stopListening()
            default:
                break
            }
        }
    }

    // MARK: - Lock Screen

    private var lockScreen: some View {
        ZStack {
            Color.vxBackground.ignoresSafeArea()

            VStack(spacing: 32) {

                VStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color.vxPurple.opacity(0.15))
                            .frame(width: 88, height: 88)
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .stroke(Color.vxPurple.opacity(0.25), lineWidth: 1)
                            )
                            .shadow(color: Color.vxPurple.opacity(0.3), radius: 16)
                        Image("AppLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Text("VaultX")
                        .font(.system(size: 28, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                    Text("Enter PIN to unlock")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.4))
                }

                PINEntryView(
                    validate:  { pin in
                        guard let key = authManager.unlockWithPIN(pin) else { return false }
                        authManager.persistKeyForBiometrics(key)
                        vaultStore.unlock(with: key)
                        return true
                    },
                    onCancel:  nil,
                    onSuccess: { withAnimation(.easeInOut(duration: 0.3)) { isUnlocked = true } }
                )
                .padding(.horizontal, 24)

                // Face ID / Touch ID button
                if authManager.canUseBiometrics {
                    Button(action: tryBiometrics) {
                        HStack(spacing: 8) {
                            Image(systemName: authManager.biometricType == .faceID
                                  ? "faceid" : "touchid")
                                .font(.system(size: 20, weight: .medium))
                            Text(authManager.biometricType == .faceID
                                 ? "Unlock with Face ID"
                                 : "Unlock with Touch ID")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundColor(.vxAccent)
                        .padding(.vertical, 14)
                        .padding(.horizontal, 28)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.vxAccent.opacity(0.1))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(Color.vxAccent.opacity(0.25), lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .onAppear { tryBiometrics() }
    }

    private func tryBiometrics() {
        guard authManager.canUseBiometrics else { return }
        Task {
            guard let key = await authManager.unlockWithBiometrics() else { return }
            // Open the vault with the same key so the Vault tab doesn't ask again.
            vaultStore.unlock(with: key)
            withAnimation(.easeInOut(duration: 0.3)) { isUnlocked = true }
        }
    }
}

// MARK: - Main Tab View

private struct MainTabView: View {

    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {

            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(0)

            MessagesView()
                .tabItem { Label("Messages", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(1)

            CallsView()
                .tabItem { Label("Calls", systemImage: "phone.fill") }
                .tag(2)

            VaultView()
                .tabItem { Label("Vault", systemImage: "lock.fill") }
                .tag(3)
        }
        .tint(.vxAccent)
        .preferredColorScheme(.dark)
    }
}

#Preview {
    ContentView()
}
