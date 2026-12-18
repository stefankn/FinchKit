//
//  BackgroundDownloadSessionTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

/// Runs the session's delegate code with a `.default` configuration and `file://` URLs: background
/// sessions need an app and don't support file URLs.
struct BackgroundDownloadSessionTests {

    // MARK: - Private Properties

    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BackgroundDownloadSessionTests-\(UUID().uuidString)")
    private let item = Item.fixture(id: 1, albumId: nil)

    private var offlineItemsURL: URL {
        directory.appendingPathComponent("OfflineItems")
    }

    private var localURL: URL {
        offlineItemsURL.appendingPathComponent("1.flac")
    }



    // MARK: - Functions

    @Test func downloadMovesFileAndReportsProgress() async throws {
        defer { cleanUp() }
        let session = makeSession()
        let sourceURL = try makeSourceFile(contents: "track")
        let progress = Progress()

        try await session.download(item, from: sourceURL, to: localURL) { value in
            progress.completedUnitCount = Int64(value * 100)
        }

        #expect(try String(contentsOf: localURL, encoding: .utf8) == "track")
        #expect(progress.completedUnitCount == 0 || progress.completedUnitCount == 100)
        #expect(await session.pendingFilenames().isEmpty)
    }

    @Test func downloadOfMissingSourceThrows() async throws {
        defer { cleanUp() }
        let session = makeSession()

        await #expect(throws: (any Error).self) {
            try await session.download(item, from: directory.appendingPathComponent("missing.flac"), to: localURL) { _ in }
        }

        #expect(!FileManager.default.fileExists(atPath: localURL.path(percentEncoded: false)))
    }

    @Test func cancelledDownloadThrowsAndLeavesNoFile() async throws {
        defer { cleanUp() }
        let session = makeSession()
        let sourceURL = try makeSourceFile(contents: String(repeating: "a", count: 20_000_000))
        let item = item
        let localURL = localURL

        let download = Task { try await session.download(item, from: sourceURL, to: localURL) { _ in } }
        download.cancel()

        await #expect(throws: (any Error).self) {
            try await download.value
        }

        #expect(!FileManager.default.fileExists(atPath: localURL.path(percentEncoded: false)))
    }

    @Test func taskDescriptionRoundTripsItem() throws {
        let task = URLSession.shared.downloadTask(with: URL(string: "http://localhost:25520/api/v1/items/1/stream")!)
        task.taskDescription = try BackgroundDownloadSession.TaskDescription(item: item, filename: "1.flac").encoded()

        let description = try #require(BackgroundDownloadSession.TaskDescription(task))

        #expect(description.item == item)
        #expect(description.filename == "1.flac")
    }

    @Test func downloadFinishedWithoutCallerGoesToHandler() async throws {
        defer { cleanUp() }
        let session = makeSession()
        let sourceURL = try makeSourceFile(contents: "track")
        let (finished, continuation) = AsyncStream.makeStream(of: (Int, String).self)
        session.setFinishedWithoutCallerHandler { item, filename in
            continuation.yield((item.id, filename))
        }

        try startTaskWithoutCaller(in: session, from: sourceURL)

        let (itemId, filename) = try #require(await first(of: finished))
        #expect(itemId == 1)
        #expect(filename == "1.flac")
        #expect(try String(contentsOf: localURL, encoding: .utf8) == "track")
    }

    @Test func downloadFinishedBeforeHandlerIsSetIsDeliveredLater() async throws {
        defer { cleanUp() }
        let session = makeSession()
        let sourceURL = try makeSourceFile(contents: "track")

        try startTaskWithoutCaller(in: session, from: sourceURL)

        // Finished but not stored: its file must be kept until the handler has stored it.
        try await waitUntil { await session.pendingFilenames().contains("1.flac") }

        let (finished, continuation) = AsyncStream.makeStream(of: Int.self)
        session.setFinishedWithoutCallerHandler { item, _ in
            continuation.yield(item.id)
        }

        #expect(try await first(of: finished) == 1)
        try await waitUntil { await session.pendingFilenames().isEmpty }
    }

    @Test func startedTaskIsRunningAndPending() async throws {
        let configuration = URLSessionConfiguration.default
        configuration.protocolClasses = [UnansweredURLProtocol.self]
        let session = BackgroundDownloadSession(configuration: configuration, directory: offlineItemsURL)
        let task = session.session.downloadTask(with: URL(string: "http://localhost:25520/api/v1/items/1/stream")!)
        task.taskDescription = try BackgroundDownloadSession.TaskDescription(item: item, filename: "1.flac").encoded()
        defer { task.cancel() }

        // Tasks are only listed once resumed. The request is never answered, so it keeps running.
        task.resume()

        #expect(await session.runningDownloads().map(\.id) == [1])
        #expect(await session.pendingFilenames() == ["1.flac"])
    }

    @Test func cancelAllDownloadsCancelsRunningTasks() async throws {
        let configuration = URLSessionConfiguration.default
        configuration.protocolClasses = [UnansweredURLProtocol.self]
        let session = BackgroundDownloadSession(configuration: configuration, directory: offlineItemsURL)
        let task = session.session.downloadTask(with: URL(string: "http://localhost:25520/api/v1/items/1/stream")!)
        task.taskDescription = try BackgroundDownloadSession.TaskDescription(item: item, filename: "1.flac").encoded()
        task.resume()
        #expect(await session.runningDownloads().map(\.id) == [1])

        await session.cancelAllDownloads()

        #expect(await session.runningDownloads().isEmpty)
    }

    @Test func waitingForDownloadThatIsNotRunningThrows() async throws {
        let session = makeSession()

        await #expect(throws: DownloadSessionError.self) {
            try await session.waitForDownload(of: item) { _ in }
        }
    }



    // MARK: - Private Functions

    private func makeSession() -> BackgroundDownloadSession {
        BackgroundDownloadSession(configuration: .default, directory: offlineItemsURL)
    }

    private func makeSourceFile(contents: String) throws -> URL {
        let url = directory.appendingPathComponent("Source/\(UUID().uuidString).flac")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    /// Starts a download nobody waits for, as after a relaunch.
    private func startTaskWithoutCaller(in session: BackgroundDownloadSession, from sourceURL: URL) throws {
        let task = session.session.downloadTask(with: sourceURL)
        task.taskDescription = try BackgroundDownloadSession.TaskDescription(item: item, filename: "1.flac").encoded()
        task.resume()
    }

    private func first<Element: Sendable>(of stream: AsyncStream<Element>, timeout: Duration = .seconds(5)) async throws -> Element? {
        try await withThrowingTaskGroup(of: Element?.self) { group in
            group.addTask { await stream.first { _ in true } }
            group.addTask {
                try await Task.sleep(for: timeout)
                return nil
            }

            let result = try await group.next() ?? nil
            group.cancelAll()
            return result
        }
    }

    private func waitUntil(timeout: Duration = .seconds(5), _ condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout

        while !(await condition()) {
            guard ContinuousClock.now < deadline else {
                Issue.record("Condition not met within \(timeout)")
                return
            }

            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}



/// Never answers, so a download keeps running until it's cancelled.
private final class UnansweredURLProtocol: URLProtocol {

    // MARK: - Functions

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {}

    override func stopLoading() {}
}
