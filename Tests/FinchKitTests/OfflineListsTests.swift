//
//  OfflineListsTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import SwiftData
import Testing
@testable import FinchKit

/// Offline lists sort and filter the way the server does, and stored versions are refreshed from the server.
struct OfflineListsTests {

    // MARK: - Private Properties

    private let day: TimeInterval = 24 * 60 * 60



    // MARK: - Functions

    // MARK: Sorting

    @Test(arguments: [
        (Sorting(.title, .ascending), [2, 3, 1]),
        (Sorting(.title, .descending), [1, 3, 2]),
        (Sorting(.artist, .ascending), [3, 1, 2]),
        (Sorting(.artist, .descending), [2, 1, 3]),
        (Sorting(.added, .ascending), [1, 3, 2]),
        (Sorting(.added, .descending), [2, 3, 1])
    ])
    func offlineAlbumsAreSorted(sorting: Sorting, expectedIds: [Int]) async throws {
        let store = Store(inMemory: true)
        let now = Date()
        try await store.createOfflineAlbum(for: .fixture(id: 1, title: "Zebra", artist: "Moby", addedAt: now))
        try await store.createOfflineAlbum(for: .fixture(id: 2, title: "apple", artist: "Prince", addedAt: now + 2 * day))
        try await store.createOfflineAlbum(for: .fixture(id: 3, title: "Banana", artist: "Air", addedAt: now + day))

        #expect(try await store.getOfflineAlbums(filter: .album, sorting: sorting).map(\.id) == expectedIds)
    }

    @Test(arguments: [
        (Sorting(.title, .ascending), [2, 3, 1, 4]),
        (Sorting(.artist, .descending), [2, 1, 3, 4]),
        (Sorting(.added, .ascending), [1, 3, 2, 4]),
        (Sorting(.added, .descending), [2, 3, 1, 4])
    ])
    func offlineSinglesAreSortedWithUnknownDatesLast(sorting: Sorting, expectedIds: [Int]) async throws {
        let store = Store(inMemory: true)
        let now = Date()
        try await storeSingle(.fixture(id: 1, albumId: nil, title: "Zebra", artist: "Moby", addedAt: now), in: store)
        try await storeSingle(.fixture(id: 2, albumId: nil, title: "apple", artist: "Prince", addedAt: now + 2 * day), in: store)
        try await storeSingle(.fixture(id: 3, albumId: nil, title: "Banana", artist: "Air", addedAt: now + day), in: store)
        // Downloaded before the added date was stored. "Zz" keeps it last in the title and artist orders too.
        try await storeSingle(.fixture(id: 4, albumId: nil, title: "Zz", artist: "Aa"), in: store)

        #expect(try await store.getOfflineSingletons(sorting: sorting).map(\.id) == expectedIds)
    }

    @Test func equalValuesAreOrderedBySecondaryKeyThenId() async throws {
        let store = Store(inMemory: true)
        try await storeSingle(.fixture(id: 3, albumId: nil, title: "Same", artist: "B"), in: store)
        try await storeSingle(.fixture(id: 2, albumId: nil, title: "Same", artist: "A"), in: store)
        try await storeSingle(.fixture(id: 1, albumId: nil, title: "Same", artist: "A"), in: store)

        #expect(try await store.getOfflineSingletons(sorting: .title).map(\.id) == [1, 2, 3])
    }


    // MARK: Singles filter

    @Test(arguments: [
        (nil, [1, 2, 3, 4]),
        (SingletonFilter.djmix, [1, 2]),
        (SingletonFilter.uncategorized, [3])
    ])
    func offlineSinglesAreFiltered(filter: SingletonFilter?, expectedIds: [Int]) async throws {
        let store = Store(inMemory: true)
        try await storeSingle(.fixture(id: 1, albumId: nil, albumType: "dj-mix"), in: store)
        try await storeSingle(.fixture(id: 2, albumId: nil, albumType: "Live; DJ-Mix"), in: store)
        try await storeSingle(.fixture(id: 3, albumId: nil, albumType: ""), in: store)
        // Downloaded before the album type was stored: only in the unfiltered list.
        try await storeSingle(.fixture(id: 4, albumId: nil), in: store)

        let ids = try await store.getOfflineSingletons(filter: filter, sorting: Sorting(.added, .ascending)).map(\.id)

        #expect(Set(ids) == Set(expectedIds))
    }


    // MARK: Refreshing stored versions

