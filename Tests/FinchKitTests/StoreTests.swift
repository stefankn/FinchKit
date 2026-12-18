//
//  StoreTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

struct StoreTests {

    // MARK: - Functions

    @Test func createOfflineItemWithoutStoredAlbumThrows() async throws {
        let store = Store(inMemory: true)

        await #expect(throws: Store.StoreError.albumNotFound) {
            try await store.createOfflineItem(for: makeItem(id: 1, albumId: 10), filename: "1.flac")
        }

        #expect(try await store.isAvailableOffline(makeItem(id: 1, albumId: 10)) == false)
    }

    @Test func createOfflineItemWithoutAlbumIsStored() async throws {
        let store = Store(inMemory: true)

        let item = try await store.createOfflineItem(for: makeItem(id: 1, albumId: nil), filename: "1.flac")

        #expect(item.offlineFilename == "1.flac")
        #expect(try await store.getOfflineSingletons().map(\.id) == [1])
    }

    @Test func deleteOfflineAlbumReturnsFilenamesOfItems() async throws {
        let store = Store(inMemory: true)
        let album = makeAlbum(id: 10)
        try await store.createOfflineAlbum(for: album)
        _ = try await store.createOfflineItem(for: makeItem(id: 1, albumId: 10), filename: "1.flac")
        _ = try await store.createOfflineItem(for: makeItem(id: 2, albumId: 10), filename: "2.mp3")

        let filenames = try await store.deleteOfflineAlbum(for: album)

        #expect(Set(filenames) == ["1.flac", "2.mp3"])
        #expect(try await store.isAvailableOffline(album) == false)
        #expect(try await store.items(for: album).isEmpty)
    }

    @Test func deleteLastOfflineItemDeletesAlbum() async throws {
        let store = Store(inMemory: true)
        let album = makeAlbum(id: 10)
        try await store.createOfflineAlbum(for: album)
        let item = try await store.createOfflineItem(for: makeItem(id: 1, albumId: 10), filename: "1.flac")

        let filename = try await store.deleteOfflineItem(for: item)

        #expect(filename == "1.flac")
        #expect(try await store.isAvailableOffline(album) == false)
    }

    @Test func deleteLastOfflineItemKeepsAlbumWhenRequested() async throws {
        let store = Store(inMemory: true)
        let album = makeAlbum(id: 10)
        try await store.createOfflineAlbum(for: album)
        let item = try await store.createOfflineItem(for: makeItem(id: 1, albumId: 10), filename: "1.flac")

        try await store.deleteOfflineItem(for: item, keepsEmptyAlbum: true)

        #expect(try await store.isAvailableOffline(item) == false)
        #expect(try await store.isAvailableOffline(album) == true)
    }

    @Test func deleteOfflineItemThatIsNotStoredReturnsNil() async throws {
        let store = Store(inMemory: true)

        #expect(try await store.deleteOfflineItem(for: makeItem(id: 1, albumId: nil)) == nil)
    }

    @Test func deleteOfflineAlbumIfEmptyOnlyDeletesEmptyAlbum() async throws {
        let store = Store(inMemory: true)
        let emptyAlbum = makeAlbum(id: 10)
        let album = makeAlbum(id: 11)
        try await store.createOfflineAlbum(for: emptyAlbum)
        try await store.createOfflineAlbum(for: album)
        _ = try await store.createOfflineItem(for: makeItem(id: 1, albumId: 11), filename: "1.flac")

        try await store.deleteOfflineAlbumIfEmpty(emptyAlbum)
        try await store.deleteOfflineAlbumIfEmpty(album)

        #expect(try await store.isAvailableOffline(emptyAlbum) == false)
        #expect(try await store.isAvailableOffline(album) == true)
    }



    @Test func updateOfflineItemUpdatesStoredItem() async throws {
        let store = Store(inMemory: true)
        _ = try await store.createOfflineItem(for: makeItem(id: 1, albumId: nil), filename: "1.flac")

        let updated = try #require(try await store.updateOfflineItem(from: makeItem(id: 1, albumId: nil, title: "New title", artist: "New artist", entryId: 7)))

        #expect(updated.title == "New title")
        #expect(updated.artist == "New artist")
        #expect(updated.entryId == 7)
        #expect(updated.offlineFilename == "1.flac")
        #expect(try await store.getOfflineSingletons().first?.title == "New title")
    }

    @Test func updateOfflineItemThatIsNotStoredReturnsNil() async throws {
        let store = Store(inMemory: true)

        #expect(try await store.updateOfflineItem(from: makeItem(id: 1, albumId: nil)) == nil)
    }

    @Test func updateOfflineAlbumUpdatesStoredAlbum() async throws {
        let store = Store(inMemory: true)
        try await store.createOfflineAlbum(for: makeAlbum(id: 10, filter: .compilation))

        let updated = try #require(try await store.updateOfflineAlbum(from: makeAlbum(id: 10, title: "New title", artist: "New artist", type: "ep", artworkPath: "/cover.jpg")))

        #expect(updated.title == "New title")
        #expect(updated.artist == "New artist")
        #expect(updated.type == "ep")
        #expect(updated.artworkPath == "/cover.jpg")
        #expect(updated.filter == .compilation)
        #expect(updated.isOfflineAvailable)
        #expect(try await store.getOfflineAlbums(filter: .compilation).first?.title == "New title")
    }

    @Test func updateOfflineAlbumThatIsNotStoredReturnsNil() async throws {
        let store = Store(inMemory: true)

        #expect(try await store.updateOfflineAlbum(from: makeAlbum(id: 10)) == nil)
    }



    // MARK: - Private Functions

    private func makeAlbum(id: Int, filter: AlbumFilter = .album, title: String? = nil, artist: String = "Artist", type: String = "album", artworkPath: String? = nil) -> Album {
        Album(
            id: id,
            title: title ?? "Album \(id)",
            artist: artist,
            filter: filter,
            type: type,
            genre: nil,
            style: nil,
            year: 2026,
            discCount: 1,
            label: nil,
            isArtworkAvailable: false,
            artworkPath: artworkPath,
            addedAt: Date(),
            media: nil,
            catalogNumber: nil,
            barcode: nil,
            asin: nil,
            discogsAlbumId: nil,
            discogsArtistId: nil,
            discogsLabelId: nil,
            isOfflineAvailable: false
        )
    }

    private func makeItem(id: Int, albumId: Int?, title: String? = nil, artist: String = "Artist", entryId: Int? = nil) -> Item {
        Item(
            id: id,
            entryId: entryId,
            track: id,
            disc: 1,
            title: title ?? "Track \(id)",
            artist: artist,
            duration: .seconds(180),
            format: "FLAC",
            bitrate: 1000,
            sampleRate: 44100,
            genre: nil,
            lyricist: nil,
            composer: nil,
            comments: nil,
            musicBrainzId: nil,
            albumId: albumId,
            offlineFilename: nil
        )
    }
}
