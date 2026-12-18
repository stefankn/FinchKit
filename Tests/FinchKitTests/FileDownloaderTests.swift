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

    // MARK: - Properties

    // Not private: the tests of successful downloads, in another file, use them too.
    let client = ClientStub()
    let store = Store(inMemory: true)



    // MARK: - Construction

    init() {
        let client = client
        let store = store

        Container.shared.reset()
        Container.shared.finchClient.register { client }
        Container.shared.store.register { store }
        Container.shared.downloadSession.register { ForegroundDownloadSession() }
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

        let firstResult = try await first.value
        let secondResult = try await second.value

        // A failing item doesn't stop the other one, and no item is requested twice.
        #expect(await client.streamURLRequests.sorted() == [1, 2])
        #expect(firstResult.failedItems.map(\.id) == [1, 2])
        #expect(secondResult.failedItems.map(\.id) == [1, 2])
        #expect(firstResult.items.map(\.id) == [1, 2])
        #expect(firstResult.items.allSatisfy{ !$0.isOfflineAvailable })

        #expect(!downloader.isDownloading(album))
        #expect(items.allSatisfy{ !downloader.isDownloading($0) })

        // Nothing was downloaded, so no empty album is left behind.
        #expect(try await store.isAvailableOffline(album) == false)
    }

    @Test func cancelledAlbumDownloadThrows() async throws {
        let downloader = FileDownloader()
        let album = Album.fixture(id: 10)
        let items = [Item.fixture(id: 1, albumId: 10), Item.fixture(id: 2, albumId: 10)]

        let download = Task { try await downloader.download(items, from: album) }
        download.cancel()

        await #expect(throws: (any Error).self) {
            try await download.value
        }
        #expect(!downloader.isDownloading(album))
    }

    @Test func albumDownloadOfStoredItemsHasNoFailures() async throws {
        let downloader = FileDownloader()
        let album = Album.fixture(id: 10)
        let item = Item.fixture(id: 1, albumId: 10)
        try await store.createOfflineAlbum(for: album)
        _ = try await store.createOfflineItem(for: item, filename: "1.flac")

        let result = try await downloader.download([item], from: album)

        #expect(result.failedItems.isEmpty)
        #expect(result.items.map(\.offlineFilename) == ["1.flac"])
        #expect(await client.streamURLRequests.isEmpty)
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

    @Test func offlineStateComesFromTheStore() async throws {
        let downloader = FileDownloader()
        _ = try await store.createOfflineItem(for: .fixture(id: 2, albumId: nil), filename: "2.flac")

        let items = await downloader.withOfflineState([
            .fixture(id: 1, albumId: nil, offlineFilename: "1.flac"), // deleted since it was loaded
            .fixture(id: 2, albumId: nil, title: "Server title", entryId: 7),
            .fixture(id: 3, albumId: nil)
        ])

        #expect(items.map(\.id) == [1, 2, 3])
        #expect(items.map(\.offlineFilename) == [nil, "2.flac", nil])
        #expect(items[1].title == "Server title")
        #expect(items[1].entryId == 7)
    }

    @Test func deleteAllDownloadsEmptiesTheStore() async throws {
        let downloader = FileDownloader()
        let album = Album.fixture(id: 10)
        try await store.createOfflineAlbum(for: album)
        _ = try await store.createOfflineItem(for: .fixture(id: 1, albumId: 10), filename: "1.flac")
        _ = try await store.createOfflineItem(for: .fixture(id: 2, albumId: nil), filename: "2.flac")
        let revision = downloader.storageRevision

        try await downloader.deleteAllDownloads()

        #expect(await !downloader.isAvailableOffline(album))
        #expect(await downloader.withOfflineState([.fixture(id: 1, albumId: 10), .fixture(id: 2, albumId: nil)]).allSatisfy{ !$0.isOfflineAvailable })
        #expect(downloader.storageRevision > revision)
    }
}
