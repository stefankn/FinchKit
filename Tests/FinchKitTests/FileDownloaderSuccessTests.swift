//
//  FileDownloaderSuccessTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Factory
import Foundation
import Testing
@testable import FinchKit

/// Successful downloads: local `file://` sources downloaded into a temporary folder. In the serialized
/// `FileDownloaderTests` suite, as they register their own client in the shared container.
extension FileDownloaderTests {
    
    // MARK: - Types
    
    /// A `FileDownloader` that downloads from local source files into a temporary folder.
    struct DownloadFixture {
        
        // MARK: - Properties
        
        let downloader: FileDownloader
        let client: ClientStub
        let directory: URL
        
        var offlineItemsDirectory: URL {
            directory.appendingPathComponent("OfflineItems")
        }
        
        
        
        // MARK: - Functions
        
        func contents(of filename: String) throws -> String {
            try String(contentsOf: offlineItemsDirectory.appendingPathComponent(filename), encoding: .utf8)
        }
        
        func fileExists(_ filename: String) -> Bool {
            FileManager.default.fileExists(atPath: offlineItemsDirectory.appendingPathComponent(filename).path(percentEncoded: false))
        }
        
        func cleanUp() {
            try? FileManager.default.removeItem(at: directory)
        }
    }
    
    
    
    // MARK: - Functions
    
    @Test func downloadStoresFileAndItem() async throws {
        let fixture = try makeFixture(sources: [1: "track 1"])
        defer { fixture.cleanUp() }
        let item = Item.fixture(id: 1, albumId: nil)
        let revision = fixture.downloader.storageRevision
        
        let downloadedItem = try await fixture.downloader.download(item)
        
        #expect(downloadedItem.offlineFilename == "1.flac")
        #expect(try fixture.contents(of: "1.flac") == "track 1")
        #expect(try await store.offlineItem(for: item)?.offlineFilename == "1.flac")
        #expect(!fixture.downloader.isDownloading(item))
        #expect(fixture.downloader.progress(for: item) == nil)
        #expect(fixture.downloader.storageRevision > revision)
        #expect(await fixture.client.streamURLRequests == [1])
    }
    
    @Test func albumDownloadStoresEveryTrack() async throws {
        let fixture = try makeFixture(sources: [1: "track 1", 2: "track 2"])
        defer { fixture.cleanUp() }
        let album = Album.fixture(id: 10)
        let items = [Item.fixture(id: 1, albumId: 10), Item.fixture(id: 2, albumId: 10)]
        
        let result = try await fixture.downloader.download(items, from: album)
        
        #expect(result.failedItems.isEmpty)
        #expect(result.items.map(\.offlineFilename) == ["1.flac", "2.flac"])
        #expect(try fixture.contents(of: "2.flac") == "track 2")
        #expect(await fixture.downloader.isAvailableOffline(album))
        #expect(!fixture.downloader.isDownloading(album))
    }
    
    @Test func albumDownloadWithAFailingTrackKeepsTheOthers() async throws {
        // Track 2 has no source, so it gets the stub's default URL, which doesn't exist.
        let fixture = try makeFixture(sources: [1: "track 1", 3: "track 3"])
        defer { fixture.cleanUp() }
        let album = Album.fixture(id: 10)
        let items = [1, 2, 3].map{ Item.fixture(id: $0, albumId: 10) }
        
        let result = try await fixture.downloader.download(items, from: album)
        
        #expect(result.failedItems.map(\.id) == [2])
        #expect(result.items.map(\.offlineFilename) == ["1.flac", nil, "3.flac"])
        #expect(!fixture.fileExists("2.flac"))
        #expect(await fixture.downloader.isAvailableOffline(album))
    }
    
    @Test func deletingADownloadedTrackRemovesItsFile() async throws {
        let fixture = try makeFixture(sources: [1: "track 1"])
        defer { fixture.cleanUp() }
        let downloadedItem = try await fixture.downloader.download(Item.fixture(id: 1, albumId: nil))
        #expect(fixture.fileExists("1.flac"))
        
        let deletedItem = try await fixture.downloader.deleteDownload(for: downloadedItem)
        
        #expect(deletedItem.offlineFilename == nil)
        #expect(!fixture.fileExists("1.flac"))
        #expect(try await store.offlineItem(for: downloadedItem) == nil)
    }
    
    @Test func downloadsSizeCountsDownloadedFiles() async throws {
        let fixture = try makeFixture(sources: [1: String(repeating: "a", count: 10_000)])
        defer { fixture.cleanUp() }
        #expect(await fixture.downloader.downloadsSize() == 0)
        
        _ = try await fixture.downloader.download(Item.fixture(id: 1, albumId: nil))
        
        #expect(await fixture.downloader.downloadsSize() >= 10_000)
    }
    
    
    
    // MARK: - Private Functions
    
    /// Writes the sources to a temporary folder and returns a downloader that downloads them from there.
    private func makeFixture(sources: [Item.ID: String]) throws -> DownloadFixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("FileDownloaderSuccessTests-\(UUID().uuidString)")
        let sourcesDirectory = directory.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: sourcesDirectory, withIntermediateDirectories: true)
        
        var streamURLs: [Item.ID: URL] = [:]
        for (itemId, contents) in sources {
            let url = sourcesDirectory.appendingPathComponent("\(itemId).flac")
            try Data(contents.utf8).write(to: url)
            streamURLs[itemId] = url
        }
        
        let client = ClientStub(streamURLs: streamURLs)
        Container.shared.finchClient.register { client }
        
        let downloader = FileDownloader(
            offlineItemsDirectory: directory.appendingPathComponent("OfflineItems"),
            offlineArtwork: nil,
            preparesStorage: false
        )
        
        return DownloadFixture(downloader: downloader, client: client, directory: directory)
    }
}
