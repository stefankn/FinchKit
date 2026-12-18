//
//  FileDownloaderTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Factory
import Foundation
import Testing
@testable import FinchKit

/// Uses `ClientStub`, whose stream URL doesn't exist, so downloads fail without network or disk access.
/// Serialized because the client and store are registered in the shared container.
@MainActor
@Suite(.serialized)
struct FileDownloaderTests {

    // MARK: - Private Properties

    private let client = ClientStub()
    private let store = Store(inMemory: true)



    // MARK: - Construction

    init() {
        let client = client
        let store = store

        Container.shared.reset()
        Container.shared.finchClient.register { client }
        Container.shared.store.register { store }
    }



    // MARK: - Functions

    @Test func concurrentDownloadsOfItemShareOneDownload() async throws {
        let downloader = FileDownloader()
        let item = Item.fixture(id: 1, albumId: nil)

        let first = Task { try await downloader.download(item) }
        let second = Task { try await downloader.download(item) }

        let results = [await first.result, await second.result]

        #expect(await client.streamURLRequests == [1])
        #expect(results.allSatisfy{ if case .failure = $0 { true } else { false } })
        #expect(!downloader.isDownloading(item))
        #expect(downloader.progress(for: item) == nil)
    }

    @Test func concurrentDownloadsOfAlbumShareOneDownload() async throws {
        let downloader = FileDownloader()
        let album = Album.fixture(id: 10)
        let items = [Item.fixture(id: 1, albumId: 10), Item.fixture(id: 2, albumId: 10)]

        let first = Task { try await downloader.download(items, from: album) }
        let second = Task { try await downloader.download(items, from: album) }

        _ = await first.result
        _ = await second.result

        // The album download stops at the first failing item, so the other item may not be requested at all,
        // but no item may be requested twice.
        let requests = await client.streamURLRequests
        #expect(!requests.isEmpty)
        #expect(Set(requests).count == requests.count)

        #expect(!downloader.isDownloading(album))
        #expect(items.allSatisfy{ !downloader.isDownloading($0) })

        // Nothing was downloaded, so no empty album is left behind.
        #expect(try await store.isAvailableOffline(album) == false)
    }

    @Test func downloadOfStoredItemReturnsStoredItem() async throws {
        let downloader = FileDownloader()
        let item = Item.fixture(id: 1, albumId: nil, entryId: 5)
        _ = try await store.createOfflineItem(for: item, filename: "1.flac")

        let downloadedItem = try await downloader.download(item)

        #expect(downloadedItem.offlineFilename == "1.flac")
        #expect(downloadedItem.entryId == 5)
        #expect(await client.streamURLRequests.isEmpty)
        #expect(!downloader.isDownloading(item))
    }
}
