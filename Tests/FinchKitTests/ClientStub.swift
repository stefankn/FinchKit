//
//  ClientStub.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
@testable import FinchKit

/// A `Client` for tests: `streamURL(for:)` counts its calls and returns the item's URL in `streamURLs`,
/// or `streamURL`; every other function isn't expected to be called.
actor ClientStub: Client {

    // MARK: - Properties

    let url: URL? = URL(string: "http://localhost:25520")
    let streamURL: URL
    let streamURLs: [Item.ID: URL]

    private(set) var streamURLRequests: [Item.ID] = []



    // MARK: - Construction

    /// - Parameters:
    ///   - streamURL: Defaults to a file that doesn't exist, so downloads fail without network or disk access.
    ///   - streamURLs: Stream URLs of specific items, for example local files that download successfully.
    init(streamURL: URL = URL(filePath: "/nonexistent/finch-client-stub.flac"), streamURLs: [Item.ID: URL] = [:]) {
        self.streamURL = streamURL
        self.streamURLs = streamURLs
    }



    // MARK: - Functions

    func streamURL(for item: Item) throws -> URL {
        streamURLRequests.append(item.id)
        return streamURLs[item.id] ?? streamURL
    }

    func connect(to url: URL) async throws { unexpectedCall() }
    func disconnect() { unexpectedCall() }
    func getAlbums(filter: AlbumFilter, sorting: Sorting, limit: Int, source: LibrarySource) async throws -> Pager<Album, AlbumFilter> { unexpectedCall() }
    func getAlbum(for id: Int) async throws -> Album { unexpectedCall() }
    func getAlbums(artistId: Int, sorting: Sorting, source: LibrarySource) async throws -> [Album] { unexpectedCall() }
    func getNextPage(_ pager: Pager<Album, AlbumFilter>) async throws -> Pager<Album, AlbumFilter> { unexpectedCall() }
    func getItems(for album: Album) async throws -> [Item] { unexpectedCall() }
    func getEntries(for playlist: Playlist) async throws -> [PlaylistEntry] { unexpectedCall() }
    func getSingletons(filter: SingletonFilter?, sorting: Sorting, limit: Int, source: LibrarySource) async throws -> Pager<Item, SingletonFilter> { unexpectedCall() }
    func getNextPage(_ pager: Pager<Item, SingletonFilter>) async throws -> Pager<Item, SingletonFilter> { unexpectedCall() }
    func getSingletons(artistId: Int, sorting: Sorting, source: LibrarySource) async throws -> [Item] { unexpectedCall() }
    func getArtist(id: Int) async throws -> Artist? { unexpectedCall() }
    func artistBackgroundURL(for artist: Artist) -> URL? { unexpectedCall() }
    func artistImageURL(for artist: Artist) -> URL? { unexpectedCall() }
    func artistThumbnailURL(for artist: Artist) -> URL? { unexpectedCall() }
    func artistLogoURL(for artist: Artist) -> URL? { unexpectedCall() }
    func getSimilarArtists(artistId: Int) async throws -> [SimilarArtist] { unexpectedCall() }
    func similarArtistThumbnailURL(for artist: SimilarArtist) -> URL? { unexpectedCall() }
    func getPreviews(for artist: SimilarArtist) async throws -> ArtistPreviews? { unexpectedCall() }
    func path(for album: Album) async throws -> String { unexpectedCall() }
    func delete(_ album: Album, deleteFiles: Bool) async throws { unexpectedCall() }
    func artworkURL(for album: Album) -> URL? { unexpectedCall() }
    func artworkThumbnailURL(for album: Album) -> URL? { unexpectedCall() }
    func getStats() async throws -> Stats { unexpectedCall() }
    func getPlaylists() async throws -> [Playlist] { unexpectedCall() }
    func getPlaylist(for id: Int) async throws -> Playlist { unexpectedCall() }
    func createPlaylist(name: String, description: String?, items: [Item]?) async throws -> Playlist { unexpectedCall() }
    func uploadArtwork(_ imageData: Data, for playlist: Playlist) async throws -> Playlist { unexpectedCall() }
    func removeArtwork(for playlist: Playlist) async throws -> Playlist { unexpectedCall() }
    func artworkURL(for playlist: Playlist) -> URL? { unexpectedCall() }
    func delete(_ playlist: Playlist) async throws { unexpectedCall() }
    func add(_ items: [Item], to playlist: Playlist) async throws -> [PlaylistEntry] { unexpectedCall() }
    func delete(_ entry: PlaylistEntry, from playlist: Playlist) async throws { unexpectedCall() }
    func update(_ item: Item, artist: String, title: String) async throws -> Item { unexpectedCall() }
    func update(_ album: Album, artist: String, title: String, type: String, artworkPath: String?) async throws -> Album { unexpectedCall() }
    func delete(_ item: Item) async throws { unexpectedCall() }



    // MARK: - Private Functions

    private nonisolated func unexpectedCall(_ function: StaticString = #function) -> Never {
        fatalError("ClientStub: unexpected call to \(function)")
    }
}
