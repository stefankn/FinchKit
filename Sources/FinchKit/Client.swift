//
//  Client.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 26/01/2025.
//

import Foundation

public protocol Client: Actor {
    
    // MARK: - Properties
    
    var url: URL? { get }
    
    
    // MARK: - Functions
    
    func connect(to url: URL) async throws
    func disconnect()
    func getAlbums(filter: AlbumFilter, sorting: Sorting, limit: Int, source: LibrarySource) async throws -> Pager<Album, AlbumFilter>
    func getAlbum(for id: Int) async throws -> Album
    
    /// All albums of an artist, each listed under the filter its type belongs to.
    func getAlbums(artistId: Int, sorting: Sorting, source: LibrarySource) async throws -> [Album]
    func getNextPage(_ pager: Pager<Album, AlbumFilter>) async throws -> Pager<Album, AlbumFilter>
    func getItems(for album: Album) async throws -> [Item]
    func getEntries(for playlist: Playlist) async throws -> [PlaylistEntry]
    func getSingletons(filter: SingletonFilter?, sorting: Sorting, limit: Int, source: LibrarySource) async throws -> Pager<Item, SingletonFilter>
    func getNextPage(_ pager: Pager<Item, SingletonFilter>) async throws -> Pager<Item, SingletonFilter>
    
    /// All items of an artist that aren't part of an album.
    func getSingletons(artistId: Int, sorting: Sorting, source: LibrarySource) async throws -> [Item]
    
    /// What the server knows about an artist, by Discogs artist id. `nil` when it has no information on the
    /// artist, or fetching artist information isn't configured. The first request for an artist can take a few
    /// seconds, as the server fetches it then.
    func getArtist(id: Int) async throws -> Artist?
    func artistBackgroundURL(for artist: Artist) -> URL?
    func artistImageURL(for artist: Artist) -> URL?
    func artistThumbnailURL(for artist: Artist) -> URL?
    func artistLogoURL(for artist: Artist) -> URL?
    
    /// The artists similar to an artist, by Discogs artist id, the best match first. Fetching them can take
    /// 10 seconds or more the first time; the server keeps the list for 30 days.
    func getSimilarArtists(artistId: Int) async throws -> [SimilarArtist]
    
    /// `nil` without a MusicBrainz id, or offline. The server fetches the thumbnail on the first request.
    func similarArtistThumbnailURL(for artist: SimilarArtist) -> URL?
    
    /// Previews of at most 5 of the most popular songs of a similar artist, `nil` for an artist without a
    /// MusicBrainz id. The first request for an artist can take 10 seconds or more. The links expire; fetch
    /// them again when `ArtistPreviews.isExpired(at:)`.
    func getPreviews(for artist: SimilarArtist) async throws -> ArtistPreviews?
    func path(for album: Album) async throws -> String
    func delete(_ album: Album, deleteFiles: Bool) async throws
    func artworkURL(for album: Album) -> URL?
    func artworkThumbnailURL(for album: Album) -> URL?
    func streamURL(for item: Item) throws -> URL
    func getStats() async throws -> Stats
    func getPlaylists() async throws -> [Playlist]
    func getPlaylist(for id: Int) async throws -> Playlist
    func createPlaylist(name: String, description: String?, items: [Item]?) async throws -> Playlist
    func uploadArtwork(_ imageData: Data, for playlist: Playlist) async throws -> Playlist
    func removeArtwork(for playlist: Playlist) async throws -> Playlist
    func artworkURL(for playlist: Playlist) -> URL?
    func delete(_ playlist: Playlist) async throws
    func add(_ items: [Item], to playlist: Playlist) async throws -> [PlaylistEntry]
    func delete(_ entry: PlaylistEntry, from playlist: Playlist) async throws
    func update(_ item: Item, artist: String, title: String) async throws -> Item
    func update(_ album: Album, artist: String, title: String, type: String, artworkPath: String?) async throws -> Album
    func delete(_ item: Item) async throws
}

public extension Client {

    // MARK: - Functions

    func getAlbums(filter: AlbumFilter, sorting: Sorting, limit: Int) async throws -> Pager<Album, AlbumFilter> {
        try await getAlbums(filter: filter, sorting: sorting, limit: limit, source: .automatic)
    }

    func getSingletons(filter: SingletonFilter?, sorting: Sorting, limit: Int) async throws -> Pager<Item, SingletonFilter> {
        try await getSingletons(filter: filter, sorting: sorting, limit: limit, source: .automatic)
    }

    func getAlbums(artistId: Int, sorting: Sorting) async throws -> [Album] {
        try await getAlbums(artistId: artistId, sorting: sorting, source: .automatic)
    }

    func getSingletons(artistId: Int, sorting: Sorting) async throws -> [Item] {
        try await getSingletons(artistId: artistId, sorting: sorting, source: .automatic)
    }
}
