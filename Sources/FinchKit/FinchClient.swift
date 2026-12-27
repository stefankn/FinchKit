//
//  FinchClient.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 26/01/2025.
//

import Foundation
import OSLog

public actor FinchClient: Client {
    
    // MARK: - Types
    
    typealias Parameters = [(name: String, value: CustomStringConvertible)]
    
    
    
    // MARK: - Private Properties
    
    /// The page size for lists of an artist, which are fetched in one request.
    private let artistListLimit = 500
    
    private let store: Store
    private let offlineArtwork: OfflineArtwork?
    
    /// Fetches covers of downloaded albums that aren't stored (yet), see `map(_:filter:)`.
    private var artworkTask: Task<Void, Never>?
    
    /// Refreshes the stored entries of every playlist in the background, see `getPlaylists()`.
    private var playlistsRefreshTask: Task<Void, Never>?
    private var playlistsRefreshedAt: Date?
    
    private let offlineState: OfflineState

    private var isOfflineModeEnabled: Bool {
        offlineState.isOffline
    }
    
    
    
    // MARK: - Properties
    
    // MARK: Client Properties
    
    public private(set) var url: URL? {
        didSet {
            if let url {
                UserDefaults.standard.set(url.absoluteString, for: .host)
            } else {
                UserDefaults.standard.remove(for: .host)
            }
        }
    }
    
    
    
    // MARK: - Construction
    
    /// - Parameters:
    ///   - offlineState: Whether to use downloaded content only, and where to report requests that didn't reach the server.
    ///   - offlineArtwork: Where the covers of downloaded albums are stored; tests pass a temporary folder.
    public init(store: Store, offlineState: OfflineState = OfflineState(), offlineArtwork: OfflineArtwork? = .default) {
        self.store = store
        self.offlineState = offlineState
        self.offlineArtwork = offlineArtwork
        
        guard let host = UserDefaults.standard.string(for: .host), let url = URL(string: host) else { return }
        
        self.url = url
    }
    
    
    
    // MARK: - Functions
    
    public func connect(to url: URL) async throws {
        do {
            self.url = url
            let _: Stats = try await get("/api/v1/stats", waitsForConnectivity: true)
        } catch {
            self.url = nil
            throw error
        }
    }

    public func disconnect() {
        url = nil
    }
    
    public func getAlbums(filter: AlbumFilter, sorting: Sorting, limit: Int, source: LibrarySource) async throws -> Pager<Album, AlbumFilter> {
        if isOfflineModeEnabled || source == .downloads {
            let offlineAlbums = try await store.getOfflineAlbums(filter: filter, sorting: sorting)
            return Pager(items: offlineAlbums, total: offlineAlbums.count, limit: offlineAlbums.count, page: 1, filter: filter, sorting: sorting)
        } else {
            var parameters = sorting.parameters

            parameters += [
                ("filter", filter.rawValue),
                ("per", limit),
                ("page", 1)
            ]
            
            let response: Response<AlbumResponse> = try await get("/api/v1/albums", parameters: parameters)
            
            return Pager(
                items: try await map(response.items, filter: filter),
                metadata: response.metadata,
                filter: filter,
                sorting: sorting
            )
        }
    }
    
    public func getAlbum(for id: Int) async throws -> Album {
        if isOfflineModeEnabled {
            guard let album = try await store.offlineAlbum(for: id) else { throw APIError.unavailableOffline }
            return album
        }
        
        let albumResponse: AlbumResponse = try await get("/api/v1/albums/\(id)")
        return Album(albumResponse, filter: .album)
    }
    
    public func getAlbums(artistId: Int, sorting: Sorting, source: LibrarySource) async throws -> [Album] {
        if isOfflineModeEnabled || source == .downloads {
            return try await store.getOfflineAlbums(artistId: artistId, sorting: sorting)
        }
        
        let parameters = sorting.parameters + [
            ("discogs_artist_id", artistId),
            ("per", artistListLimit),
            ("page", 1)
        ]
        
        let response: Response<AlbumResponse> = try await get("/api/v1/albums", parameters: parameters)
        
        return try await map(response.items, filter: nil)
    }
    
    public func getNextPage(_ pager: Pager<Album, AlbumFilter>) async throws -> Pager<Album, AlbumFilter> {
        // Offline lists are a single page.
        guard !isOfflineModeEnabled else { return pager }
        
        let response: Response<AlbumResponse> = try await get("/api/v1/albums", parameters: pager.nextPageParameters)
        
        return pager.nextPage(
            items: try await map(response.items, filter: pager.filter ?? .album),
            metadata: response.metadata
        )
    }
    
    public func getItems(for album: Album) async throws -> [Item] {
        if isOfflineModeEnabled {
            return try await store.items(for: album).sorted()
        } else {
            let items: [ItemResponse] = try await get("/api/v1/albums/\(album.id)/items")
            return try await map(items).sorted()
        }
    }
    
    /// Offline, only the entries whose track is downloaded.
    public func getEntries(for playlist: Playlist) async throws -> [PlaylistEntry] {
        if isOfflineModeEnabled {
            return try await store.offlineEntries(for: playlist)
        }
        
        let response: [PlaylistEntryResponse] = try await get("/api/v1/playlists/\(playlist.id)/entries")
        let entries = response.map(PlaylistEntry.init)
        
        await updateStoredPlaylists { try await $0.savePlaylist(playlist, entries: entries) }
        
        return entries
    }
    
    public func getSingletons(filter: SingletonFilter?, sorting: Sorting, limit: Int, source: LibrarySource) async throws -> Pager<Item, SingletonFilter> {
        if isOfflineModeEnabled || source == .downloads {
            let offlineItems = try await store.getOfflineSingletons(filter: filter, sorting: sorting)
            return Pager(items: offlineItems, total: offlineItems.count, limit: offlineItems.count, page: 1, filter: filter, sorting: sorting)
        } else {
            var parameters = sorting.parameters
            
            if let filter {
                parameters += [
                    ("filter", filter.rawValue)
                ]
            }
            
            parameters += [
                ("per", limit),
                ("page", 1)
            ]
            
            let response: Response<ItemResponse> = try await get("/api/v1/items", parameters: parameters)
            
            return Pager(
                items: try await map(response.items),
                metadata: response.metadata,
                filter: filter,
                sorting: sorting
            )
        }
    }
    
    public func getNextPage(_ pager: Pager<Item, SingletonFilter>) async throws -> Pager<Item, SingletonFilter> {
        // Offline lists are a single page.
        guard !isOfflineModeEnabled else { return pager }
        
        let response: Response<ItemResponse> = try await get("/api/v1/items", parameters: pager.nextPageParameters)
        
        return pager.nextPage(
            items: try await map(response.items),
            metadata: response.metadata
        )
    }
    
    public func getSingletons(artistId: Int, sorting: Sorting, source: LibrarySource) async throws -> [Item] {
        if isOfflineModeEnabled || source == .downloads {
            return try await store.getOfflineSingletons(artistId: artistId, sorting: sorting)
        }
        
        let parameters = sorting.parameters + [
            ("discogs_artist_id", artistId),
            ("per", artistListLimit),
            ("page", 1)
        ]
        
        let response: Response<ItemResponse> = try await get("/api/v1/items", parameters: parameters)
        
        return try await map(response.items)
    }
    
    public func getArtist(id: Int) async throws -> Artist? {
        guard !isOfflineModeEnabled else { throw APIError.unavailableOffline }
        
        do {
            let artist: Artist = try await get("/api/v1/artists/\(id)")
            return artist
        } catch APIError.notFound {
            return nil
        }
    }
    
    public func artistBackgroundURL(for artist: Artist) -> URL? {
        artistImageURL(for: artist, path: "background", isAvailable: artist.hasBackground)
    }
    
    public func artistImageURL(for artist: Artist) -> URL? {
        artistImageURL(for: artist, path: "image", isAvailable: artist.hasImage)
    }
    
    public func artistThumbnailURL(for artist: Artist) -> URL? {
        artistImageURL(for: artist, path: "thumbnail", isAvailable: artist.hasThumbnail)
    }
    
    public func artistLogoURL(for artist: Artist) -> URL? {
        artistImageURL(for: artist, path: "logo", isAvailable: artist.hasLogo)
    }
    
    public func getSimilarArtists(artistId: Int) async throws -> [SimilarArtist] {
        guard !isOfflineModeEnabled else { throw APIError.unavailableOffline }
        
        return try await get("/api/v1/artists/\(artistId)/similar")
    }
    
    public func getPreviews(for artist: SimilarArtist) async throws -> ArtistPreviews? {
        guard !isOfflineModeEnabled else { throw APIError.unavailableOffline }
        guard let musicBrainzId = artist.musicBrainzId else { return nil }
        
        let previews: ArtistPreviews = try await get("/api/v1/similar-artists/\(musicBrainzId)/previews")
        return previews
    }
    
    public func similarArtistThumbnailURL(for artist: SimilarArtist) -> URL? {
        guard let musicBrainzId = artist.musicBrainzId, !isOfflineModeEnabled else { return nil }
        
        return try? url(for: "/api/v1/similar-artists/\(musicBrainzId)/thumbnail")
    }
    
    public func path(for album: Album) async throws -> String {
        let response: AlbumPathResponse = try await get("/api/v1/albums/\(album.id)/path")
        return response.path
    }
    
    public func delete(_ album: Album, deleteFiles: Bool) async throws {
        try await delete("/api/v1/albums/\(album.id)", body: DeleteAlbum(deleteFiles: deleteFiles))
    }
    
    @discardableResult public func getStats() async throws -> Stats {
        try await get("/api/v1/stats")
    }
    
    /// Offline, the stored cover (a thumbnail) of a downloaded album.
    public func artworkURL(for album: Album) -> URL? {
        guard album.isArtworkAvailable else { return nil }
        
        if isOfflineModeEnabled, let storedURL = offlineArtwork?.url(for: album.id) {
            return storedURL
        }
        
        return try? url(for: "/api/v1/albums/\(album.id)/artwork")
    }
    
    /// Offline, the stored cover of a downloaded album.
    public func artworkThumbnailURL(for album: Album) -> URL? {
        guard album.isArtworkAvailable else { return nil }
        
        if isOfflineModeEnabled, let storedURL = offlineArtwork?.url(for: album.id) {
            return storedURL
        }
        
        return serverArtworkThumbnailURL(for: album)
    }
    
    public func artworkURL(for playlist: Playlist) -> URL? {
        guard playlist.isArtworkAvailable else { return nil }
        
        return try? url(for: "/api/v1/playlists/\(playlist.id)/artwork")
    }
    
    public func streamURL(for item: Item) throws -> URL {
        try url(for: "/api/v1/items/\(item.id)/stream")
    }
    
    /// Offline, only the playlists with downloaded tracks.
    public func getPlaylists() async throws -> [Playlist] {
        if isOfflineModeEnabled {
            return try await store.offlinePlaylists()
        }
        
        let playlists: [Playlist] = try await get("/api/v1/playlists")
        
        await updateStoredPlaylists { try await $0.savePlaylists(playlists) }
        refreshStoredEntries(of: playlists)
        
        return playlists
    }
    
    public func getPlaylist(for id: Int) async throws -> Playlist {
        if isOfflineModeEnabled {
            guard let playlist = try await store.offlinePlaylist(for: id) else { throw APIError.unavailableOffline }
            return playlist
        }
        
        let playlist: Playlist = try await get("/api/v1/playlists/\(id)")
        await updateStoredPlaylists { try await $0.savePlaylist(playlist) }
        
        return playlist
    }
    
    public func createPlaylist(name: String, description: String?, items: [Item]?) async throws -> Playlist {
        try requireOnline()
        
        let playlist: Playlist = try await post("/api/v1/playlists", body: CreatePlaylist(
            name: name,
            description: description,
            items: items?.map{ $0.id }
        ))
        
        // The entries aren't in the response: they're stored when the playlist is loaded.
        await updateStoredPlaylists { try await $0.savePlaylist(playlist) }
        
        return playlist
    }
    
    public func uploadArtwork(_ imageData: Data, for playlist: Playlist) async throws -> Playlist {
        try requireOnline()
        
        let artwork = try ArtworkImage(imageData)

        var request = try URLRequest(.put, url: url(for: "/api/v1/playlists/\(playlist.id)/artwork"))
        request.setValue(artwork.mimeType, forHTTPHeaderField: "Content-Type")
        request.httpBody = artwork.data

        let updatedPlaylist: Playlist = try await self.request(request)
        await updateStoredPlaylists { try await $0.savePlaylist(updatedPlaylist) }
        
        return updatedPlaylist
    }
    
    public func removeArtwork(for playlist: Playlist) async throws -> Playlist {
        try requireOnline()
        
        try await delete("/api/v1/playlists/\(playlist.id)/artwork") as Void
        return try await getPlaylist(for: playlist.id)
    }
    
    public func delete(_ playlist: Playlist) async throws {
        try requireOnline()
        
        try await delete("/api/v1/playlists/\(playlist.id)")
        await updateStoredPlaylists { try await $0.deletePlaylist(playlist) }
    }
    
    public func add(_ items: [Item], to playlist: Playlist) async throws -> [PlaylistEntry] {
        try requireOnline()
        
        let response: [PlaylistEntryResponse] = try await post("/api/v1/playlists/\(playlist.id)/entries", body: CreatePlaylistEntry(itemIds: items.map{ $0.id }))
        let entries = response.map(PlaylistEntry.init)
        
        await updateStoredPlaylists { try await $0.addEntries(entries, to: playlist) }
        
        return entries
    }
    
    public func delete(_ entry: PlaylistEntry, from playlist: Playlist) async throws {
        try requireOnline()
        
        try await delete("/api/v1/playlists/\(playlist.id)/entries", body: RemovePlaylistEntries(entryIds: [entry.id]))
        await updateStoredPlaylists { try await $0.removeEntry(entry, from: playlist) }
    }
    
    public func update(_ item: Item, artist: String, title: String) async throws -> Item {
        let response: ItemResponse = try await put("/api/v1/items/\(item.id)", body: UpdateItem(artist: artist, title: title))
        let updatedItem = Item(response, entryId: item.entryId)

        // Keep the offline copy in sync, and keep the item available offline.
        return try await store.updateOfflineItem(from: updatedItem) ?? updatedItem
    }

    public func update(_ album: Album, artist: String, title: String, type: String, artworkPath: String?) async throws -> Album {
        let response: AlbumResponse = try await put("/api/v1/albums/\(album.id)", body: UpdateAlbum(artist: artist, title: title, type: type, artworkPath: artworkPath))
        let updatedAlbum = Album(response, filter: album.filter)

        // Keep the offline copy in sync, and keep the album available offline.
        return try await store.updateOfflineAlbum(from: updatedAlbum) ?? updatedAlbum
    }
    
    public func delete(_ item: Item) async throws {
        try await delete("/api/v1/items/\(item.id)")
    }
    
    
    
    // MARK: - Private Functions
    
    /// The server's albums, marked when they're available offline. Also refreshes their stored versions.
    /// - Parameter filter: The filter they were fetched with; without one each is listed under the filter its type belongs to.
    private func map(_ items: [AlbumResponse], filter: AlbumFilter?) async throws -> [Album] {
        let albums = items.map{ Album($0, filter: filter ?? AlbumFilter(type: $0.type)) }
        let offlineAlbumIds = try await store.offlineAlbumIds(for: albums)
        
        if !offlineAlbumIds.isEmpty {
            var albumIdsWithChangedArtwork: Set<Album.ID> = []
            await refreshStoredVersions { albumIdsWithChangedArtwork = try await $0.refresh(from: albums) }
            
            offlineArtwork?.remove(for: Array(albumIdsWithChangedArtwork))
            fetchMissingArtwork(of: albums.filter{ offlineAlbumIds.contains($0.id) })
        }
        
        return albums.map{ $0.availableOffline(offlineAlbumIds.contains($0.id)) }
    }
    
    /// The server's items, marked when they're available offline. Also refreshes their stored versions.
    private func map(_ items: [ItemResponse]) async throws -> [Item] {
        let items = items.map{ Item($0) }
        let offlineItems = try await store.offlineItems(for: items)
        
        if !offlineItems.isEmpty {
            await refreshStoredVersions { try await $0.refresh(from: items) }
        }
        
        return items.map{ $0.availableOffline(as: offlineItems[$0.id]) }
    }
    
    /// An artist image on the server, `nil` when the artist has none of that kind, or offline (they aren't stored).
    private func artistImageURL(for artist: Artist, path: String, isAvailable: Bool) -> URL? {
        guard isAvailable, !isOfflineModeEnabled else { return nil }
        
        return try? url(for: "/api/v1/artists/\(artist.id)/\(path)")
    }
    
    private func serverArtworkThumbnailURL(for album: Album) -> URL? {
        guard album.isArtworkAvailable else { return nil }
        
        return try? url(for: "/api/v1/albums/\(album.id)/artwork/thumbnail")
    }
    
    /// Fetches the covers of downloaded albums that aren't stored, in the background: covers of albums
    /// downloaded before covers were stored, or whose cover changed. One at a time, after a previous run.
    private func fetchMissingArtwork(of albums: [Album]) {
        guard let offlineArtwork else { return }
        
        let missing = albums.compactMap { album in
            offlineArtwork.contains(album.id) ? nil : serverArtworkThumbnailURL(for: album).map{ (album.id, $0) }
        }
        
        guard !missing.isEmpty else { return }
        
        let previousTask = artworkTask
        artworkTask = Task {
            await previousTask?.value
            
            for (albumId, url) in missing where !offlineArtwork.contains(albumId) {
                do {
                    try await offlineArtwork.download(from: url, for: albumId)
                } catch {
                    Logger.network.error("Failed to download the cover of album \(albumId, privacy: .private): \(String(describing: error), privacy: .public)")
                }
            }
        }
    }
    
    private func requireOnline() throws {
        if isOfflineModeEnabled {
            throw APIError.unavailableOffline
        }
    }
    
    /// A failure only leaves the stored playlists out of date, so it doesn't fail the request.
    private func updateStoredPlaylists(_ update: (Store) async throws -> Void) async {
        do {
            try await update(store)
        } catch {
            Logger.network.error("Failed to update offline playlists: \(String(describing: error), privacy: .public)")
        }
    }
    
    /// Loads (and so stores) the entries of every playlist in the background, a few at a time, so playlists
    /// work offline without having been opened. Skipped when it ran in the last minute, as the playlists
    /// are loaded on several screens.
    private func refreshStoredEntries(of playlists: [Playlist]) {
        if let playlistsRefreshedAt, playlistsRefreshedAt.timeIntervalSinceNow > -60 { return }
        playlistsRefreshedAt = Date()
        
        playlistsRefreshTask?.cancel()
        playlistsRefreshTask = Task {
            await withTaskGroup(of: Void.self) { group in
                var remaining = playlists[...]
                
                func addNext() {
                    guard let playlist = remaining.popFirst() else { return }
                    group.addTask { _ = try? await self.getEntries(for: playlist) }
                }
                
                for _ in 0..<4 { addNext() }
                
                for await _ in group where !Task.isCancelled {
                    addNext()
                }
            }
        }
    }
    
    /// A failure to refresh only leaves the stored versions out of date, so it doesn't fail the list.
    private func refreshStoredVersions(_ refresh: (Store) async throws -> Void) async {
        do {
            try await refresh(store)
        } catch {
            Logger.network.error("Failed to refresh offline versions: \(String(describing: error), privacy: .public)")
        }
    }
    
    private func get<Response: Decodable>(_ path: String, parameters: Parameters? = nil, waitsForConnectivity: Bool = false) async throws -> Response {
        try await request(URLRequest(.get, url: url(for: path, parameters: parameters)), waitsForConnectivity: waitsForConnectivity)
    }
    
    private func post<Body: Encodable, Response: Decodable>(_ path: String, parameters: Parameters? = nil, body: Body) async throws -> Response {
        try await request(URLRequest(.post, url: url(for: path, parameters: parameters)), body: body)
    }
    
    private func post<Body: Encodable>(_ path: String, parameters: Parameters? = nil, body: Body) async throws {
        try await request(URLRequest(.post, url: url(for: path, parameters: parameters)), body: body)
    }
    
    private func post(_ path: String, parameters: Parameters? = nil) async throws {
        try await request(URLRequest(.post, url: url(for: path, parameters: parameters)))
    }
    
    private func put<Body: Encodable, Response: Decodable>(_ path: String, parameters: Parameters? = nil, body: Body) async throws -> Response {
        try await request(URLRequest(.put, url: url(for: path, parameters: parameters)), body: body)
    }
    
    private func delete<Body: Encodable>(_ path: String, parameters: Parameters? = nil, body: Body) async throws {
        try await request(URLRequest(.delete, url: url(for: path, parameters: parameters)), body: body)
    }
    
    private func delete<Response: Decodable>(_ path: String, parameters: Parameters? = nil) async throws -> Response {
        try await request(URLRequest(.delete, url: url(for: path, parameters: parameters)))
    }
    
    private func delete(_ path: String, parameters: Parameters? = nil) async throws {
        try await request(URLRequest(.delete, url: url(for: path, parameters: parameters)))
    }
    
    func request<Body: Encodable, Response: Decodable>(_ request: URLRequest, body: Body, waitsForConnectivity: Bool = false) async throws -> Response {
        var request = request
        
        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        return try await self.request(request, waitsForConnectivity: waitsForConnectivity)
    }
    
    private func request<Body: Encodable>(_ request: URLRequest, parameters: Parameters? = nil, body: Body, waitsForConnectivity: Bool = false) async throws {
        var request = request
        
        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        try await self.request(request, waitsForConnectivity: waitsForConnectivity)
    }
    
    func request<Response: Decodable>(_ request: URLRequest, waitsForConnectivity: Bool = false) async throws -> Response {
        let (data, _) = try await self.request(request, waitsForConnectivity: waitsForConnectivity)
        
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()

            if let timestamp = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: timestamp)
            }

            let string = try container.decode(String.self)
            guard let date = try? Date(string, strategy: .iso8601) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date: \(string)")
            }

            return date
        }

        return try decoder.decode(Response.self, from: data)
    }
    
    @discardableResult private func request(_ request: URLRequest, waitsForConnectivity: Bool = false) async throws -> (Data, URLResponse) {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = waitsForConnectivity
        let session = URLSession(configuration: configuration)
        
        do {
            let (data, response) = try await session.data(for: request)

            if let response = response as? HTTPURLResponse, !response.status.isSuccess {
                let message = String(data: data, encoding: .utf8)
                
                switch response.status {
                case .badRequest:
                    throw APIError.badRequest(message)
                case .notFound:
                    throw APIError.notFound
                case .contentTooLarge:
                    throw APIError.imageTooLarge
                default:
                    throw APIError.failure(response.status, data)
                }
            }
            
            return (data, response)
        } catch let error as URLError where error.isServerUnreachable {
            offlineState.reportConnectionFailure()
            throw error
        }
    }
    
    private func url(for path: String, parameters: Parameters? = nil) throws -> URL {
        if let baseURL = self.url, let url = URL(string: path, relativeTo: baseURL) {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
            if let parameters {
                let queryItems = (components?.queryItems ?? []) + parameters.map{ URLQueryItem(name: $0.name, value: $0.value.description) }
                components?.queryItems = queryItems
            }
            
            if let url = components?.url {
                return url
            } else {
                throw URLError(.badURL)
            }
        } else {
            throw URLError(.badURL)
        }
    }
}
