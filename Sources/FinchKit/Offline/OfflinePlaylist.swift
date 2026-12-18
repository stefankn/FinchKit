//
//  OfflinePlaylist.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import SwiftData

/// The last known version of a playlist, so it can be shown in offline mode with its downloaded tracks.
@Model final class OfflinePlaylist {

    // MARK: - Types

    /// A playlist entry without its track: the track comes from the downloads.
    struct Entry: Codable {
        let id: Int
        let index: Int
        let createdAt: Date
        let itemId: Int
    }



    // MARK: - Properties

    @Attribute(.unique) var id: Int

    var name: String
    var details: String?
    var isArtworkAvailable: Bool
    var createdAt: Date
    var updatedAt: Date

    /// The encoded entries, or `nil` when they were never loaded.
    var entriesData: Data?

    var entries: [Entry]? {
        get { entriesData.flatMap{ try? JSONDecoder().decode([Entry].self, from: $0) } }
        set { entriesData = newValue.flatMap{ try? JSONEncoder().encode($0) } }
    }

    var playlist: Playlist {
        Playlist(id: id, name: name, description: details, isArtworkAvailable: isArtworkAvailable, createdAt: createdAt, updatedAt: updatedAt)
    }



    // MARK: - Construction

    init(_ playlist: Playlist) {
        id = playlist.id
        name = playlist.name
        details = playlist.description
        isArtworkAvailable = playlist.isArtworkAvailable
        createdAt = playlist.createdAt
        updatedAt = playlist.updatedAt
    }



    // MARK: - Functions

    func update(from playlist: Playlist) {
        set(\.name, to: playlist.name)
        set(\.details, to: playlist.description)
        set(\.isArtworkAvailable, to: playlist.isArtworkAvailable)
        set(\.createdAt, to: playlist.createdAt)
        set(\.updatedAt, to: playlist.updatedAt)
    }
}

extension OfflinePlaylist.Entry {

    // MARK: - Construction

    init(_ entry: PlaylistEntry) {
        self.init(id: entry.id, index: entry.index, createdAt: entry.createdAt, itemId: entry.item.id)
    }
}
