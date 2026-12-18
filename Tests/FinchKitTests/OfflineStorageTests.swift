//
//  OfflineStorageTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

struct OfflineStorageTests {

    // MARK: - Private Properties

    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OfflineStorageTests-\(UUID().uuidString)")

    private var legacyURL: URL {
        directory.appendingPathComponent("Documents/OfflineItems")
    }

    private var newURL: URL {
        directory.appendingPathComponent("Application Support/OfflineItems")
    }



    // MARK: - Functions

    @Test func prepareDirectoryCreatesFolderExcludedFromBackup() throws {
        defer { cleanUp() }

        try OfflineStorage.prepareDirectory(at: newURL)

        #expect(FileManager.default.fileExists(atPath: newURL.path(percentEncoded: false)))
        #expect(try isExcludedFromBackup(newURL))
    }

    @Test func migrateMovesFilesAndRemovesLegacyFolder() throws {
        defer { cleanUp() }
        try makeFile(at: legacyURL.appendingPathComponent("1.flac"), contents: "one")
        try makeFile(at: legacyURL.appendingPathComponent("2.mp3"), contents: "two")

        try OfflineStorage.migrate(from: legacyURL, to: newURL)

        #expect(try String(contentsOf: newURL.appendingPathComponent("1.flac"), encoding: .utf8) == "one")
        #expect(try String(contentsOf: newURL.appendingPathComponent("2.mp3"), encoding: .utf8) == "two")
        #expect(!FileManager.default.fileExists(atPath: legacyURL.path(percentEncoded: false)))
        #expect(try isExcludedFromBackup(newURL))
    }

    @Test func migrateKeepsExistingFileAtDestination() throws {
        defer { cleanUp() }
        try makeFile(at: legacyURL.appendingPathComponent("1.flac"), contents: "old")
        try makeFile(at: newURL.appendingPathComponent("1.flac"), contents: "new")

        try OfflineStorage.migrate(from: legacyURL, to: newURL)

        #expect(try String(contentsOf: newURL.appendingPathComponent("1.flac"), encoding: .utf8) == "new")
        #expect(!FileManager.default.fileExists(atPath: legacyURL.path(percentEncoded: false)))
    }

    @Test func migrateWithoutLegacyFolderDoesNothing() throws {
        defer { cleanUp() }

        try OfflineStorage.migrate(from: legacyURL, to: newURL)

        #expect(!FileManager.default.fileExists(atPath: newURL.path(percentEncoded: false)))
    }

    @Test func cleanUpRemovesFilesWithoutRecordAndRecordsWithoutFile() async throws {
        defer { cleanUp() }
        let store = Store(inMemory: true)
        _ = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: nil), filename: "1.flac")
        _ = try await store.createOfflineItem(for: Item.fixture(id: 2, albumId: nil), filename: "2.flac")
        try makeFile(at: newURL.appendingPathComponent("1.flac"), contents: "one")
        try makeFile(at: newURL.appendingPathComponent("stray.flac"), contents: "stray")

        try await OfflineStorage.cleanUp(directory: newURL, store: store)

        #expect(try FileManager.default.contentsOfDirectory(atPath: newURL.path(percentEncoded: false)) == ["1.flac"])
        #expect(try await store.getOfflineSingletons().map(\.id) == [1])
    }

    @Test func cleanUpWithoutFolderRemovesAllRecords() async throws {
        defer { cleanUp() }
        let store = Store(inMemory: true)
        _ = try await store.createOfflineItem(for: Item.fixture(id: 1, albumId: nil), filename: "1.flac")

        try await OfflineStorage.cleanUp(directory: newURL, store: store)

        #expect(try await store.getOfflineSingletons().isEmpty)
    }

    @Test func sizeAddsUpFiles() throws {
        defer { cleanUp() }
        try makeFile(at: newURL.appendingPathComponent("1.flac"), contents: String(repeating: "a", count: 10_000))
        try makeFile(at: newURL.appendingPathComponent("2.flac"), contents: String(repeating: "b", count: 20_000))

        #expect(OfflineStorage.size(of: newURL) >= 30_000)
    }

    @Test func sizeOfMissingFolderIsZero() {
        #expect(OfflineStorage.size(of: newURL) == 0)
    }



    // MARK: - Private Functions

    private func makeFile(at url: URL, contents: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
    }

    private func isExcludedFromBackup(_ url: URL) throws -> Bool {
        try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }

    private func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}
