//
//  Item.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 31/01/2025.
//

import Foundation

public struct Item: Codable, Hashable, Identifiable, Sendable, Comparable {

    // MARK: - Types

    /// Tells the items of a queue apart: playlist entries by entry, as a playlist can hold the same item
    /// more than once, other items by item.
    public enum QueueIdentity: Hashable, Sendable {
        case entry(Int)
        case item(Int)
    }



    // MARK: - Private Properties
    
    private var sortIndex: Int {
        (disc ?? 0) * 1000 + (track ?? 0)
    }
    
    

    // MARK: - Properties
    
    public let id: Int
    public private(set) var entryId: Int?
    public let track: Int?
    public let disc: Int?
    public let title: String
    public let artist: String
    public let duration: Duration
    public let format: String
    public let bitrate: Int
    public let sampleRate: Int
    public let genre: String?
    public let lyricist: String?
    public let composer: String?
    public let comments: String?
    public let musicBrainzId: String?
    public let albumId: Int?
    /// The beets album type, for example "dj-mix", or empty when it has none. `nil` when unknown
    /// (a download made before it was stored).
    public let albumType: String?
    public let addedAt: Date?
    /// The artist's Discogs id, see `Artist`. `nil` when it has none, or when unknown (a download made
    /// before it was stored).
    public let discogsArtistId: Int?
    private(set) var offlineFilename: String?
    
    public var durationDescription: String {
        duration.formatted(Duration.TimeFormatStyle(pattern: (duration.seconds / 60) >= 60 ? .hourMinuteSecond : .minuteSecond))
    }
    
    public var offlineURL: URL? {
        guard let offlineFilename, let offlineItemsPath = URL.offlineItemsPath else { return nil }
        
        return offlineItemsPath.appendingPathComponent(offlineFilename)
    }
    
    public var isOfflineAvailable: Bool {
        offlineURL != nil
    }

    public var queueIdentity: QueueIdentity {
        entryId.map{ .entry($0) } ?? .item(id)
    }
    
    
    
    // MARK: - Construction
    
    public init(
        id: Int,
        entryId: Int?,
        track: Int?,
        disc: Int?,
        title: String,
        artist: String,
        duration: Duration,
        format: String,
        bitrate: Int,
        sampleRate: Int,
        genre: String?,
        lyricist: String?,
        composer: String?,
        comments: String?,
        musicBrainzId: String?,
        albumId: Int?,
        offlineFilename: String?,
        albumType: String? = nil,
        addedAt: Date? = nil,
        discogsArtistId: Int? = nil
    ) {
        self.id = id
        self.entryId = entryId
        self.track = track
        self.disc = disc
        self.title = title
        self.artist = artist
        self.duration = duration
        self.format = format
        self.bitrate = bitrate
        self.sampleRate = sampleRate
        self.genre = genre
        self.lyricist = lyricist
        self.composer = composer
        self.comments = comments
        self.musicBrainzId = musicBrainzId
        self.albumId = albumId
        self.offlineFilename = offlineFilename
        self.albumType = albumType
        self.addedAt = addedAt
        self.discogsArtistId = discogsArtistId
    }
    
    init(_ response: ItemResponse, entryId: Int? = nil) {
        id = response.id
        self.entryId = entryId
        track = response.track
        disc = response.disc
        title = response.title
        artist = response.artist
        duration = .seconds(response.length)
        format = response.format
        bitrate = response.bitrate
        sampleRate = response.sampleRate
        genre = response.genre
        lyricist = response.lyricist
        composer = response.composer
        comments = response.comments
        musicBrainzId = response.musicBrainzId
        albumId = response.albumId
        albumType = response.albumType
        addedAt = response.added.map{ Date(timeIntervalSince1970: $0) }
        discogsArtistId = response.discogsArtistId
        offlineFilename = nil
    }
    
    init(_ offlineItem: OfflineItem, entryId: Int? = nil) {
        id = offlineItem.id
        self.entryId = entryId
        track = offlineItem.track
        disc = offlineItem.disc
        title = offlineItem.title
        artist = offlineItem.artist
        duration = .seconds(offlineItem.duration)
        format = offlineItem.format
        bitrate = offlineItem.bitrate
        sampleRate = offlineItem.sampleRate
        genre = offlineItem.genre
        lyricist = offlineItem.lyricist
        composer = offlineItem.composer
        comments = offlineItem.comments
        musicBrainzId = offlineItem.musicBrainzId
        albumId = offlineItem.albumId
        albumType = offlineItem.albumType
        addedAt = offlineItem.addedAt
        discogsArtistId = offlineItem.discogsArtistId
        offlineFilename = offlineItem.filename
    }
    
    
    
    // MARK: - Functions
    
    mutating func fileRemoved() {
        offlineFilename = nil
    }
    
    /// This (server) item, marked as available offline when `offlineItem` (its stored version) is given.
    func availableOffline(as offlineItem: Item?) -> Item {
        var item = self
        item.offlineFilename = offlineItem?.offlineFilename
        return item
    }
    
    /// This item as the given playlist entry, or as no entry when `entryId` is `nil`.
    func asEntry(_ entryId: Int?) -> Item {
        var item = self
        item.entryId = entryId
        return item
    }

    /// Whether the item matches the filter, the way the server applies it.
    /// Items with an unknown album type only match no filter.
    func matches(_ filter: SingletonFilter?) -> Bool {
        guard let filter else { return true }
        guard let albumType else { return false }
        
        switch filter {
        case .uncategorized:
            return albumType.isEmpty
        case .djmix:
            return albumType.localizedCaseInsensitiveContains(filter.rawValue)
        }
    }
    
    
    // MARK: Comparable Functions
    
    public static func < (lhs: Item, rhs: Item) -> Bool {
        lhs.sortIndex < rhs.sortIndex
    }
}
