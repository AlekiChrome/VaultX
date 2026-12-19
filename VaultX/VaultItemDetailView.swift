//
//  VaultItemDetailView.swift
//  VaultX
//
//  Shows everything saved in one vault item. Passwords stay hidden until revealed.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct VaultItemDetailView: View {
    let item: VaultItem

    @Environment(\.dismiss) private var dismiss
    @State private var isRevealed = false
    @State private var copied     = false

    private var isPassword: Bool { item.category == .password }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !item.subtitle.isEmpty {
                            section(label: subtitleLabel) { value(item.subtitle) }
                        }

                        if let content = item.content {
                            section(label: isPassword ? "Password" : "Notes") {
                                HStack(alignment: .top, spacing: 16) {
                                    value(isPassword && !isRevealed ? "••••••••••" : content)
                                    Spacer(minLength: 0)
                                    if isPassword { revealButton }
                                    copyButton(content)
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.vxAccent)
                }
            }
        }
    }

    // MARK: - Subviews

    private func section<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.4))
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.vxCard)
                .cornerRadius(14)
        }
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundColor(.white)
    }

    private var revealButton: some View {
        Button(action: { isRevealed.toggle() }) {
            Image(systemName: isRevealed ? "eye.slash" : "eye")
                .foregroundColor(.vxAccent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRevealed ? "Hide password" : "Show password")
    }

    private func copyButton(_ text: String) -> some View {
        Button(action: { copy(text) }) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .foregroundColor(.vxAccent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "Copied" : "Copy")
    }

    private var subtitleLabel: String {
        switch item.category {
        case .password: return "Username"
        case .note:     return "Preview"
        case .card:     return "Last 4"
        case .document: return "Reference"
        }
    }

    /// Copies to this device only and clears the clipboard after a minute.
    private func copy(_ text: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: text]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        copied = true
    }
}
