//
//  OfflineStorage.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import OSLog

/// Manages the folder that holds downloaded items.
enum OfflineStorage {

    // MARK: - Functions

    /// Prepares the offline items folder: moves downloads from their previous location in Documents,
    /// creates the folder, and excludes it from backups. Call before downloads are used.
    /// Returns whether the folder is ready; when it isn't, downloads may still be in their previous location.
    @discardableResult static func prepare() -> Bool {
        guard let offlineItemsPath = URL.offlineItemsPath else { return false }

        do {
            if let legacyOfflineItemsPath = URL.legacyOfflineItemsPath {
                try migrate(from: legacyOfflineItemsPath, to: offlineItemsPath)
            }

            try prepareDirectory(at: offlineItemsPath)
            return true
        } catch {
            Logger.offline.error("Failed to prepare offline storage: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Removes what's left over from failed or interrupted downloads: records without a file (see
    /// `Store.cleanUp(keepingFilenames:)`) and files in `directory` without a record.
    /// - Parameter keepingPendingFilenames: Files of downloads that aren't stored yet, which are kept.
    ///   Asked after listing the folder, so a download that finishes in between is kept too.
    static func cleanUp(directory: URL, store: Store, keepingPendingFilenames: @Sendable () async -> Set<String> = { [] }) async throws {
        let fileManager = FileManager.default

        let filenames = try fileManager.fileExists(atPath: directory.path(percentEncoded: false))
            ? Set(fileManager.contentsOfDirectory(atPath: directory.path(percentEncoded: false)))
            : []

        let pendingFilenames = await keepingPendingFilenames()
        let usedFilenames = try await store.cleanUp(keepingFilenames: filenames)

        for filename in filenames.subtracting(usedFilenames).subtracting(pendingFilenames) {
            try? fileManager.removeItem(at: directory.appendingPathComponent(filename))
        }
    }

    /// The space the files in `directory` take on disk, or 0 when it doesn't exist.
    static func size(of directory: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey]

        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)) else { return 0 }

        return files.reduce(0) { size, file in
            size + Int64((try? file.resourceValues(forKeys: keys).totalFileAllocatedSize) ?? 0)
        }
    }

    /// Creates the folder when needed and excludes it, and so everything in it, from backups.
    static func prepareDirectory(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

        var url = url
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try url.setResourceValues(resourceValues)
    }

    /// Moves the files from `legacyURL` to `newURL` and removes `legacyURL`. A file that already exists
    /// at `newURL` is kept. Does nothing when `legacyURL` doesn't exist, and can be run again when interrupted.
    static func migrate(from legacyURL: URL, to newURL: URL) throws {
        let fileManager = FileManager.default

        guard fileManager.fileExists(atPath: legacyURL.path(percentEncoded: false)) else { return }

        try prepareDirectory(at: newURL)

        for file in try fileManager.contentsOfDirectory(at: legacyURL, includingPropertiesForKeys: nil) {
            let destination = newURL.appendingPathComponent(file.lastPathComponent)

            if !fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                try fileManager.moveItem(at: file, to: destination)
            }
        }

        try fileManager.removeItem(at: legacyURL)
    }
}
