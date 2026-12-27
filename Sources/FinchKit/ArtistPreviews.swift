//
//  ArtistPreviews.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 27/12/2026.
//

import Foundation

/// Previews of the most popular songs of an artist outside the library, from Deezer. The preview links
/// expire, see `isExpired(at:)`.
public struct ArtistPreviews: Codable, Hashable, Sendable {
    
    // MARK: - Types
    
    enum CodingKeys: String, CodingKey {
        case artist
        case url
        case matchedBy = "matched_by"
        case expiresAt = "expires_at"
        case tracks
    }
    
    /// How the artist was found on Deezer.
    public enum MatchedBy: String, Codable, Sendable {
        /// By the link MusicBrainz has.
        case musicBrainz = "musicbrainz"
        /// By name, so it can be another artist of that name.
        case name
    }
    
    
    
    // MARK: - Properties
    
    /// The artist's name on Deezer.
    public let artist: String
    /// The artist's page on Deezer, `nil` when it isn't there.
    public let url: URL?
    /// `nil` when the artist wasn't found.
    public let matchedBy: MatchedBy?
    /// When the first of the preview links expires, `nil` when that isn't known.
    public let expiresAt: Date?
    /// The most popular first.
    public let tracks: [TrackPreview]
    
    
    
    // MARK: - Construction
    
    public init(artist: String, url: URL?, matchedBy: MatchedBy?, expiresAt: Date?, tracks: [TrackPreview]) {
        self.artist = artist
        self.url = url
        self.matchedBy = matchedBy
        self.expiresAt = expiresAt
        self.tracks = tracks
    }
    
    
    
    // MARK: - Functions
    
    /// Whether the preview links have expired, or will within a few seconds; then they should be fetched again.
    public func isExpired(at date: Date = .now) -> Bool {
        guard let expiresAt else { return false }
        
        return expiresAt.timeIntervalSince(date) < 10
    }
}
