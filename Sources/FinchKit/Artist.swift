//
//  Artist.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 27/12/2026.
//

import Foundation

/// What the server knows about an artist, from its information provider. Albums and items refer to it by
/// their `discogsArtistId`.
public struct Artist: Codable, Identifiable, Hashable, Sendable {

    // MARK: - Types

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case musicBrainzId = "musicbrainz_id"
        case images
        case primaryBackgroundId = "primary_background_id"
        case primaryImageId = "primary_image_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }



    // MARK: - Properties

    /// The Discogs artist id.
    public let id: Int
    public let name: String
    public let musicBrainzId: String
    public let images: [ArtistImage]
    /// The background chosen as the primary one; `nil` when none is chosen and the first is used.
    public let primaryBackgroundId: Int?
    /// The image chosen as the primary one; `nil` when none is chosen and the first is used.
    public let primaryImageId: Int?
    public let createdAt: Date
    public let updatedAt: Date

    public var hasBackground: Bool {
        has(.background)
    }

    public var hasImage: Bool {
        has(.image)
    }

    public var hasThumbnail: Bool {
        has(.thumbnail)
    }

    public var hasLogo: Bool {
        has(.logo)
    }

    public var discogsURL: URL? {
        URL(string: "https://discogs.com/artist/\(id)")
    }



    // MARK: - Construction

    public init(
        id: Int,
        name: String,
        musicBrainzId: String,
        images: [ArtistImage],
        primaryBackgroundId: Int?,
        primaryImageId: Int?,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.musicBrainzId = musicBrainzId
        self.images = images
        self.primaryBackgroundId = primaryBackgroundId
        self.primaryImageId = primaryImageId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }



    // MARK: - Functions

    public func images(of kind: ArtistImage.Kind) -> [ArtistImage] {
        images.filter{ $0.kind == kind }
    }



    // MARK: - Private Functions

    private func has(_ kind: ArtistImage.Kind) -> Bool {
        images.contains{ $0.kind == kind }
    }
}
