//
//  PlayerQueueStorageTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

struct PlayerQueueStorageTests {

    // MARK: - Private Properties

    private let suiteName = "PlayerQueueStorageTests.\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let entries = (1...3).map{ Item.fixture(id: $0, albumId: nil, entryId: 10 + $0) }

    private var queue: Player.Queue {
        Player.Queue(context: .playlist(.fixture(id: 1), items: entries), initialItem: entries[0])
    }



    // MARK: - Construction

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
    }



    // MARK: - Functions

    @Test func savedQueueIsRestored() throws {
        Player.Queue.save(queue, replacing: nil, in: defaults)

        let savedQueue = try #require(Player.Queue.saved(in: defaults))

        #expect(savedQueue.context == queue.context)
        #expect(savedQueue.current == queue.current)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func trackChangeSavesOnlyTheCurrentTrack() throws {
        Player.Queue.save(queue, replacing: nil, in: defaults)
        // Gone from the defaults, so a save of the track list would put it back.
        defaults.remove(for: .queueContext)

        var nextQueue = queue
        nextQueue.select(entries[1])
        Player.Queue.save(nextQueue, replacing: queue, in: defaults)

        #expect(!defaults.contains(.queueContext))
        #expect(defaults.object(Item.self, for: .queueCurrentItem) == entries[1])
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func changedTrackListIsSaved() throws {
        Player.Queue.save(queue, replacing: nil, in: defaults)

        var changedQueue = queue
        changedQueue.delete(PlaylistEntry(id: 13, index: 2, createdAt: .now, item: entries[2]))
        Player.Queue.save(changedQueue, replacing: queue, in: defaults)

        let savedQueue = try #require(Player.Queue.saved(in: defaults))
        #expect(savedQueue.context.items.compactMap(\.entryId) == [11, 12])
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func clearedQueueIsRemoved() {
        Player.Queue.save(queue, replacing: nil, in: defaults)
        Player.Queue.save(nil, replacing: queue, in: defaults)

        #expect(Player.Queue.saved(in: defaults) == nil)
        #expect(!defaults.contains(.queueContext))
        #expect(!defaults.contains(.queueCurrentItem))
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func queueSavedWholeByAnEarlierVersionIsRestoredOnce() throws {
        var earlierQueue = queue
        earlierQueue.select(entries[1])
        defaults.set(earlierQueue, for: .queue)

        let savedQueue = try #require(Player.Queue.saved(in: defaults))

        #expect(savedQueue.context == earlierQueue.context)
        #expect(savedQueue.current == entries[1])
        #expect(!defaults.contains(.queue))
        #expect(Player.Queue.saved(in: defaults)?.current == entries[1])
        defaults.removePersistentDomain(forName: suiteName)
    }
}
