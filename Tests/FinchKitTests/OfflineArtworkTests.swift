//
//  OfflineArtworkTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

struct OfflineArtworkTests {

    // MARK: - Private Properties

    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OfflineArtworkTests-\(UUID().uuidString)")

    private var artwork: OfflineArtwork {
        OfflineArtwork(directory: directory.appendingPathComponent("OfflineArtwork"))
    }



    // MARK: - Functions

    @Test func savedCoverHasAFileURL() throws {
        defer { cleanUp() }

        #expect(artwork.url(for: 1) == nil)

        try artwork.save(Data("cover".utf8), for: 1)

        let url = try #require(artwork.url(for: 1))
        #expect(url.isFileURL)
        #expect(try Data(contentsOf: url) == Data("cover".utf8))
        #expect(artwork.contains(1))
        #expect(!artwork.contains(2))
    }

    @Test func savingReplacesTheCover() throws {
        defer { cleanUp() }
        try artwork.save(Data("old".utf8), for: 1)

        try artwork.save(Data("new".utf8), for: 1)

        #expect(try Data(contentsOf: try #require(artwork.url(for: 1))) == Data("new".utf8))
    }

    @Test func folderIsExcludedFromBackups() throws {
        defer { cleanUp() }
        try artwork.save(Data("cover".utf8), for: 1)

        #expect(try artwork.directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func removedCoverIsGone() throws {
        defer { cleanUp() }
        try artwork.save(Data("cover".utf8), for: 1)
        try artwork.save(Data("cover".utf8), for: 2)

        artwork.remove(for: [1, 3])

        #expect(!artwork.contains(1))
        #expect(artwork.contains(2))
    }

    @Test func cleanUpRemovesCoversOfAlbumsThatArentStoredAndUnknownFiles() throws {
        defer { cleanUp() }
        try artwork.save(Data("cover".utf8), for: 1)
        try artwork.save(Data("cover".utf8), for: 2)
        try Data("other".utf8).write(to: artwork.directory.appendingPathComponent("notes.txt"))

        artwork.cleanUp(keeping: [1])

        #expect(artwork.contains(1))
        #expect(!artwork.contains(2))
        #expect(try FileManager.default.contentsOfDirectory(atPath: artwork.directory.path(percentEncoded: false)) == ["1.jpg"])
    }

    @Test func refreshReportsAlbumsWhoseCoverChanged() async throws {
        let store = Store(inMemory: true)
        try await store.createOfflineAlbum(for: .fixture(id: 1, artworkPath: "cover.jpg"))
        try await store.createOfflineAlbum(for: .fixture(id: 2, artworkPath: "cover.jpg"))

        let changed = try await store.refresh(from: [
            Album.fixture(id: 1, artworkPath: "new-cover.jpg"),
            Album.fixture(id: 2, title: "Renamed", artworkPath: "cover.jpg")
        ])

        #expect(changed == [1])
        #expect(try await store.refresh(from: [Album.fixture(id: 1, artworkPath: "new-cover.jpg")]).isEmpty)
    }



    // MARK: - Private Functions

    private func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}



/// `FinchClient` serves stored covers in offline mode.
extension OfflineModeTests {

    @Suite struct OfflineArtworkClientTests {

        // MARK: - Private Properties

        private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OfflineArtworkClientTests-\(UUID().uuidString)")



        // MARK: - Functions

        @Test(arguments: [true, false])
        func storedCoverIsUsedOnlyInOfflineMode(isOfflineModeEnabled: Bool) async throws {
            defer { try? FileManager.default.removeItem(at: directory) }
            let artwork = OfflineArtwork(directory: directory)
            try artwork.save(Data("cover".utf8), for: 1)
            let client = FinchClient(store: Store(inMemory: true), offlineArtwork: artwork)
            let album = Album.fixture(id: 1).withArtwork()

            try await withOfflineMode(isOfflineModeEnabled) {
                let thumbnailURL = await client.artworkThumbnailURL(for: album)
                let artworkURL = await client.artworkURL(for: album)

                #expect((thumbnailURL?.isFileURL == true) == isOfflineModeEnabled)
                #expect((artworkURL?.isFileURL == true) == isOfflineModeEnabled)
            }
        }

        @Test func coverThatIsNotStoredIsNotAFileOffline() async throws {
            let client = FinchClient(store: Store(inMemory: true), offlineArtwork: OfflineArtwork(directory: directory))
            let album = Album.fixture(id: 1).withArtwork()

            try await withOfflineMode(true) {
                #expect(await client.artworkThumbnailURL(for: album)?.isFileURL != true)
            }
        }

        @Test func albumWithoutArtworkHasNoCoverOffline() async throws {
            defer { try? FileManager.default.removeItem(at: directory) }
            let artwork = OfflineArtwork(directory: directory)
            try artwork.save(Data("cover".utf8), for: 1)
            let client = FinchClient(store: Store(inMemory: true), offlineArtwork: artwork)

            try await withOfflineMode(true) {
                #expect(await client.artworkThumbnailURL(for: Album.fixture(id: 1)) == nil)
            }
        }



        // MARK: - Private Functions

        private func withOfflineMode(_ isEnabled: Bool, _ body: () async throws -> Void) async throws {
            let wasEnabled = UserDefaults.standard.bool(for: .isOfflineModeEnabled)
            UserDefaults.standard.set(isEnabled, for: .isOfflineModeEnabled)
            defer { UserDefaults.standard.set(wasEnabled, for: .isOfflineModeEnabled) }

            try await body()
        }
    }
}



private extension Album {

    // MARK: - Functions

    func withArtwork() -> Album {
        Album(
            id: id, title: title, artist: artist, filter: filter, type: type, genre: genre, style: style, year: year,
            discCount: discCount, label: label, isArtworkAvailable: true, artworkPath: artworkPath, addedAt: addedAt,
            media: media, catalogNumber: catalogNumber, barcode: barcode, asin: asin, discogsAlbumId: discogsAlbumId,
            discogsArtistId: discogsArtistId, discogsLabelId: discogsLabelId, isOfflineAvailable: isOfflineAvailable
        )
    }
}
