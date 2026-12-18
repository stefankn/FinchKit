//
//  AlbumDownloadResult.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

/// The outcome of downloading (some of) the items of an album.
public struct AlbumDownloadResult: Sendable {

    // MARK: - Properties

    /// The requested items in album order, downloaded items updated with their offline file.
    public let items: [Item]

    /// The requested items that couldn't be downloaded. Items whose download was cancelled
    /// on its own aren't included.
    public let failedItems: [Item]
}
