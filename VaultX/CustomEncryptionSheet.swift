//
//  CustomEncryptionSheet.swift
//  VaultX
//
//  Sheet that lets the user build a custom encryption pipeline:
//    • Primary cipher  (AES-256-GCM  or  ChaCha20-Poly1305)
//    • Double-layer    (wraps with the other cipher on top)
//    • Enhanced KDF    (HKDF-SHA512 instead of HKDF-SHA256)
//

import SwiftUI

struct CustomEncryptionSheet: View {

    @ObservedObject var settings: EncryptionSettings
    var onConfigChange: (CustomCipherConfig) -> Void

    @Environment(\.dismiss) private var dismiss

    // Local working copy — committed on "Apply"
    @State private var config: CustomCipherConfig = CustomCipherConfig()

    var body: some View {
        NavigationView {
            ZStack {
                Color.vxBackground.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {

                        // ── Score banner ────────────────────────────────
                        scoreBanner

                        // ── Primary cipher ──────────────────────────────
                        sectionCard(title: "PRIMARY CIPHER") {
                            ForEach(CipherAlgorithm.allCases) { algo in
                                cipherRow(algo: algo)
                                if algo != CipherAlgorithm.allCases.last {
                                    Divider().background(Color.white.opacity(0.06))
                                }
                            }
                        }

                        // ── Pipeline options ────────────────────────────
                        sectionCard(title: "PIPELINE OPTIONS") {
                            toggleRow(
                                icon: "square.stack.3d.up.fill",
                                color: .vxPurple,
                                title: "Double-Layer Encryption",
                                subtitle: config.doubleLayer
                                    ? secondaryCipherLabel
                                    : "Wrap with a second cipher for extra depth",
                                isOn: $config.doubleLayer
                            )
                            Divider().background(Color.white.opacity(0.06))
                            toggleRow(
                                icon: "key.fill",
                                color: .vxOrange,
                                title: "Enhanced KDF",
                                subtitle: config.enhancedKDF
                                    ? "HKDF-SHA512 · Stronger key derivation"
                                    : "HKDF-SHA256 (default)",
                                isOn: $config.enhancedKDF
                            )
                        }

                        // ── Active pipeline label ───────────────────────
                        pipelinePreview

                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                }
            }
            .navigationTitle("Custom Encryption")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.white.opacity(0.6))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        settings.customConfig = config
                        settings.level = .custom
                        onConfigChange(config)
                        dismiss()
                    }
                    .foregroundColor(.vxAccent)
                    .fontWeight(.semibold)
                }
            }
        }
        .onAppear { config = settings.customConfig }
    }

    // MARK: - Sub-views

    private var scoreBanner: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(Color.vxAccent.opacity(0.25), lineWidth: 2)
                    .frame(width: 56, height: 56)
                Text(config.scoreLabel)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(.vxAccent)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Security Score")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.5))
                ProgressView(value: config.score)
                    .tint(.vxAccent)
                    .frame(maxWidth: .infinity)
                Text(String(format: "%.0f%%", config.score * 100))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(.vxAccent)
            }
        }
        .padding(16)
        .background(Color.vxCard)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var pipelinePreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ACTIVE PIPELINE")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.35))
                .tracking(1)
            Text(config.pipelineLabel)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundColor(.vxAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.vxAccent.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.35))
                .tracking(1)
                .padding(.bottom, 8)
            VStack(spacing: 0) {
                content()
            }
            .background(Color.vxCard)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func cipherRow(algo: CipherAlgorithm) -> some View {
        let selected = config.primaryCipher == algo
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) { config.primaryCipher = algo }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.vxPurple.opacity(selected ? 0.2 : 0.08))
                        .frame(width: 36, height: 36)
                    Image(systemName: algo.icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(selected ? .vxPurple : .white.opacity(0.4))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(algo.label)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                    Text(algo.proNote)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.38))
                        .lineLimit(2)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.vxPurple)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.38))
            }
            Spacer()
            Toggle("", isOn: isOn)
                .tint(color)
                .labelsHidden()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Helpers

    private var secondaryCipherLabel: String {
        switch config.primaryCipher {
        case .aes256:   return "AES-256-GCM → ChaCha20-Poly1305"
        case .chacha20: return "ChaCha20-Poly1305 → AES-256-GCM"
        }
    }
}
