//
//  VaultView.swift
//  VaultX
//
//  Phase 2: Real AES-256 encryption, Face ID / PIN auth, encrypted photo vault.
//

import SwiftUI
import LocalAuthentication

// MARK: - Vault View

struct VaultView: View {
    @EnvironmentObject private var store: VaultStore
    @EnvironmentObject private var auth:  AuthManager

    @State private var searchText       = ""
    @State private var selectedCategory: VaultCategory? = nil
    @State private var showingAddItem   = false
    @State private var showPINEntry     = false
    @State private var openItem:        VaultItem?

    var filtered: [VaultItem] {
        store.items.filter { item in
            let matchesCat    = selectedCategory == nil || item.category == selectedCategory
            let matchesSearch = searchText.isEmpty
                || item.title.localizedCaseInsensitiveContains(searchText)
                || item.subtitle.localizedCaseInsensitiveContains(searchText)
            return matchesCat && matchesSearch
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                if store.isLocked {
                    lockScreen
                        .transition(.opacity)
                } else {
                    unlockedContent
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: store.isLocked)
            .navigationTitle("Vault")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                if !store.isLocked {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(action: {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                store.lock()
                                showPINEntry = false
                            }
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "lock.fill").font(.system(size: 12))
                                Text("Lock").font(.system(size: 14, weight: .medium))
                            }
                            .foregroundColor(.vxRed)
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(action: { showingAddItem = true }) {
                            Image(systemName: "plus").foregroundColor(.vxAccent)
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search vault")
            .sheet(isPresented: $showingAddItem) {
                AddItemView()
            }
            .sheet(item: $openItem) { item in
                VaultItemDetailView(item: item)
            }
        }
    }

    // MARK: Lock Screen

    @ViewBuilder
    private var lockScreen: some View {
        if !auth.hasPIN {
            // First launch — set up a PIN
            PINSetupView { pin in
                let key = auth.setupPIN(pin)
                withAnimation { store.unlock(with: key) }
            }
        } else if showPINEntry || !auth.canUseBiometrics {
            PINEntryView(
                validate: { pin in
                    guard let key = auth.unlockWithPIN(pin) else { return false }
                    auth.persistKeyForBiometrics(key)
                    withAnimation { store.unlock(with: key) }
                    return true
                },
                onCancel: auth.canUseBiometrics ? { showPINEntry = false } : nil
            )
        } else {
            VaultLockedView(
                biometricLabel: biometricLabel,
                onBiometric: handleBiometric,
                onUsePIN: { showPINEntry = true }
            )
        }
    }

    // MARK: Unlocked Content

    private var unlockedContent: some View {
        VStack(spacing: 0) {
            VaultStatsBar(items: store.items)

            CategoryFilterBar(selectedCategory: $selectedCategory)

            Divider()
                .background(Color.white.opacity(0.07))

            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0, pinnedViews: []) {

                    // Items list
                    if filtered.isEmpty && !searchText.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 30))
                                .foregroundColor(.white.opacity(0.12))
                            Text("No results for \"\(searchText)\"")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.white.opacity(0.3))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)

                    } else if store.items.isEmpty && searchText.isEmpty {
                        emptyItemsState

                    } else {
                        ForEach(filtered) { item in
                            Button(action: { openItem = item }) {
                                VaultItemRow(item: item)
                            }
                            .buttonStyle(.plain)
                            Divider()
                                .background(Color.white.opacity(0.06))
                                .padding(.leading, 82)
                        }
                        .padding(.top, 8)
                    }

                    // Separator
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 1)
                        .padding(.vertical, 16)

                    // Photo vault section
                    PhotoVaultView()
                        .padding(.bottom, 24)
                }
            }
        }
    }

    private var emptyItemsState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.vxPurple.opacity(0.08))
                    .frame(width: 80, height: 80)
                Image(systemName: "lock.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundColor(.vxPurple.opacity(0.5))
            }
            VStack(spacing: 6) {
                Text("Vault is empty")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.3))
                Text("Tap + to add your first encrypted item")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.2))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    // MARK: Biometric unlock

    private var biometricLabel: String {
        switch auth.biometricType {
        case .faceID:   return "Unlock with Face ID"
        case .touchID:  return "Unlock with Touch ID"
        default:        return "Unlock with Biometrics"
        }
    }

    private func handleBiometric() {
        Task {
            if let key = await auth.unlockWithBiometrics() {
                await MainActor.run {
                    withAnimation { store.unlock(with: key) }
                }
            } else {
                // Biometrics failed or unavailable — fall back to PIN
                await MainActor.run { showPINEntry = true }
            }
        }
    }
}

// MARK: - Vault Locked View

