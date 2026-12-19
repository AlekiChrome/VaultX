//
//  EncryptionSettings.swift
//  VaultX
//
//  Singleton ObservableObject that stores the user's chosen encryption level
//  and, when they select Custom, the fine-grained cipher configuration.
//  Persisted in UserDefaults so it survives app restarts.
//

import Foundation
import Combine
import SwiftUI

// MARK: - Encryption Level

enum EncryptionLevel: String, Codable, CaseIterable, Identifiable {
    case standard = "standard"
    case high     = "high"
    case maximum  = "maximum"
    case custom   = "custom"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .high:     return "High"
        case .maximum:  return "Maximum"
        case .custom:   return "Custom"
        }
    }

    var algorithm: String {
        switch self {
        case .standard: return "AES-256-GCM"
        case .high:     return "AES-256-GCM + HKDF"
        case .maximum:  return "ChaCha20 + AES-256 · Double"
        case .custom:   return "User-defined pipeline"
        }
    }

    var color: Color {
        switch self {
        case .standard: return .vxAccent
        case .high:     return .vxPurple
        case .maximum:  return .vxOrange
        case .custom:   return .vxRed
        }
    }
}

// MARK: - Cipher Algorithm

enum CipherAlgorithm: String, Codable, CaseIterable, Identifiable {
    case aes256   = "aes256"
    case chacha20 = "chacha20"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .aes256:   return "AES-256-GCM"
        case .chacha20: return "ChaCha20-Poly1305"
        }
    }

    var shortLabel: String {
        switch self {
        case .aes256:   return "AES-256"
        case .chacha20: return "ChaCha20"
        }
    }

    var icon: String {
        switch self {
        case .aes256:   return "cpu.fill"
        case .chacha20: return "waveform.path"
        }
    }

    var proNote: String {
        switch self {
        case .aes256:
            return "Hardware-accelerated on Apple Silicon. NIST-approved, FIPS 140-2 compliant. Optimal for Apple devices."
        case .chacha20:
            return "Software-optimized, constant-time implementation. Resistant to cache-timing attacks. Preferred in high-threat environments."
        }
    }
}

// MARK: - Custom Cipher Config

struct CustomCipherConfig: Codable, Equatable {

    /// The primary cipher applied first to the plaintext.
    var primaryCipher: CipherAlgorithm = .aes256

    /// When true, applies a second cipher on top of the primary layer.
    /// Primary = AES-256 → outer = ChaCha20.
    /// Primary = ChaCha20 → outer = AES-256.
    var doubleLayer: Bool = false

    /// When true, uses HKDF-SHA512 instead of HKDF-SHA256 for key derivation.
    /// Note: changing this setting affects only newly encrypted items.
    var enhancedKDF: Bool = false

    // MARK: Derived helpers

    /// Human-readable description of the active pipeline.
    var pipelineLabel: String {
        if doubleLayer {
            switch primaryCipher {
            case .aes256:   return "AES-256-GCM → ChaCha20-Poly1305"
            case .chacha20: return "ChaCha20-Poly1305 → AES-256-GCM"
            }
        }
        return primaryCipher.label
    }

    /// 0.0 – 1.0 security score for this config.
    var score: Double {
        var s = 0.0
        s += primaryCipher == .aes256 ? 0.75 : 0.78   // ChaCha gets slight edge
        s += doubleLayer  ? 0.15 : 0.0
        s += enhancedKDF  ? 0.07 : 0.0
        return min(s, 1.0)
    }

    var scoreLabel: String {
        let s = score
        if s >= 0.95 { return "Maximum" }
        if s >= 0.85 { return "Military" }
        if s >= 0.75 { return "Strong"  }
        return "Good"
    }
}

// MARK: - Encryption Settings

final class EncryptionSettings: ObservableObject {

    // MARK: Singleton

    static let shared = EncryptionSettings()

    // MARK: Published

    @Published var level: EncryptionLevel {
        didSet { UserDefaults.standard.set(level.rawValue, forKey: Keys.level) }
    }

    @Published var customConfig: CustomCipherConfig {
        didSet { saveCustomConfig() }
    }

    // MARK: Private keys

    private enum Keys {
        static let level  = "vaultx.encryptionLevel"
        static let custom = "vaultx.customCipherConfig"
    }

    // MARK: Init

    private init() {
        let stored = UserDefaults.standard.string(forKey: Keys.level) ?? "high"
        self.level = EncryptionLevel(rawValue: stored) ?? .high
        self.customConfig = Self.loadCustomConfig()
    }

    // MARK: Persistence helpers

    private static func loadCustomConfig() -> CustomCipherConfig {
        guard
            let data   = UserDefaults.standard.data(forKey: Keys.custom),
            let config = try? JSONDecoder().decode(CustomCipherConfig.self, from: data)
        else { return CustomCipherConfig() }
        return config
    }

    private func saveCustomConfig() {
        if let data = try? JSONEncoder().encode(customConfig) {
            UserDefaults.standard.set(data, forKey: Keys.custom)
        }
    }
}
