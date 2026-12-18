//
//  OfflinePlaylistsTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

/// Playlists are stored while online, and shown in offline mode with only their downloaded tracks.
struct OfflinePlaylistsTests {

    // MARK: - Functions

    @Test func savedPlaylistIsReadBack() async throws {
        let store = Store(inMemory: true)
        let playlist = Playlist.fixture(id: 1, name: "Road trip")

        try await store.savePlaylist(playlist)

        #expect(try await store.offlinePlaylist(for: 1) == playlist)
        #expect(try await store.offlinePlaylist(for: 2) == nil)
    }

    @Test func savingPlaylistsUpdatesDetailsAndRemovesPlaylistsTheServerNoLongerHas() async throws {
        let store = Store(inMemory: true)
        try await store.savePlaylists([.fixture(id: 1, name: "Old name"), .fixture(id: 2, name: "Removed")])

        try await store.savePlaylists([.fixture(id: 1, name: "New name"), .fixture(id: 3, name: "New")])

        #expect(try await store.offlinePlaylist(for: 1)?.name == "New name")
        #expect(try await store.offlinePlaylist(for: 2) == nil)
        #expect(try await store.offlinePlaylist(for: 3)?.name == "New")
    }

    @Test func savingPlaylistsKeepsStoredEntries() async throws {
        let store = Store(inMemory: true)
        let playlist = Playlist.fixture(id: 1)
        try await storeSingle(id: 10, in: store)
        try await store.savePlaylist(playlist, entries: [.fixture(id: 100, index: 0, itemId: 10)])

        try await store.savePlaylists([playlist])

        #expect(try await store.offlineEntries(for: playlist).map(\.id) == [100])
    }

    @Test func offlineEntriesAreTheDownloadedTracksInPlaylistOrder() async throws {
        let store = Store(inMemory: true)
        let playlist = Playlist.fixture(id: 1)
        try await storeSingle(id: 10, in: store)
        try await storeSingle(id: 12, in: store)

        try await store.savePlaylist(playlist, entries: [
            .fixture(id: 102, index: 2, itemId: 12),
            .fixture(id: 100, index: 0, itemId: 10),
            .fixture(id: 101, index: 1, itemId: 11) // not downloaded
        ])

        let entries = try await store.offlineEntries(for: playlist)

        #expect(entries.map(\.id) == [100, 102])
        #expect(entries.map(\.item.id) == [10, 12])
        #expect(entries.map(\.item.entryId) == [100, 102])
        #expect(entries.allSatisfy{ $0.item.isOfflineAvailable })
    }

    @Test func addingAndRemovingEntriesUpdatesStoredEntries() async throws {
        let store = Store(inMemory: true)
        let playlist = Playlist.fixture(id: 1)
        try await storeSingle(id: 10, in: store)
        try await storeSingle(id: 11, in: store)
        try await store.savePlaylist(playlist, entries: [.fixture(id: 100, index: 0, itemId: 10)])

        try await store.addEntries([.fixture(id: 101, index: 1, itemId: 11)], to: playlist)
        #expect(try await store.offlineEntries(for: playlist).map(\.id) == [100, 101])

        try await store.removeEntry(.fixture(id: 100, index: 0, itemId: 10), from: playlist)
        #expect(try await store.offlineEntries(for: playlist).map(\.id) == [101])
    }

    @Test func addingEntriesToPlaylistWithUnknownEntriesKeepsThemUnknown() async throws {
        let store = Store(inMemory: true)
        let playlist = Playlist.fixture(id: 1)
        try await storeSingle(id: 11, in: store)
        try await store.savePlaylist(playlist)

        // Only the added entry would be known: wait until the playlist is loaded in full instead.
        try await store.addEntries([.fixture(id: 101, index: 5, itemId: 11)], to: playlist)

        #expect(try await store.offlineEntries(for: playlist).isEmpty)
    }

    @Test func offlinePlaylistsAreThoseWithDownloadedTracksSortedByName() async throws {
        let store = Store(inMemory: true)
        try await storeSingle(id: 10, in: store)
        try await store.savePlaylist(.fixture(id: 1, name: "zebra"), entries: [.fixture(id: 100, index: 0, itemId: 10)])
        try await store.savePlaylist(.fixture(id: 2, name: "Apple"), entries: [.fixture(id: 101, index: 0, itemId: 10)])
        try await store.savePlaylist(.fixture(id: 3, name: "Nothing downloaded"), entries: [.fixture(id: 102, index: 0, itemId: 11)])
        try await store.savePlaylist(.fixture(id: 4, name: "Entries unknown"))

        #expect(try await store.offlinePlaylists().map(\.id) == [2, 1])
    }

