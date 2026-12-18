//
//  LibrarySource.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

/// Where a list comes from.
public enum LibrarySource: Sendable {

    /// The server, or the downloads while offline.
    case automatic

    /// The downloads, also while online.
    case downloads
}
