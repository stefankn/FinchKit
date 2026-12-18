//
//  OfflineArtwork.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

/// The stored covers (thumbnails) of downloaded albums, one file per album, so they show in offline mode.
///
/// They're in their own folder, as the launch clean up removes every file in the offline items folder
/// that the store doesn't know.
public struct OfflineArtwork: Sendable {

    // MARK: - Properties

    /// The covers in Application Support, or `nil` when it isn't available.
    public static var `default`: OfflineArtwork? {
        URL.offlineArtworkPath.map(OfflineArtwork.init)
    }

    let directory: URL



    // MARK: - Construction

    init(directory: URL) {
        self.directory = directory
    }



    // MARK: - Functions

    /// The URL of the album's stored cover, or `nil` when it isn't stored.
    func url(for albumId: Album.ID) -> URL? {
        let url = fileURL(for: albumId)

        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    func contains(_ albumId: Album.ID) -> Bool {
        url(for: albumId) != nil
    }

    /// Stores the cover, replacing a previous one. The folder is excluded from backups.
    func save(_ data: Data, for albumId: Album.ID) throws {
        try OfflineStorage.prepareDirectory(at: directory)

        // Written to a temporary file and moved, so a cover is never half written.
        try data.write(to: fileURL(for: albumId), options: .atomic)
    }

    /// Downloads the cover from `url` and stores it.
    func download(from url: URL, for albumId: Album.ID) async throws {
        let (data, response) = try await URLSession.shared.data(from: url)
        try response.validate()

        guard !data.isEmpty else { throw URLError(.zeroByteResource) }

        try save(data, for: albumId)
    }

    func remove(for albumIds: [Album.ID]) {
        for albumId in albumIds {
            try? FileManager.default.removeItem(at: fileURL(for: albumId))
        }
    }

    /// Removes the covers of albums that aren't in `albumIds` (the stored albums), and unknown files.
    func cleanUp(keeping albumIds: Set<Album.ID>) {
        guard let filenames = try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)) else { return }

        for filename in filenames {
            let albumId = Album.ID((filename as NSString).deletingPathExtension)

            if albumId.map({ !albumIds.contains($0) || filename != fileURL(for: $0).lastPathComponent }) ?? true {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(filename))
            }
        }
    }



    // MARK: - Private Functions

    private func fileURL(for albumId: Album.ID) -> URL {
        directory.appendingPathComponent("\(albumId).jpg")
    }
}
