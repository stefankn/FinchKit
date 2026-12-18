//
//  PlaybackSource.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

/// Decides where to play an item from.
enum PlaybackSource {

    // MARK: - Functions

    /// The local file when the item is stored offline and its file exists, otherwise the stream URL,
    /// or `nil` in offline mode (the item can't be played).
    ///
    /// - Parameter offlineItem: The stored offline version of the item, if any. Not the queued item, which can be out of date.
    static func url(
        offlineItem: Item?,
        isOfflineModeEnabled: Bool,
        fileExists: @Sendable (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) },
        streamURL: @Sendable () async throws -> URL
    ) async rethrows -> URL? {
        if let localURL = offlineItem?.offlineURL, fileExists(localURL) {
            return localURL
        }

        guard !isOfflineModeEnabled else { return nil }

        return try await streamURL()
    }
}
