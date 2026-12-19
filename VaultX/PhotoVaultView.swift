//
//  PhotoVaultView.swift
//  VaultX
//
//  Encrypted photo / video vault section.
//  Uses PhotosUI picker → encrypts immediately on import.
//  Videos pass through a protected temporary file on import and playback,
//  which is deleted straight afterwards.
//

import SwiftUI
import PhotosUI
import AVKit
import UniformTypeIdentifiers

// MARK: - Photo Vault View

struct PhotoVaultView: View {
    @EnvironmentObject private var store: VaultStore

    @State private var pickerItems:      [PhotosPickerItem] = []
    @State private var isImporting      = false
    @State private var importError:      String?
    @State private var importProgress   = 0
    @State private var importTotal      = 0
    @State private var fullscreenMedia:  FullscreenItem?

    private let columns = [
        GridItem(.flexible(), spacing: 3),
        GridItem(.flexible(), spacing: 3),
        GridItem(.flexible(), spacing: 3)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {

            // Section header
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PHOTO & VIDEO VAULT")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.white.opacity(0.4))
                        .tracking(1.2)
                    Text("\(store.mediaItems.count) encrypted \(store.mediaItems.count == 1 ? "item" : "items")")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.vxPurple)
                }

                Spacer()

                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: 20,
                    matching: .any(of: [.images, .videos])
                ) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("Import")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        LinearGradient(
                            colors: [Color.vxPurple, Color(hex: "9B81FF")],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .cornerRadius(20)
                    .shadow(color: Color.vxPurple.opacity(0.5), radius: 8)
                }
            }
            .padding(.horizontal, 20)

            // Import progress
            if isImporting {
                HStack(spacing: 10) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.vxPurple)
                        .scaleEffect(0.8)
                    Text(importTotal > 0
                         ? "Encrypting \(importProgress) of \(importTotal)…"
                         : "Encrypting…")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.45))
                }
                .padding(.horizontal, 20)
                .transition(.opacity)
            }

            // Error
            if let err = importError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                    Text(err)
                        .font(.system(size: 12))
                }
                .foregroundColor(.vxRed)
                .padding(.horizontal, 20)
                .transition(.opacity)
            }

            // Grid or empty state
            if store.mediaItems.isEmpty && !isImporting {
                emptyState
            } else {
                LazyVGrid(columns: columns, spacing: 3) {
                    ForEach(store.mediaItems.reversed()) { media in
                        MediaThumbnailCell(media: media) {
                            fullscreenMedia = FullscreenItem(media: media)
                        }
                    }
                }
                .padding(.horizontal, 3)
            }
        }
        .onChange(of: pickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            importMedia(newItems)
        }
        .fullScreenCover(item: $fullscreenMedia) { item in
            FullscreenMediaView(media: item.media, store: store)
        }
        .animation(.easeInOut(duration: 0.2), value: isImporting)
        .animation(.easeInOut(duration: 0.2), value: importError)
    }

    // MARK: Empty State

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.vxPurple.opacity(0.08))
                    .frame(width: 80, height: 80)
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 30))
                    .foregroundColor(.vxPurple.opacity(0.5))
            }
            VStack(spacing: 6) {
                Text("No encrypted media")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.3))
                Text("Import photos and videos to encrypt and\nstore them securely in your vault.")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.2))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }

    // MARK: Import

    private func importMedia(_ items: [PhotosPickerItem]) {
        isImporting   = true
        importError   = nil
        importProgress = 0
        importTotal   = items.count
        pickerItems   = []

        Task {
            var encryptedCount = 0
            var lastError: String?

            for item in items {
                do {
                    let name = (item.itemIdentifier ?? UUID().uuidString)
                    if item.isVideo {
                        guard let video = try await item.loadTransferable(type: PickedVideo.self) else {
                            lastError = "Could not load one or more videos."
                            continue
                        }
                        defer { try? FileManager.default.removeItem(at: video.url) }
                        try await store.addVideo(from: video.url, filename: name + "." + video.url.pathExtension)
                    } else {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            lastError = "Could not load one or more photos."
                            continue
                        }
                        try store.addPhoto(data, filename: name + ".jpg")
                    }
                    encryptedCount += 1
                    importProgress  = encryptedCount
                } catch {
                    lastError = error.localizedDescription
                }
            }

            isImporting = false
            if let err = lastError {
                importError = err
                // Clear error after 4 seconds
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { importError = nil }
            }
        }
    }
}

