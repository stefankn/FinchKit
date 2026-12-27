//
//  Fixtures.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
@testable import FinchKit

extension Album {

    // MARK: - Functions

    static func fixture(id: Int, filter: AlbumFilter = .album, title: String? = nil, artist: String = "Artist", type: String = "album", artworkPath: String? = nil, addedAt: Date = Date(), discogsArtistId: Int? = nil) -> Album {
        Album(
            id: id,
            title: title ?? "Album \(id)",
            artist: artist,
            filter: filter,
            type: type,
            genre: nil,
            style: nil,
            year: 2026,
            discCount: 1,
            label: nil,
            isArtworkAvailable: false,
            artworkPath: artworkPath,
            addedAt: addedAt,
            media: nil,
            catalogNumber: nil,
            barcode: nil,
            asin: nil,
            discogsAlbumId: nil,
            discogsArtistId: discogsArtistId,
            discogsLabelId: nil,
            isOfflineAvailable: false
        )
    }
}

extension Item {

    // MARK: - Functions

    static func fixture(id: Int, albumId: Int?, title: String? = nil, artist: String = "Artist", entryId: Int? = nil, offlineFilename: String? = nil, albumType: String? = nil, addedAt: Date? = nil, discogsArtistId: Int? = nil) -> Item {
        Item(
            id: id,
            entryId: entryId,
            track: id,
            disc: 1,
            title: title ?? "Track \(id)",
            artist: artist,
            duration: .seconds(180),
            format: "FLAC",
            bitrate: 1000,
            sampleRate: 44100,
            genre: nil,
            lyricist: nil,
            composer: nil,
            comments: nil,
            musicBrainzId: nil,
            albumId: albumId,
            offlineFilename: offlineFilename,
            albumType: albumType,
            addedAt: addedAt,
            discogsArtistId: discogsArtistId
        )
    }
}
