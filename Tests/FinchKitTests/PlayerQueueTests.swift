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
}