struct VaultLockedView: View {
    let biometricLabel: String
    let onBiometric: () -> Void
    let onUsePIN:    () -> Void

    @State private var pulse  = false
    @State private var appear = false

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            // Pulsing lock icon
            ZStack {
                Circle()
                    .fill(Color.vxPurple.opacity(0.07))
                    .frame(width: 170, height: 170)
                    .scaleEffect(pulse ? 1.15 : 1.0)
                    .animation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true), value: pulse)

                Circle()
                    .fill(Color.vxPurple.opacity(0.13))
                    .frame(width: 116, height: 116)

                Image(systemName: "lock.fill")
                    .font(.system(size: 46, weight: .medium))
                    .foregroundColor(.vxPurple)
                    .shadow(color: Color.vxPurple.opacity(0.85), radius: 16)
            }
            .opacity(appear ? 1 : 0)
            .scaleEffect(appear ? 1 : 0.82)

            // Labels
            VStack(spacing: 8) {
                Text("Vault Locked")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                Text("Authenticate to access your\nencrypted vault.")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.4))
                    .multilineTextAlignment(.center)
            }
            .opacity(appear ? 1 : 0)

            // Biometric button
            Button(action: onBiometric) {
                HStack(spacing: 10) {
                    Image(systemName: "faceid")
                        .font(.system(size: 20, weight: .semibold))
                    Text(biometricLabel)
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
            .padding(.horizontal, 40)
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 16)

            // PIN fallback
            Button("Use PIN instead", action: onUsePIN)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(0.35))
                .opacity(appear ? 1 : 0)

            Spacer()
        }
        .onAppear {
            pulse = true
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.1)) {
                appear = true
            }
        }
    }
}

// MARK: - Vault Stats Bar

struct VaultStatsBar: View {
    let items: [VaultItem]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(VaultCategory.allCases.enumerated()), id: \.element) { idx, cat in
                let count = items.filter { $0.category == cat }.count
                VStack(spacing: 3) {
                    Text("\(count)")
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundColor(cat.color)
                    Text(cat.rawValue)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.4))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)

                if idx < VaultCategory.allCases.count - 1 {
                    Rectangle()
                        .fill(Color.white.opacity(0.07))
                        .frame(width: 1, height: 36)
                }
            }
        }
        .background(Color.vxCard)
    }
}

// MARK: - Category Filter Bar

struct CategoryFilterBar: View {
    @Binding var selectedCategory: VaultCategory?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                VaultCategoryChip(
                    title: "All", icon: "square.grid.2x2.fill",
                    color: .vxAccent, isSelected: selectedCategory == nil
                ) { selectedCategory = nil }

                ForEach(VaultCategory.allCases, id: \.self) { cat in
                    VaultCategoryChip(
                        title: cat.rawValue, icon: cat.icon,
                        color: cat.color, isSelected: selectedCategory == cat
                    ) {
                        selectedCategory = selectedCategory == cat ? nil : cat
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Color.vxBackground)
    }
}

struct VaultCategoryChip: View {
    let title: String
    let icon: String
    let color: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(isSelected ? .black : .white.opacity(0.65))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? color : Color.vxCard)
            .cornerRadius(20)
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(isSelected ? Color.clear : color.opacity(0.25), lineWidth: 1)
            )
            .shadow(color: isSelected ? color.opacity(0.5) : .clear, radius: 6)
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

// MARK: - Vault Item Row

struct VaultItemRow: View {
    let item: VaultItem
    @EnvironmentObject private var store: VaultStore
    @State private var appear = false

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(item.category.color.opacity(0.13))
                    .frame(width: 48, height: 48)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(item.category.color.opacity(0.2), lineWidth: 1)
                    )
                Image(systemName: item.category.icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(item.category.color)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Text(item.subtitle)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.38))
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 10) {
                if item.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.vxOrange)
                }
                Image(systemName: "lock.fill")
                    .font(.system(size: 11))
                    .foregroundColor(.vxAccent.opacity(0.5))
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.18))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .background(Color.vxBackground)
        .contentShape(Rectangle())
        .opacity(appear ? 1 : 0)
        .offset(y: appear ? 0 : 6)
        .onAppear {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { appear = true }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                store.removeItem(item)
            } label: {
                Label("Delete", systemImage: "trash")
            }

            Button {
                store.toggleFavorite(item)
            } label: {
                Label(item.isFavorite ? "Unfavorite" : "Favorite",
                      systemImage: item.isFavorite ? "star.slash" : "star.fill")
            }
            .tint(.vxOrange)
        }
    }
}

#Preview {
    VaultView()
        .environmentObject(AuthManager())
        .environmentObject(VaultStore())
}