// MARK: - Picked Video

private extension PhotosPickerItem {
    var isVideo: Bool {
        supportedContentTypes.contains { $0.conforms(to: .movie) }
            && !supportedContentTypes.contains { $0.conforms(to: .image) }
    }
}

/// A video copied out of the photo library. The importer deletes the copy.
private nonisolated struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                                  ofItemAtPath: copy.path)
            return PickedVideo(url: copy)
        }
    }
}

// MARK: - Thumbnail Cell

struct MediaThumbnailCell: View {
    let media: EncryptedMedia
    let onTap: () -> Void

    @EnvironmentObject private var store: VaultStore
    @State private var thumbnail: UIImage?

    var body: some View {
        ZStack {
            Color.vxCard

            if let img = thumbnail {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .clipped()
            } else {
                Image(systemName: media.mediaType.icon)
                    .font(.system(size: 22))
                    .foregroundColor(.white.opacity(0.18))
            }

            if media.mediaType == .video && thumbnail != nil {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white, Color.black.opacity(0.45))
            }

            // Lock badge (bottom-right)
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.vxAccent)
                        .padding(4)
                        .background(Color.black.opacity(0.5))
                        .cornerRadius(5)
                        .padding(5)
                }
            }
        }
        .frame(height: 116)
        .clipped()
        .cornerRadius(6)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onAppear(perform: loadThumbnail)
    }

    private func loadThumbnail() {
        guard thumbnail == nil else { return }
        Task {
            if let data = store.decryptThumbnail(for: media),
               let img  = UIImage(data: data) {
                await MainActor.run { thumbnail = img }
            }
        }
    }
}

// MARK: - Fullscreen

private struct FullscreenItem: Identifiable {
    let id = UUID()
    let media: EncryptedMedia
}

struct FullscreenMediaView: View {
    let media: EncryptedMedia
    let store: VaultStore

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var videoURL: URL?
    @State private var isLoading = true
    @State private var error: String?
    @State private var scale: CGFloat = 1.0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if isLoading {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.vxPurple)
                    .scaleEffect(1.4)
            } else if let player {
                VideoPlayer(player: player)
                    .padding(.vertical, 60)   // clear of the close button and badge
            } else if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { scale = max(1.0, $0) }
                            .onEnded   { _ in withAnimation(.spring()) { scale = 1.0 } }
                    )
            } else if let err = error {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.lock.fill")
                        .font(.system(size: 36))
                        .foregroundColor(.vxRed)
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                }
                .padding(32)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button(action: { dismiss() }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.85), Color.black.opacity(0.45))
                    .padding(16)
            }
        }
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11))
                Text(media.mediaType == .video
                     ? "Decrypted only while open · AES-256"
                     : "Decrypted in memory · AES-256")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(.vxAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.55))
            .cornerRadius(20)
            .padding(16)
        }
        .task { await loadMedia() }
        .onDisappear {
            player?.pause()
            player = nil
            if let videoURL { store.endPlayback(of: videoURL) }
        }
    }

    private func loadMedia() async {
        do {
            if media.mediaType == .video {
                let url = try await store.decryptVideo(for: media)
                guard !Task.isCancelled else { return store.endPlayback(of: url) }
                videoURL  = url
                player    = AVPlayer(url: url)
                isLoading = false
                player?.play()
                return
            }

            let data = try store.decryptMediaData(for: media)
            if let img = UIImage(data: data) {
                await MainActor.run {
                    image     = img
                    isLoading = false
                }
            } else {
                throw VaultStore.StoreError.locked
            }
        } catch {
            await MainActor.run {
                self.error = error.localizedDescription
                isLoading  = false
            }
        }
    }
}
