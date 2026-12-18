//
//  URL+Paths.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 31/01/2025.
//

import Foundation

extension URL {

    // MARK: - Properties

    static var documentsPath: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    static var applicationSupportPath: URL? {
        let applicationSupportPath = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first

        #if os(macOS)
        // Application Support is shared with other apps when the app isn't sandboxed.
        return applicationSupportPath?.appendingPathComponent(Bundle.main.bundleIdentifier ?? "Finch")
        #else
        return applicationSupportPath
        #endif
    }

    /// Where downloaded items are stored. Excluded from backups, see `OfflineStorage`.
    static var offlineItemsPath: URL? {
        applicationSupportPath?.appendingPathComponent("OfflineItems")
    }

    /// Where the covers of downloaded albums are stored, see `OfflineArtwork`.
    static var offlineArtworkPath: URL? {
        applicationSupportPath?.appendingPathComponent("OfflineArtwork")
    }

    /// Where downloaded items were stored before they moved to Application Support.
    static var legacyOfflineItemsPath: URL? {
        documentsPath?.appendingPathComponent("OfflineItems")
    }
}
