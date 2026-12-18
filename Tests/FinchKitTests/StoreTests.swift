//
//  StoreTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import SwiftData
import Testing
@testable import FinchKit

struct StoreTests {

    // MARK: - Functions

    @Test func createOfflineItemWithoutStoredAlbumThrows() async throws {
        let store = Store(inMemory: true)

        await #expect(throws: Store.StoreError.albumNotFound) {
            try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: 10), filename: "1.flac")
        }

        #expect(try await store.isAvailableOffline(Item.fixture(id: 1, albumId: 10)) == false)
    }

    @Test func createOfflineItemWithoutAlbumIsStored() async throws {
        let store = Store(inMemory: true)

        let item = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: nil), filename: "1.flac")

        #expect(item.offlineFilename == "1.flac")
        #expect(try await store.getOfflineSingletons().map(\.id) == [1])
    }

    @Test func deleteOfflineAlbumReturnsFilenamesOfItems() async throws {
        let store = Store(inMemory: true)
        let album = Album.fixture(id: 10)
        try await store.createOfflineAlbum(for: album)
        _ = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: 10), filename: "1.flac")
        _ = try await store.createOfflineItem(for: Item.fixture(id: 2, albumId: 10), filename: "2.mp3")

        let filenames = try await store.deleteOfflineAlbum(for: album)

        #expect(Set(filenames) == ["1.flac", "2.mp3"])
        #expect(try await store.isAvailableOffline(album) == false)
        #expect(try await store.items(for: album).isEmpty)
    }

    @Test func deleteLastOfflineItemDeletesAlbum() async throws {
        let store = Store(inMemory: true)
        let album = Album.fixture(id: 10)
        try await store.createOfflineAlbum(for: album)
        let item = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: 10), filename: "1.flac")

        let filename = try await store.deleteOfflineItem(for: item)

        #expect(filename == "1.flac")
        #expect(try await store.isAvailableOffline(album) == false)
    }

    @Test func deleteLastOfflineItemKeepsAlbumWhenRequested() async throws {
        let store = Store(inMemory: true)
        let album = Album.fixture(id: 10)
        try await store.createOfflineAlbum(for: album)
        let item = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: 10), filename: "1.flac")

        try await store.deleteOfflineItem(for: item, keepsEmptyAlbum: true)

        #expect(try await store.isAvailableOffline(item) == false)
        #expect(try await store.isAvailableOffline(album) == true)
    }

    @Test func deleteOfflineItemThatIsNotStoredReturnsNil() async throws {
        let store = Store(inMemory: true)

        #expect(try await store.deleteOfflineItem(for: Item.fixture(id: 1, albumId: nil)) == nil)
    }

    @Test func deleteOfflineAlbumIfEmptyOnlyDeletesEmptyAlbum() async throws {
        let store = Store(inMemory: true)
        let emptyAlbum = Album.fixture(id: 10)
        let album = Album.fixture(id: 11)
        try await store.createOfflineAlbum(for: emptyAlbum)
        try await store.createOfflineAlbum(for: album)
        _ = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: 11), filename: "1.flac")

        try await store.deleteOfflineAlbumIfEmpty(emptyAlbum)
        try await store.deleteOfflineAlbumIfEmpty(album)

        #expect(try await store.isAvailableOffline(emptyAlbum) == false)
        #expect(try await store.isAvailableOffline(album) == true)
    }



    @Test func updateOfflineItemUpdatesStoredItem() async throws {
        let store = Store(inMemory: true)
        _ = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: nil), filename: "1.flac")

        let updated = try #require(try await store.updateOfflineItem(from: Item.fixture(id: 1, albumId: nil, title: "New title", artist: "New artist", entryId: 7)))

        #expect(updated.title == "New title")
        #expect(updated.artist == "New artist")
        #expect(updated.entryId == 7)
        #expect(updated.offlineFilename == "1.flac")
        #expect(try await store.getOfflineSingletons().first?.title == "New title")
    }

    @Test func updateOfflineItemThatIsNotStoredReturnsNil() async throws {
        let store = Store(inMemory: true)

        #expect(try await store.updateOfflineItem(from: Item.fixture(id: 1, albumId: nil)) == nil)
    }

    @Test func updateOfflineAlbumUpdatesStoredAlbum() async throws {
        let store = Store(inMemory: true)
        try await store.createOfflineAlbum(for: Album.fixture(id: 10, filter: .compilation))

        let updated = try #require(try await store.updateOfflineAlbum(from: Album.fixture(id: 10, title: "New title", artist: "New artist", type: "ep", artworkPath: "/cover.jpg")))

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

        #expect(try await store.updateOfflineAlbum(from: Album.fixture(id: 10)) == nil)
    }

    @Test func cleanUpRemovesUnusableRecordsAndKeepsTheRest() async throws {
        let store = Store(inMemory: true)

        // A complete album and a single, both with files.
        let album = Album.fixture(id: 10)
        try await store.createOfflineAlbum(for: album)
        _ = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: 10), filename: "1.flac")
        _ = try await store.createOfflineItem(for: Item.fixture(id: 2, albumId: nil), filename: "2.flac")

        // A single whose file is missing.
        _ = try await store.createOfflineItem(for: Item.fixture(id: 3, albumId: nil), filename: "3.flac")

        // An album whose only track's file is missing, so it ends up empty.
        let albumWithoutFiles = Album.fixture(id: 11)
        try await store.createOfflineAlbum(for: albumWithoutFiles)
        _ = try await store.createOfflineItem(for: Item.fixture(id: 4, albumId: 11), filename: "4.flac")

        // An empty album.
        let emptyAlbum = Album.fixture(id: 12)
        try await store.createOfflineAlbum(for: emptyAlbum)

        // A track whose album is gone (can't be created through the store anymore).
        let context = ModelContext(await store.container)
        context.insert(OfflineItem(Item.fixture(id: 5, albumId: 13), filename: "5.flac", album: nil))
        try context.save()

        let usedFilenames = try await store.cleanUp(keepingFilenames: ["1.flac", "2.flac", "5.flac", "stray.flac"])

        #expect(usedFilenames == ["1.flac", "2.flac"])
        #expect(try await store.isAvailableOffline(album))
        #expect(try await store.getOfflineSingletons().map(\.id) == [2])
        #expect(try await store.isAvailableOffline(albumWithoutFiles) == false)
        #expect(try await store.isAvailableOffline(emptyAlbum) == false)
        #expect(try await store.isAvailableOffline(Item.fixture(id: 5, albumId: 13)) == false)
    }

    @Test func deleteAllDownloadsRemovesItemsAndAlbumsButKeepsPlaylists() async throws {
        let store = Store(inMemory: true)
        try await store.createOfflineAlbum(for: .fixture(id: 10))
        _ = try await store.createOfflineItem(for: .fixture(id: 1, albumId: 10), filename: "1.flac")
        _ = try await store.createOfflineItem(for: .fixture(id: 2, albumId: nil), filename: "2.mp3")
        try await store.savePlaylist(.fixture(id: 5), entries: [.fixture(id: 50, index: 0, itemId: 1)])

        let filenames = try await store.deleteAllDownloads()

        #expect(Set(filenames) == ["1.flac", "2.mp3"])
        #expect(try await store.offlineAlbumIds().isEmpty)
        #expect(try await store.getOfflineSingletons().isEmpty)
        #expect(try await store.isAvailableOffline(Item.fixture(id: 1, albumId: 10)) == false)
        #expect(try await store.offlinePlaylist(for: 5) != nil)
    }
}
