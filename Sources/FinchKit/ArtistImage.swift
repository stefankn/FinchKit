//
//  ArtistImage.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 27/12/2026.
//

import Foundation

public struct ArtistImage: Codable, Identifiable, Hashable, Sendable {

    // MARK: - Types

    enum CodingKeys: String, CodingKey {
        case id
        case kind = "type"
        case source
    }

    /// What the image shows.
    public enum Kind: String, Codable, Sendable {
        case background
        case image
        case thumbnail
        case logo
    }

    /// Where the image came from. Only uploaded backgrounds can be deleted.
    public enum Source: String, Codable, Sendable {
        case provider
        case upload
    }



    // MARK: - Properties

    public let id: Int
    public let kind: Kind
    public let source: Source



    // MARK: - Construction

    public init(id: Int, kind: Kind, source: Source) {
        self.id = id
        self.kind = kind
        self.source = source
    }
}
