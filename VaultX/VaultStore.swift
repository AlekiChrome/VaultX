//
//  VaultStore.swift
//  VaultX
//
//  Encrypted persistence layer.
//  All data is AES-256-GCM encrypted before hitting disk.
//  Media files use a per-file key that is itself wrapped with the master key.
//

import Foundation
import Combine
import CryptoKit
import UIKit

// MARK: - Media Types

enum MediaType: String, Codable {
    case photo, video

    var icon: String {
        switch self {
        case .photo: return "photo.fill"
        case .video: return "video.fill"
        }
    }
}

// MARK: - Encrypted Media

struct EncryptedMedia: Identifiable, Codable {
    let id: UUID
    let filename: String
    let mediaType: MediaType
    /// AES-256-GCM encrypted JPEG thumbnail (master key)
    let encryptedThumbnail: Data
    /// AES-256-GCM encrypted per-file SymmetricKey bytes (master key)
    let encryptedFileKey: Data
    let dateAdded: Date
}

// MARK: - Vault Store

@MainActor
final class VaultStore: ObservableObject {

    @Published private(set) var items:      [VaultItem]      = []
    @Published private(set) var mediaItems: [EncryptedMedia] = []

    /// Published so views redraw on lock and unlock even when there are no items.
    @Published private var masterKey: SymmetricKey?

    // MARK: Paths

    private var vaultDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir  = docs.appendingPathComponent("VaultX", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var itemsURL: URL { vaultDir.appendingPathComponent("items.enc")      }
    private var mediaURL: URL { vaultDir.appendingPathComponent("media_index.enc") }

    // MARK: Lock / Unlock

    var isLocked: Bool { masterKey == nil }

    func unlock(with key: SymmetricKey) {
        masterKey = key
        try? loadItems()
        try? loadMediaIndex()
    }

    func lock() {
        masterKey  = nil
        items      = []
        mediaItems = []
    }

    // MARK: Vault Item CRUD

    func addItem(_ item: VaultItem) throws {
        guard masterKey != nil else { throw StoreError.locked }
        items.append(item)
        try saveItems()
    }

    func removeItem(_ item: VaultItem) {
        items.removeAll { $0.id == item.id }
        try? saveItems()
    }

    func toggleFavorite(_ item: VaultItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isFavorite.toggle()
        try? saveItems()
    }

    // MARK: Media

    func addPhoto(_ imageData: Data, filename: String) throws {
        guard let key = masterKey else { throw StoreError.locked }

        // Encrypted thumbnail (master key)
        let thumbData    = makeThumbnail(from: imageData)
        let encThumb     = try CryptoEngine.encrypt(thumbData, using: key)

        // Per-file key + encrypted key (master key)
        let fileKey      = CryptoEngine.generateKey()
        let fileKeyRaw   = fileKey.withUnsafeBytes { Data($0) }
        let encFileKey   = try CryptoEngine.encrypt(fileKeyRaw, using: key)

        // Encrypt the full image with the per-file key
        let encImage     = try CryptoEngine.encrypt(imageData, using: fileKey)

        let media = EncryptedMedia(
            id: UUID(), filename: filename, mediaType: .photo,
            encryptedThumbnail: encThumb, encryptedFileKey: encFileKey,
            dateAdded: Date()
        )

        let fileURL = vaultDir.appendingPathComponent(media.id.uuidString + ".enc")
        try encImage.write(to: fileURL, options: [.completeFileProtection, .atomic])

        mediaItems.append(media)
        try saveMediaIndex()
    }

    func decryptThumbnail(for media: EncryptedMedia) -> Data? {
        guard let key = masterKey else { return nil }
        return try? CryptoEngine.decrypt(media.encryptedThumbnail, using: key)
    }

    func decryptMediaData(for media: EncryptedMedia) throws -> Data {
        guard let key = masterKey else { throw StoreError.locked }
        let fileKeyRaw = try CryptoEngine.decrypt(media.encryptedFileKey, using: key)
        let fileKey    = SymmetricKey(data: fileKeyRaw)
        let fileURL    = vaultDir.appendingPathComponent(media.id.uuidString + ".enc")
        let encData    = try Data(contentsOf: fileURL)
        return try CryptoEngine.decrypt(encData, using: fileKey)
    }

    func removeMedia(_ media: EncryptedMedia) {
        mediaItems.removeAll { $0.id == media.id }
        let url = vaultDir.appendingPathComponent(media.id.uuidString + ".enc")
        try? FileManager.default.removeItem(at: url)
        try? saveMediaIndex()
    }

    // MARK: Persistence

    private func saveItems() throws {
        guard let key = masterKey else { throw StoreError.locked }
        let plain = try JSONEncoder().encode(items)
        let enc   = try CryptoEngine.encrypt(plain, using: key)
        try enc.write(to: itemsURL, options: [.completeFileProtection, .atomic])
    }

    private func loadItems() throws {
        guard let key = masterKey else { throw StoreError.locked }
        guard FileManager.default.fileExists(atPath: itemsURL.path) else { return }
        let enc   = try Data(contentsOf: itemsURL)
        let plain = try CryptoEngine.decrypt(enc, using: key)
        items = try JSONDecoder().decode([VaultItem].self, from: plain)
    }

    private func saveMediaIndex() throws {
        guard let key = masterKey else { throw StoreError.locked }
        let plain = try JSONEncoder().encode(mediaItems)
        let enc   = try CryptoEngine.encrypt(plain, using: key)
        try enc.write(to: mediaURL, options: [.completeFileProtection, .atomic])
    }

    private func loadMediaIndex() throws {
        guard let key = masterKey else { throw StoreError.locked }
        guard FileManager.default.fileExists(atPath: mediaURL.path) else { return }
        let enc   = try Data(contentsOf: mediaURL)
        let plain = try CryptoEngine.decrypt(enc, using: key)
        mediaItems = try JSONDecoder().decode([EncryptedMedia].self, from: plain)
    }

    // MARK: Thumbnail helper

    private func makeThumbnail(from data: Data, size: CGSize = CGSize(width: 240, height: 240)) -> Data {
        guard let image = UIImage(data: data) else { return data }
        let renderer = UIGraphicsImageRenderer(size: size)
        let thumb = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return thumb.jpegData(compressionQuality: 0.75) ?? data
    }

    // MARK: Error

    enum StoreError: LocalizedError {
        case locked
        var errorDescription: String? { "Vault is locked." }
    }
}
