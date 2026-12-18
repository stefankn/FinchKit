//
//  LibrarySourceTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

struct LibrarySourceTests {

    // MARK: - Functions

    /// The client has no server URL, so a request to the server would throw.
    @Test func downloadedAlbumsAreListedOnline() async throws {
        let store = Store(inMemory: true)
        try await store.createOfflineAlbum(for: .fixture(id: 1))
        let client = FinchClient(store: store, offlineState: OfflineState(isOffline: false), offlineArtwork: nil)

        let pager = try await client.getAlbums(filter: .album, sorting: .added, limit: 20, source: .downloads)

        #expect(pager.items.map(\.id) == [1])
        #expect(pager.isLastPage)
    }

    @Test func downloadedTracksAreListedOnline() async throws {
        let store = Store(inMemory: true)
        _ = try await store.createOfflineItem(for: .fixture(id: 1, albumId: nil), filename: "1.flac")
        let client = FinchClient(store: store, offlineState: OfflineState(isOffline: false), offlineArtwork: nil)

        let pager = try await client.getSingletons(filter: nil, sorting: .added, limit: 20, source: .downloads)

        #expect(pager.items.map(\.id) == [1])
        #expect(pager.isLastPage)
    }

    @Test func automaticSourceUsesTheServerOnline() async throws {
        let client = FinchClient(store: Store(inMemory: true), offlineState: OfflineState(isOffline: false), offlineArtwork: nil)

        await #expect(throws: URLError.self) {
            try await client.getAlbums(filter: .album, sorting: .added, limit: 20)
        }
    }
}
