//
//  PlaybackSourceTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import os
import Testing
@testable import FinchKit

struct PlaybackSourceTests {

    // MARK: - Private Properties

    private let streamURL = URL(string: "http://localhost:25520/api/v1/items/1/stream")!
    private let offlineItem = Item.fixture(id: 1, albumId: nil, offlineFilename: "1.flac")



    // MARK: - Functions

    @Test(arguments: [false, true])
    func storedItemWithFilePlaysLocalFile(isOfflineModeEnabled: Bool) async throws {
        let streamRequests = OSAllocatedUnfairLock(initialState: 0)
        let streamURL = streamURL

        let url = try await PlaybackSource.url(offlineItem: offlineItem, isOfflineModeEnabled: isOfflineModeEnabled, fileExists: { _ in true }) {
            streamRequests.withLock { $0 += 1 }
            return streamURL
        }

        #expect(url == offlineItem.offlineURL)
        #expect(url?.lastPathComponent == "1.flac")
        #expect(streamRequests.withLock { $0 } == 0)
    }

    @Test func storedItemWithMissingFileStreamsWhenOnline() async throws {
        let streamURL = streamURL

        let url = try await PlaybackSource.url(offlineItem: offlineItem, isOfflineModeEnabled: false, fileExists: { _ in false }) { streamURL }

        #expect(url == streamURL)
    }

    @Test func storedItemWithMissingFileIsSkippedWhenOffline() async throws {
        let streamURL = streamURL

        let url = try await PlaybackSource.url(offlineItem: offlineItem, isOfflineModeEnabled: true, fileExists: { _ in false }) { streamURL }

        #expect(url == nil)
    }

    @Test func itemThatIsNotStoredStreamsWhenOnline() async throws {
        let streamURL = streamURL

        let url = try await PlaybackSource.url(offlineItem: nil, isOfflineModeEnabled: false, fileExists: { _ in true }) { streamURL }

        #expect(url == streamURL)
    }

    @Test func itemThatIsNotStoredIsSkippedWhenOffline() async throws {
        let streamURL = streamURL

        let url = try await PlaybackSource.url(offlineItem: nil, isOfflineModeEnabled: true, fileExists: { _ in true }) { streamURL }

        #expect(url == nil)
    }
}
