//
//  SimilarArtist.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 27/12/2026.
//

import Foundation

/// An artist similar to another, from the server's similar artists provider (ListenBrainz or Last.fm). It
/// doesn't have to be in the library.
public struct SimilarArtist: Codable, Identifiable, Hashable, Sendable {

    // MARK: - Types

    enum CodingKeys: String, CodingKey {
        case name
        case musicBrainzId = "musicbrainz_id"
        case match
        case url
        case discogsArtistId = "discogs_artist_id"
    }



    // MARK: - Properties

    public let name: String
    /// `nil` when the provider has none.
    public let musicBrainzId: String?
    /// How similar the artist is, from 0 to 1. From ListenBrainz it's relative to the best match, which is 1.
    public let match: Double
    /// The artist's page on MusicBrainz or Last.fm.
    public let url: URL
    /// The Discogs artist id when the artist has albums in the library, see `Artist`; `nil` otherwise, or
    /// when its name is that of several artists that do.
    public let discogsArtistId: Int?

    public var isInLibrary: Bool {
        discogsArtistId != nil
    }


    // MARK: Identifiable Properties

    /// The MusicBrainz id, or the name for an artist without one.
    public var id: String {
        musicBrainzId ?? name
    }



    // MARK: - Construction

    public init(name: String, musicBrainzId: String?, match: Double, url: URL, discogsArtistId: Int?) {
        self.name = name
        self.musicBrainzId = musicBrainzId
        self.match = match
        self.url = url
        self.discogsArtistId = discogsArtistId
    }
}
