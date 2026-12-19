//
//  AddItemView.swift
//  VaultX
//
//  Sheet for adding a new encrypted vault item (passwords, notes, cards, documents).
//

import SwiftUI

struct AddItemView: View {
    @Environment(\.dismiss)    private var dismiss
    @EnvironmentObject         private var store: VaultStore

    @State private var category: VaultCategory = .password
    @State private var title    = ""
    @State private var subtitle = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var body_    = ""     // notes body / extra detail
    @State private var saveError: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {

                        // Category selector chips
                        categoryPicker
                            .padding(.top, 4)

                        // Fields card
                        VStack(spacing: 0) {
                            fieldRow(label: "Title", placeholder: titlePlaceholder, text: $title)
                            Divider().background(Color.white.opacity(0.07)).padding(.leading, 20)
                            fieldRow(label: subtitleLabel, placeholder: subtitlePlaceholder, text: $subtitle)

                            if category == .password {
                                Divider().background(Color.white.opacity(0.07)).padding(.leading, 20)
                                passwordField
                            }

                            if category == .note || category == .document {
                                Divider().background(Color.white.opacity(0.07)).padding(.leading, 20)
                                notesField
                            }
                        }
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.vxCard)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(category.color.opacity(0.18), lineWidth: 1)
                                )
                        )

                        // Encryption notice
                        encryptionBadge

                        if let err = saveError {
                            Text(err)
                                .font(.system(size: 13))
                                .foregroundColor(.vxRed)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                        }

                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                }
            }
            .navigationTitle("New \(singularCategory)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.vxBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.vxRed)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        if isSaving {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(.vxAccent)
                        } else {
                            Text("Save")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(title.isEmpty ? .white.opacity(0.25) : .vxAccent)
                        }
                    }
                    .disabled(title.isEmpty || isSaving)
                }
            }
        }
    }

    // MARK: - Subviews

    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(VaultCategory.allCases, id: \.self) { cat in
                    Button(action: { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { category = cat } }) {
                        HStack(spacing: 6) {
                            Image(systemName: cat.icon)
                                .font(.system(size: 11, weight: .semibold))
                            Text(cat.rawValue)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(category == cat ? .black : .white.opacity(0.6))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(category == cat ? cat.color : Color.vxCard)
                        .cornerRadius(20)
                        .overlay(
                            RoundedRectangle(cornerRadius: 20)
                                .stroke(category == cat ? Color.clear : cat.color.opacity(0.3), lineWidth: 1)
                        )
                        .shadow(color: category == cat ? cat.color.opacity(0.45) : .clear, radius: 8)
                    }
                    .buttonStyle(.plain)
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: category)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func fieldRow(label: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.4))
                .frame(width: 72, alignment: .leading)
            TextField(placeholder, text: text)
                .font(.system(size: 15))
                .foregroundColor(.white)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
    }

    private var passwordField: some View {
        HStack(spacing: 12) {
            Text("Password")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.4))
                .frame(width: 72, alignment: .leading)
            Group {
                if showPassword {
                    TextField("password", text: $password)
                } else {
                    SecureField("password", text: $password)
                }
            }
            .font(.system(size: 15))
            .foregroundColor(.white)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            Button(action: { showPassword.toggle() }) {
                Image(systemName: showPassword ? "eye.slash" : "eye")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.4))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showPassword ? "Hide password" : "Show password")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
    }

    private var notesField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Notes")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white.opacity(0.4))
            TextEditor(text: $body_)
                .font(.system(size: 15))
                .foregroundColor(.white)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 100)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 15)
    }

    private var encryptionBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11))
                .foregroundColor(.vxAccent)
            Text("This item will be encrypted with AES-256-GCM before storage")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.35))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.vxAccent.opacity(0.06))
        .cornerRadius(10)
    }

    // MARK: - Helpers

    private var singularCategory: String {
        switch category {
        case .password: return "Password"
        case .note:     return "Note"
        case .card:     return "Card"
        case .document: return "Document"
        }
    }

    private var titlePlaceholder: String {
        switch category {
        case .password: return "e.g. Gmail, GitHub"
        case .note:     return "Note title"
        case .card:     return "e.g. Visa Gold, Amex"
        case .document: return "Document name"
        }
    }

    private var subtitleLabel: String {
        switch category {
        case .password: return "Username"
        case .note:     return "Preview"
        case .card:     return "Last 4"
        case .document: return "Reference"
        }
    }

    private var subtitlePlaceholder: String {
        switch category {
        case .password: return "username or email"
        case .note:     return "short description"
        case .card:     return "•••• 1234"
        case .document: return "e.g. Policy #12345"
        }
    }

    // MARK: - Save

    private func save() {
        guard !title.isEmpty else { return }
        isSaving   = true
        saveError  = nil

        // For note/document, use the body as the subtitle if subtitle is blank
        let usesNotes = category == .note || category == .document
        let sub = subtitle.isEmpty && usesNotes
            ? String(body_.prefix(60))
            : subtitle

        let content: String
        switch category {
        case .password:        content = password
        case .note, .document: content = body_
        case .card:            content = ""
        }

        let item = VaultItem(
            title: title, subtitle: sub,
            content: content.isEmpty ? nil : content,
            category: category
        )

        do {
            try store.addItem(item)
            dismiss()
        } catch {
            saveError = error.localizedDescription
            isSaving  = false
        }
    }
}

#Preview {
    AddItemView()
        .environmentObject(VaultStore())
}
