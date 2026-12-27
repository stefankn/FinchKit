//
//  ArtistTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 27/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

/// Artists decode from the server's JSON, and an artist's albums and items are grouped and stored like the server lists them.
struct ArtistTests {

    // MARK: - Functions

    // MARK: Album filter by type

    @Test(arguments: [
        ("Album", AlbumFilter.album),
        ("LP", .album),
        ("album", .album),
        ("EP", .ep),
        ("ep", .ep),
        ("Single", .single),
        ("Maxi-Single", .single),
        ("Compilation", .compilation),
        ("compilation", .compilation),
        ("Mixed", .compilation),
        ("Album, Compilation", .compilation),
        ("", .album),
        ("Bootleg", .album)
    ])
    func albumTypeMapsToFilter(type: String, expectedFilter: AlbumFilter) {
        #expect(AlbumFilter(type: type) == expectedFilter)
    }


    // MARK: Decoding

    @Test func artistDecodes() throws {
        let json = """
        {
            "id": 1234,
            "name": "Autechre",
            "musicbrainz_id": "410c9baf-5469-44f6-9852-826524b80c61",
            "images": [
                { "id": 1, "type": "background", "source": "provider" },
                { "id": 2, "type": "logo", "source": "provider" },
                { "id": 3, "type": "background", "source": "upload" }
            ],
            "primary_background_id": 3,
            "primary_image_id": null,
            "created_at": "2026-12-01T10:00:00Z",
            "updated_at": "2026-12-02T10:00:00Z"
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let artist = try decoder.decode(Artist.self, from: Data(json.utf8))

        #expect(artist.id == 1234)
        #expect(artist.name == "Autechre")
        #expect(artist.images.map(\.id) == [1, 2, 3])
        #expect(artist.images(of: .background).map(\.source) == [.provider, .upload])
        #expect(artist.primaryBackgroundId == 3)
        #expect(artist.primaryImageId == nil)
        #expect(artist.hasBackground)
        #expect(artist.hasLogo)
        #expect(!artist.hasImage)
        #expect(!artist.hasThumbnail)
        #expect(artist.discogsURL == URL(string: "https://discogs.com/artist/1234"))
    }

    @Test(arguments: [
        (#", "discogs_artist_id": 42"#, 42),
        ("", nil)
    ] as [(String, Int?)])
    func itemDecodesArtistId(field: String, expectedId: Int?) throws {
        let json = """
        {
            "id": 1, "title": "Track", "artist": "Artist", "length": 180, "format": "FLAC",
            "bitrate": 1000, "sample_rate": 44100\(field)
        }
        """

        let item = Item(try JSONDecoder().decode(ItemResponse.self, from: Data(json.utf8)))

        #expect(item.discogsArtistId == expectedId)
    }


    @Test func similarArtistsDecode() throws {
        let json = """
        [
            {
                "name": "Autechre",
                "musicbrainz_id": "410c9baf-5469-44f6-9852-826524b80c61",
                "match": 1,
                "url": "https://musicbrainz.org/artist/410c9baf-5469-44f6-9852-826524b80c61",
                "discogs_artist_id": 12
            },
            {
                "name": "Unknown",
                "musicbrainz_id": null,
                "match": 0.4,
                "url": "https://www.last.fm/music/Unknown",
                "discogs_artist_id": null
            }
        ]
        """

        let artists = try JSONDecoder().decode([SimilarArtist].self, from: Data(json.utf8))

        #expect(artists.map(\.id) == ["410c9baf-5469-44f6-9852-826524b80c61", "Unknown"])
        #expect(artists.map(\.isInLibrary) == [true, false])
        #expect(artists[1].match == 0.4)
        #expect(artists[1].url.host() == "www.last.fm")
    }


    @Test func artistPreviewsDecode() throws {
        let json = """
        {
            "artist": "Feist",
            "url": "https://www.deezer.com/artist/644",
            "matched_by": "name",
            "expires_at": "2026-12-27T10:15:00Z",
            "tracks": [
                { "title": "My Moon My Man", "duration": 228, "preview_url": "https://cdn.example.com/1.mp3" }
            ]
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let previews = try decoder.decode(ArtistPreviews.self, from: Data(json.utf8))

        #expect(previews.matchedBy == .name)
        #expect(previews.url == URL(string: "https://www.deezer.com/artist/644"))
        #expect(previews.tracks.map(\.title) == ["My Moon My Man"])
        #expect(previews.tracks.first?.duration == .seconds(228))
        #expect(previews.tracks.first?.previewURL == URL(string: "https://cdn.example.com/1.mp3"))

        let expiresAt = try #require(previews.expiresAt)
        #expect(!previews.isExpired(at: expiresAt.addingTimeInterval(-60)))
        #expect(previews.isExpired(at: expiresAt.addingTimeInterval(-5)))
        #expect(previews.isExpired(at: expiresAt.addingTimeInterval(60)))
    }

    @Test func artistPreviewsOfUnknownArtistDecode() throws {
        let json = """
        { "artist": "Unknown", "url": null, "matched_by": null, "expires_at": null, "tracks": [] }
        """

        let previews = try JSONDecoder().decode(ArtistPreviews.self, from: Data(json.utf8))

        #expect(previews.url == nil)
        #expect(previews.matchedBy == nil)
        #expect(previews.tracks.isEmpty)
        #expect(!previews.isExpired())
    }


    // MARK: Offline

    @Test func offlineAlbumsOfArtistAreListedByType() async throws {
        let store = Store(inMemory: true)
        let now = Date()
        try await store.createOfflineAlbum(for: .fixture(id: 1, type: "Album", addedAt: now, discogsArtistId: 7))
        // Downloaded from the albums tab, listed by its type.
        try await store.createOfflineAlbum(for: .fixture(id: 2, filter: .album, type: "EP", addedAt: now + 1, discogsArtistId: 7))
        try await store.createOfflineAlbum(for: .fixture(id: 3, type: "Album", addedAt: now + 2, discogsArtistId: 8))
        try await store.createOfflineAlbum(for: .fixture(id: 4, type: "Album", addedAt: now + 3))

        let albums = try await store.getOfflineAlbums(artistId: 7, sorting: .added)

        #expect(albums.map(\.id) == [1, 2])
        #expect(albums.map(\.filter) == [.album, .ep])
    }

    @Test func offlineSinglesOfArtistLeaveOutAlbumItems() async throws {
        let store = Store(inMemory: true)
        _ = try await store.createOfflineItem(for: .fixture(id: 1, albumId: nil, discogsArtistId: 7), filename: "1.flac")
        _ = try await store.createOfflineItem(for: .fixture(id: 2, albumId: nil, discogsArtistId: 8), filename: "2.flac")
        _ = try await store.createOfflineItem(for: .fixture(id: 3, albumId: nil), filename: "3.flac")

        #expect(try await store.getOfflineSingletons(artistId: 7).map(\.id) == [1])
    }

    @Test func refreshStoresArtistIdAndKeepsItWhenUnknown() async throws {
        let store = Store(inMemory: true)
        _ = try await store.createOfflineItem(for: .fixture(id: 1, albumId: nil), filename: "1.flac")

        try await store.refresh(from: [.fixture(id: 1, albumId: nil, discogsArtistId: 7)])
        #expect(try await store.getOfflineSingletons(artistId: 7).map(\.id) == [1])

        // An older server doesn't send it.
        try await store.refresh(from: [.fixture(id: 1, albumId: nil)])
        #expect(try await store.getOfflineSingletons(artistId: 7).map(\.id) == [1])
    }

    @Test func offlineModeUsesStoredArtistLists() async throws {
        let store = Store(inMemory: true)
        try await store.createOfflineAlbum(for: .fixture(id: 1, type: "Single", discogsArtistId: 7))
        _ = try await store.createOfflineItem(for: .fixture(id: 2, albumId: nil, discogsArtistId: 7), filename: "2.flac")
        let client = FinchClient(store: store, offlineState: OfflineState(isOffline: true), offlineArtwork: nil)

        #expect(try await client.getAlbums(artistId: 7, sorting: .added).map(\.filter) == [.single])
        #expect(try await client.getSingletons(artistId: 7, sorting: .added).map(\.id) == [2])
        await #expect(throws: APIError.self) { try await client.getArtist(id: 7) }
        await #expect(throws: APIError.self) { try await client.getSimilarArtists(artistId: 7) }
        await #expect(throws: APIError.self) {
            try await client.getPreviews(for: SimilarArtist(name: "A", musicBrainzId: "410c9baf-5469-44f6-9852-826524b80c61", match: 1, url: URL(string: "https://musicbrainz.org")!, discogsArtistId: nil))
        }
    }

    @Test func artistImageURLsAreNilWithoutImagesOrOffline() async {
        let artist = Artist(
            id: 7,
            name: "Artist",
            musicBrainzId: "",
            images: [.init(id: 1, kind: .logo, source: .provider)],
            primaryBackgroundId: nil,
            primaryImageId: nil,
            createdAt: Date(),
            updatedAt: Date()
        )
        let offlineClient = FinchClient(store: Store(inMemory: true), offlineState: OfflineState(isOffline: true), offlineArtwork: nil)

        #expect(await offlineClient.artistLogoURL(for: artist) == nil)
        #expect(await offlineClient.artistBackgroundURL(for: artist) == nil)
    }
}
