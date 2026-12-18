//
//  MoveDownloadedFileTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

struct MoveDownloadedFileTests {

    // MARK: - Private Properties

    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MoveDownloadedFileTests-\(UUID().uuidString)")



    // MARK: - Functions

    @Test func movesFileIntoNewFolder() throws {
        defer { cleanUp() }
        let tempURL = try makeFile(named: "download.tmp", contents: "track")
        let localURL = directory.appendingPathComponent("OfflineItems/1.flac")

        try DownloadedFile.move(from: tempURL, to: localURL)

        #expect(try String(contentsOf: localURL, encoding: .utf8) == "track")
        #expect(!FileManager.default.fileExists(atPath: tempURL.path(percentEncoded: false)))
    }

    @Test func replacesExistingFile() throws {
        defer { cleanUp() }
        let tempURL = try makeFile(named: "download.tmp", contents: "new")
        let localURL = try makeFile(named: "OfflineItems/1.flac", contents: "old")

        try DownloadedFile.move(from: tempURL, to: localURL)

        #expect(try String(contentsOf: localURL, encoding: .utf8) == "new")
        #expect(!FileManager.default.fileExists(atPath: tempURL.path(percentEncoded: false)))
    }

    @Test func missingSourceThrowsAndLeavesNothing() throws {
        defer { cleanUp() }
        let tempURL = directory.appendingPathComponent("missing.tmp")
        let localURL = directory.appendingPathComponent("OfflineItems/1.flac")

        #expect(throws: (any Error).self) {
            try DownloadedFile.move(from: tempURL, to: localURL)
        }

        #expect(!FileManager.default.fileExists(atPath: localURL.path(percentEncoded: false)))
    }



    // MARK: - Private Functions

    private func makeFile(named name: String, contents: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }
}