    @Test func refreshCopiesServerDataIntoStoredItems() async throws {
        let store = Store(inMemory: true)
        try await storeSingle(.fixture(id: 1, albumId: nil, title: "Old title"), in: store)
        let addedAt = Date(timeIntervalSince1970: 1_700_000_000)

        try await store.refresh(from: [
            .fixture(id: 1, albumId: nil, title: "New title", albumType: "dj-mix", addedAt: addedAt),
            .fixture(id: 2, albumId: nil, title: "Not stored")
        ])

        let item = try #require(try await store.getOfflineSingletons().first)
        #expect(item.title == "New title")
        #expect(item.albumType == "dj-mix")
        #expect(item.addedAt == addedAt)
        #expect(item.offlineFilename == "1.flac")
        #expect(try await store.getOfflineSingletons().count == 1)
    }

    @Test func refreshFromOlderServerKeepsStoredAlbumTypeAndDate() async throws {
        let store = Store(inMemory: true)
        let addedAt = Date(timeIntervalSince1970: 1_700_000_000)
        try await storeSingle(.fixture(id: 1, albumId: nil, albumType: "dj-mix", addedAt: addedAt), in: store)

        try await store.refresh(from: [.fixture(id: 1, albumId: nil)])

        let item = try #require(try await store.getOfflineSingletons().first)
        #expect(item.albumType == "dj-mix")
        #expect(item.addedAt == addedAt)
    }

    @Test func refreshCopiesServerDataIntoStoredAlbums() async throws {
        let store = Store(inMemory: true)
        try await store.createOfflineAlbum(for: .fixture(id: 10, title: "Old title", artworkPath: "old.jpg"))

        try await store.refresh(from: [Album.fixture(id: 10, filter: .compilation, title: "New title", artworkPath: "new.jpg")])

        let album = try #require(try await store.getOfflineAlbums(filter: .album).first)
        #expect(album.title == "New title")
        #expect(album.artworkPath == "new.jpg")
        // The filter is the tab it was downloaded from, so it stays.
        #expect(album.filter == .album)
    }

    @Test func settingAnUnchangedValueDoesNotChangeTheModel() async throws {
        let store = Store(inMemory: true)
        try await storeSingle(.fixture(id: 1, albumId: nil, title: "Title"), in: store)
        let context = ModelContext(await store.container)
        let offlineItem = try #require(try context.fetch(FetchDescriptor<OfflineItem>()).first)

        offlineItem.set(\.title, to: "Title")
        #expect(!context.hasChanges)

        offlineItem.set(\.title, to: "Other title")
        #expect(context.hasChanges)
    }


    // MARK: Server data in online lists

    @Test func serverItemKeepsServerDataAndTakesOfflineFilename() {
        let serverItem = Item.fixture(id: 1, albumId: nil, title: "New title")
        let offlineItem = Item.fixture(id: 1, albumId: nil, title: "Old title", offlineFilename: "1.flac")

        let item = serverItem.availableOffline(as: offlineItem)

        #expect(item.title == "New title")
        #expect(item.offlineFilename == "1.flac")
        #expect(serverItem.availableOffline(as: nil).offlineFilename == nil)
    }

    @Test func itemResponseDecodesAlbumTypeAndAddedDate() throws {
        let json = #"{"id": 1, "title": "Mix", "artist": "DJ", "length": 3600, "format": "MP3", "bitrate": 320000, "sample_rate": 44100, "album_type": "dj-mix", "added": 1700000000.5}"#

        let item = Item(try JSONDecoder().decode(ItemResponse.self, from: Data(json.utf8)))

        #expect(item.albumType == "dj-mix")
        #expect(item.addedAt == Date(timeIntervalSince1970: 1_700_000_000.5))
    }

    @Test func itemResponseWithoutAlbumTypeAndAddedDateDecodes() throws {
        let json = #"{"id": 1, "title": "Track", "artist": "Artist", "length": 180, "format": "FLAC", "bitrate": 1000, "sample_rate": 44100}"#

        let item = Item(try JSONDecoder().decode(ItemResponse.self, from: Data(json.utf8)))

        #expect(item.albumType == nil)
        #expect(item.addedAt == nil)
    }



    // MARK: - Private Functions

    private func storeSingle(_ item: Item, in store: Store) async throws {
        _ = try await store.createOfflineItem(for: item, filename: "\(item.id).flac")
    }
}
