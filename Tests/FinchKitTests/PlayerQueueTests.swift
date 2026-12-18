//
//  PlayerQueueTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Testing
@testable import FinchKit

struct PlayerQueueTests {

    // MARK: - Private Properties

    private let items = (2...5).map{ Item.fixture(id: $0, albumId: 1) }



    // MARK: - Functions

    @Test func loadsAllUpcomingItemsWhenNoneAreQueued() {
        let itemsToLoad = Player.Queue.itemsToLoad(nextItems: items, queuedItems: [])

        #expect(itemsToLoad.map(\.id) == [2, 3, 4, 5])
    }

    @Test func loadsNothingWhenAllUpcomingItemsAreQueued() {
        let itemsToLoad = Player.Queue.itemsToLoad(nextItems: items, queuedItems: items)

        #expect(itemsToLoad.isEmpty)
    }

    @Test func loadsItemsAfterTheLastQueuedItem() {
        let itemsToLoad = Player.Queue.itemsToLoad(nextItems: items, queuedItems: Array(items.prefix(2)))

        #expect(itemsToLoad.map(\.id) == [4, 5])
    }

    @Test func itemSkippedOfflineIsNotLoadedAgain() {
        // Item 3 couldn't be played offline, so the player holds 2 and 4.
        let itemsToLoad = Player.Queue.itemsToLoad(nextItems: items, queuedItems: [items[0], items[2]])

        #expect(itemsToLoad.map(\.id) == [5])
    }

    @Test func loadsAllUpcomingItemsWhenTheLastQueuedItemIsNotUpcoming() {
        let itemsToLoad = Player.Queue.itemsToLoad(nextItems: items, queuedItems: [.fixture(id: 9, albumId: 1)])

        #expect(itemsToLoad.map(\.id) == [2, 3, 4, 5])
    }

    @Test func playlistEntriesOfTheSameItemAreMatchedByEntry() {
        let entries = [
            Item.fixture(id: 2, albumId: 1, entryId: 10),
            Item.fixture(id: 3, albumId: 1, entryId: 11),
            Item.fixture(id: 2, albumId: 1, entryId: 12),
            Item.fixture(id: 4, albumId: 1, entryId: 13)
        ]

        let itemsToLoad = Player.Queue.itemsToLoad(nextItems: entries, queuedItems: Array(entries.prefix(3)))

        #expect(itemsToLoad.compactMap(\.entryId) == [13])
    }

    // MARK: Playlist with the same item twice

    /// Item 2 is in the playlist twice, as entries 10 and 12.
    private let entries = [
        Item.fixture(id: 2, albumId: 1, entryId: 10),
        Item.fixture(id: 3, albumId: 1, entryId: 11),
        Item.fixture(id: 2, albumId: 1, entryId: 12),
        Item.fixture(id: 4, albumId: 1, entryId: 13)
    ]

    private var playlistQueue: Player.Queue {
        Player.Queue(context: .playlist(.fixture(id: 1), items: entries), initialItem: entries[2])
    }

    @Test func upcomingAndPreviousItemsAreFoundFromTheSecondCopy() {
        let queue = playlistQueue

        #expect(queue.nextItems.compactMap(\.entryId) == [13])
        #expect(queue.previousItems.compactMap(\.entryId) == [10, 11])
    }

    @Test func selectingACopySelectsThatEntry() {
        var queue = Player.Queue(context: .playlist(.fixture(id: 1), items: entries), initialItem: entries[0])

        queue.select(entries[2])

        #expect(queue.current.entryId == 12)
        #expect(queue.nextItems.compactMap(\.entryId) == [13])
    }

    @Test func replacingUpdatesEveryCopyExceptTheCurrentOneAndKeepsTheirEntries() {
        var queue = Player.Queue(context: .playlist(.fixture(id: 1), items: entries), initialItem: entries[0])

        // As updated from an album, without an entry.
        queue.replace(.fixture(id: 2, albumId: 1, title: "Renamed"))

        #expect(queue.context.items.map(\.title) == ["Track 2", "Track 3", "Renamed", "Track 4"])
        #expect(queue.context.items.compactMap(\.entryId) == [10, 11, 12, 13])
    }

    @Test func replacingInAnAlbumLeavesTheCurrentItem() {
        let items = (1...3).map{ Item.fixture(id: $0, albumId: 1) }
        var queue = Player.Queue(context: .album(.fixture(id: 1), items: items), initialItem: items[0])

        queue.replace(.fixture(id: 1, albumId: 1, title: "Renamed"))
        queue.replace(.fixture(id: 2, albumId: 1, title: "Renamed"))

        #expect(queue.context.items.map(\.title) == ["Track 1", "Renamed", "Track 3"])
    }

    @Test func deletingACopyKeepsTheOther() {
        var queue = playlistQueue

        queue.delete(PlaylistEntry(id: 10, index: 0, createdAt: .now, item: entries[0]))

        #expect(queue.context.items.compactMap(\.entryId) == [11, 12, 13])
        #expect(queue.current.entryId == 12)
        #expect(queue.previousItems.compactMap(\.entryId) == [11])
    }
}
