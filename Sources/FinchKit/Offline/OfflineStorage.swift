//
//  OfflineStorage.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

/// Manages the folder that holds downloaded items.
enum OfflineStorage {

    // MARK: - Functions

    /// Prepares the offline items folder: moves downloads from their previous location in Documents,
    /// creates the folder, and excludes it from backups. Call before downloads are used.
    static func prepare() {
        guard let offlineItemsPath = URL.offlineItemsPath else { return }

        do {
            if let legacyOfflineItemsPath = URL.legacyOfflineItemsPath {
                try migrate(from: legacyOfflineItemsPath, to: offlineItemsPath)
            }

            try prepareDirectory(at: offlineItemsPath)
        } catch {
            print("Failed to prepare offline storage: \(error)")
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