    @Test func deletedPlaylistIsRemoved() async throws {
        let store = Store(inMemory: true)
        let playlist = Playlist.fixture(id: 1)
        try await store.savePlaylist(playlist)

        try await store.deletePlaylist(playlist)

        #expect(try await store.offlinePlaylist(for: 1) == nil)
    }



    // MARK: - Private Functions

    private func storeSingle(id: Int, in store: Store) async throws {
        _ = try await store.createOfflineItem(for: .fixture(id: id, albumId: nil), filename: "\(id).flac")
    }
}



/// `FinchClient` in offline mode answers from the store only (it has no server URL in these tests).
extension OfflineModeTests {

    @Suite struct OfflineFinchClientTests {

        // MARK: - Functions

        @Test func playlistsAndEntriesComeFromTheStore() async throws {
            try await withOfflineMode { client, store in
                let playlist = Playlist.fixture(id: 1)
                _ = try await store.createOfflineItem(for: .fixture(id: 10, albumId: nil), filename: "10.flac")
                try await store.savePlaylist(playlist, entries: [.fixture(id: 100, index: 0, itemId: 10), .fixture(id: 101, index: 1, itemId: 11)])

                #expect(try await client.getPlaylists() == [playlist])
                #expect(try await client.getPlaylist(for: 1) == playlist)
                #expect(try await client.getEntries(for: playlist).map(\.item.id) == [10])
            }
        }

        @Test func unknownPlaylistAndAlbumAreUnavailable() async throws {
            try await withOfflineMode { client, _ in
                await #expect(throws: APIError.self) { try await client.getPlaylist(for: 1) }
                await #expect(throws: APIError.self) { try await client.getAlbum(for: 1) }
            }
        }

        @Test func downloadedAlbumComesFromTheStore() async throws {
            try await withOfflineMode { client, store in
                try await store.createOfflineAlbum(for: .fixture(id: 5, title: "Downloaded"))

                #expect(try await client.getAlbum(for: 5).title == "Downloaded")
            }
        }

        @Test func changingPlaylistsIsUnavailable() async throws {
            try await withOfflineMode { client, _ in
                let playlist = Playlist.fixture(id: 1)

                await #expect(throws: APIError.self) { try await client.createPlaylist(name: "New", description: nil, items: nil) }
                await #expect(throws: APIError.self) { try await client.add([.fixture(id: 10, albumId: nil)], to: playlist) }
                await #expect(throws: APIError.self) { try await client.delete(playlist) }
            }
        }

        @Test func nextPageIsTheSamePager() async throws {
            try await withOfflineMode { (client: FinchClient, _: Store) async throws in
                let pager: Pager<Item, SingletonFilter> = [.fixture(id: 1, albumId: nil)]

                #expect(try await client.getNextPage(pager).items.map(\.id) == [1])
            }
        }



        // MARK: - Private Functions

        private func withOfflineMode(_ body: (FinchClient, Store) async throws -> Void) async throws {
            let wasEnabled = UserDefaults.standard.bool(for: .isOfflineModeEnabled)
            UserDefaults.standard.set(true, for: .isOfflineModeEnabled)
            defer { UserDefaults.standard.set(wasEnabled, for: .isOfflineModeEnabled) }

            let store = Store(inMemory: true)
            try await body(FinchClient(store: store), store)
        }
    }
}



extension Playlist {

    // MARK: - Functions

    static func fixture(id: Int, name: String? = nil) -> Playlist {
        Playlist(
            id: id,
            name: name ?? "Playlist \(id)",
            description: nil,
            isArtworkAvailable: false,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }
}

extension PlaylistEntry {

    // MARK: - Functions

    static func fixture(id: Int, index: Int, itemId: Int) -> PlaylistEntry {
        PlaylistEntry(id: id, index: index, createdAt: Date(timeIntervalSince1970: 1_700_000_000), item: .fixture(id: itemId, albumId: nil, entryId: id))
    }
}
