//
//  VaultStore.swift
//  VaultX
//
//  Encrypted persistence layer.
//  All data is AES-256-GCM encrypted before hitting disk.
//  Media files use a per-file key that is itself wrapped with the master key.
//  Videos are encrypted in chunks so large files never have to fit in memory.
//

import Foundation
import Combine
import CryptoKit
import UIKit
import AVFoundation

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

    /// Holds a decrypted video only while it is being played.
    private var playbackDir: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("VaultXPlayback", isDirectory: true)
    }

    init() {
        // Remove anything left behind if the app was closed during playback.
        try? FileManager.default.removeItem(at: playbackDir)
    }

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

    /// Encrypts the video at `source` into the vault. The caller deletes `source`.
    func addVideo(from source: URL, filename: String) async throws {
        guard let key = masterKey else { throw StoreError.locked }

        let encThumb   = try CryptoEngine.encrypt(await makeVideoThumbnail(from: source), using: key)
        let fileKey    = CryptoEngine.generateKey()
        let encFileKey = try CryptoEngine.encrypt(fileKey.withUnsafeBytes { Data($0) }, using: key)

        let media = EncryptedMedia(
            id: UUID(), filename: filename, mediaType: .video,
            encryptedThumbnail: encThumb, encryptedFileKey: encFileKey,
            dateAdded: Date()
        )

        let fileURL = vaultDir.appendingPathComponent(media.id.uuidString + ".enc")
        do {
            try await ChunkedFile.encrypt(source, to: fileURL, using: fileKey)
            // The vault may have been locked while the video was encrypting.
            guard masterKey != nil else { throw StoreError.locked }
            mediaItems.append(media)
            try saveMediaIndex()
        } catch {
            mediaItems.removeAll { $0.id == media.id }
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
    }

    /// Decrypts a video to a protected temporary file for playback.
    /// The caller must pass it to `endPlayback(of:)` when done.
    func decryptVideo(for media: EncryptedMedia) async throws -> URL {
        guard let key = masterKey else { throw StoreError.locked }
        let fileKey = SymmetricKey(data: try CryptoEngine.decrypt(media.encryptedFileKey, using: key))
        let source  = vaultDir.appendingPathComponent(media.id.uuidString + ".enc")

        try FileManager.default.createDirectory(at: playbackDir, withIntermediateDirectories: true)
        let ext  = (media.filename as NSString).pathExtension
        let dest = playbackDir.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
        do {
            try await ChunkedFile.decrypt(source, to: dest, using: fileKey)
        } catch {
            endPlayback(of: dest)
            throw error
        }
        return dest
    }

    func endPlayback(of url: URL) {
        try? FileManager.default.removeItem(at: url)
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
        // Fill the square without stretching the picture.
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let thumb = renderer.image { _ in
            image.draw(in: CGRect(
                x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2,
                width: drawn.width, height: drawn.height
            ))
        }
        return thumb.jpegData(compressionQuality: 0.75) ?? data
    }

    /// First frame of the video as a thumbnail. Empty if no frame can be read.
    private func makeVideoThumbnail(from url: URL) async -> Data {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        guard let frame = try? await generator.image(at: .zero).image,
              let jpeg  = UIImage(cgImage: frame).jpegData(compressionQuality: 0.9)
        else { return Data() }
        return makeThumbnail(from: jpeg)
    }

    // MARK: Error

    enum StoreError: LocalizedError {
        case locked
        var errorDescription: String? { "Vault is locked." }
    }
}

// MARK: - Chunked File

/// Encrypts large files piece by piece.
///
/// File format: repeated [4 byte length, big endian] [CryptoEngine blob].
/// Each decrypted blob is [8 byte chunk number] [1 byte: 1 if last] [data], so
/// missing, reordered or cut off chunks are detected.
enum ChunkedFile {

    private static let chunkSize  = 4 * 1024 * 1024
    private static let headerSize = 9

    static func encrypt(_ source: URL, to dest: URL, using key: SymmetricKey) async throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try createProtectedFile(at: dest)
        defer { try? output.close() }

        var index: UInt64 = 0
        var chunk = try input.read(upToCount: chunkSize) ?? Data()
        while true {
            let next   = try input.read(upToCount: chunkSize) ?? Data()
            let header = bigEndianBytes(index) + Data([next.isEmpty ? 1 : 0])
            let blob   = try CryptoEngine.encrypt(header + chunk, using: key)
            try output.write(contentsOf: bigEndianBytes(UInt32(blob.count)) + blob)
            if next.isEmpty { return }

            chunk  = next
            index += 1
            try Task.checkCancellation()
            await Task.yield()   // keep the screen responsive
        }
    }

    static func decrypt(_ source: URL, to dest: URL, using key: SymmetricKey) async throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try createProtectedFile(at: dest)
        defer { try? output.close() }

        var index: UInt64 = 0
        while true {
            let length = Int(try readExactly(4, from: input).reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            guard length <= chunkSize + 1024 else { throw CryptoError.decryptionFailed }
            let plain  = try CryptoEngine.decrypt(try readExactly(length, from: input), using: key)
            guard plain.count >= headerSize, plain.prefix(8) == bigEndianBytes(index) else {
                throw CryptoError.decryptionFailed
            }
            try output.write(contentsOf: plain.dropFirst(headerSize))
            if plain[plain.startIndex + 8] == 1 { return }

            index += 1
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    private static func createProtectedFile(at url: URL) throws -> FileHandle {
        try Data().write(to: url, options: .completeFileProtection)
        return try FileHandle(forWritingTo: url)
    }

    private static func readExactly(_ count: Int, from handle: FileHandle) throws -> Data {
        guard let data = try handle.read(upToCount: count), data.count == count else {
            throw CryptoError.decryptionFailed
        }
        return data
    }

    private static func bigEndianBytes<T: FixedWidthInteger>(_ value: T) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }
}
