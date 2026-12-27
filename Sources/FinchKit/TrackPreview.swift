//
//  TrackPreview.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 27/12/2026.
//

import Foundation

/// A song with a link to a preview of about 30 seconds, an MP3 on Deezer that's played from there.
public struct TrackPreview: Codable, Identifiable, Hashable, Sendable {
    
    // MARK: - Types
    
    enum CodingKeys: String, CodingKey {
        case title
        case durationSeconds = "duration"
        case previewURL = "preview_url"
    }
    
    
    
    // MARK: - Private Properties
    
    private let durationSeconds: Int
    
    
    
    // MARK: - Properties
    
    public let title: String
    public let previewURL: URL
    
    /// The length of the whole song, not of the preview.
    public var duration: Duration {
        .seconds(durationSeconds)
    }
    
    
    // MARK: Identifiable Properties
    
    /// The title: the preview links change each time they're fetched.
    public var id: String {
        title
    }
    
    
    
    // MARK: - Construction
    
    public init(title: String, duration: Duration, previewURL: URL) {
        self.title = title
        self.durationSeconds = Int(duration.components.seconds)
        self.previewURL = previewURL
    }
}
