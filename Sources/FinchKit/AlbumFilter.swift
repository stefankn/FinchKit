//
//  AlbumFilter.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 22/03/2025.
//

public enum AlbumFilter: String, Sendable, Codable {
    case album
    case compilation
    case single
    case ep



    // MARK: - Properties

    /// The album types the server includes in the filter: those whose type contains one of these, ignoring case.
    var types: [String] {
        switch self {
        case .album:
            return ["Album", "LP"]
        case .compilation:
            return ["Compilation", "Mixed"]
        case .single:
            return ["Single", "Maxi-Single"]
        case .ep:
            return ["EP"]
        }
    }



    // MARK: - Construction

    /// The filter an album of the given beets type is listed under, for albums fetched without a filter.
    /// The server can list an album under more than one filter (for example "Album, Compilation"); this picks
    /// the most specific one. Types that match no filter count as albums.
    public init(type: String) {
        let match = [AlbumFilter.compilation, .ep, .single, .album].first { filter in
            filter.types.contains{ type.localizedCaseInsensitiveContains($0) }
        }

        self = match ?? .album
    }
}
