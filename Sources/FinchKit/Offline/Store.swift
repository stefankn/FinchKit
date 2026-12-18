//
//  Store.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 31/01/2025.
//

import Foundation
import SwiftData

public actor Store {

    // MARK: - Types

    public enum StoreError: Error {
        case albumNotFound
    }



    // MARK: - Properties

    public let container: ModelContainer



    // MARK: - Construction

    public init(inMemory: Bool = false) {
        let configuration = ModelConfiguration(for: OfflineItem.self, isStoredInMemoryOnly: inMemory)
        
        do {
            container = try ModelContainer(for: OfflineItem.self, configurations: configuration)
            
            if let url = container.configurations.first?.url {
                print("Store URL: \(url)")
            }
        } catch {
            fatalError("Failed to create container, \(error)")
        }
    }
    
    
    
    // MARK: - Functions
    
    func getOfflineAlbums(filter: AlbumFilter, sorting: Sorting = .added) throws -> [Album] {
        let context = ModelContext(container)
        let filterRawValue = filter.rawValue
        
        let offlineAlbums = try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ $0.filter == filterRawValue }))
        return sorting.sort(offlineAlbums.map(Album.init), title: \.title, artist: \.artist, addedAt: { $0.addedAt })
    }
    
    func items(for album: Album) throws -> [Item] {
        let context = ModelContext(container)
        let albumId = album.id
        
        let offlineItems = try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.albumId == albumId }))
        return offlineItems.map{ Item($0) }
    }
    
    /// - Parameter filter: Applied like the server does; `nil` returns every download without an album.
    func getOfflineSingletons(filter: SingletonFilter? = nil, sorting: Sorting = .added) throws -> [Item] {
        let context = ModelContext(container)
        
        let offlineItems = try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.albumId == nil }))
        let items = offlineItems.map{ Item($0) }.filter{ $0.matches(filter) }
        
        return sorting.sort(items, title: \.title, artist: \.artist, addedAt: { $0.addedAt })
    }
    
    /// The stored versions of the items, by ID.
    func offlineItems(for items: [Item]) throws -> [Item.ID: Item] {
        let context = ModelContext(container)
        let itemIds = items.map(\.id)
        
        let offlineItems = try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ itemIds.contains($0.id) }))
        return Dictionary(offlineItems.map{ ($0.id, Item($0)) }, uniquingKeysWith: { first, _ in first })
    }
    
    /// The IDs of the albums that are stored.
    func offlineAlbumIds(for albums: [Album]) throws -> Set<Album.ID> {
        let context = ModelContext(container)
        let albumIds = albums.map(\.id)
        
        return Set(try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ albumIds.contains($0.id) })).map(\.id))
    }
    
    func isAvailableOffline(_ item: Item) throws -> Bool {
        let context = ModelContext(container)
        let itemId = item.id
        
        return try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.id == itemId })).first != nil
    }

    /// The stored offline version of the item, or `nil` when it isn't available offline.
    func offlineItem(for item: Item) throws -> Item? {
        let context = ModelContext(container)
        let itemId = item.id

        return try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.id == itemId })).first.map{ Item($0, entryId: item.entryId) }
    }

    func isAvailableOffline(_ album: Album) throws -> Bool {
        let context = ModelContext(container)
        let albumId = album.id
        
        return try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ $0.id == albumId })).first != nil
    }
    
    /// Deletes the offline item and returns its filename, or `nil` when the item wasn't stored.
    /// When it was the last item of its album, the album is deleted too, unless `keepsEmptyAlbum` is set
    /// (for example because other items of the album are still downloading).
    @discardableResult func deleteOfflineItem(for item: Item, keepsEmptyAlbum: Bool = false) throws -> String? {
        let context = ModelContext(container)
        let itemId = item.id

        guard let offlineItem = try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.id == itemId })).first else { return nil }

        let filename = offlineItem.filename

        if !keepsEmptyAlbum, let album = offlineItem.album, album.items?.count ?? 0 < 2 {
            context.delete(album)
        } else {
            context.delete(offlineItem)
        }

        try context.save()

        return filename
    }

    /// Deletes the offline album and all of its items, and returns the filenames of the deleted items.
    /// Items that reference the album by id but lost their relationship are deleted as well.
    @discardableResult func deleteOfflineAlbum(for album: Album) throws -> [String] {
        let context = ModelContext(container)
        let albumId = album.id

        let offlineItems = try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.albumId == albumId }))
        let filenames = offlineItems.map(\.filename)

        offlineItems.forEach(context.delete)

        if let offlineAlbum = try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ $0.id == albumId })).first {
            context.delete(offlineAlbum)
        }

        try context.save()

        return filenames
    }

    /// Deletes the offline album when it has no items.
    func deleteOfflineAlbumIfEmpty(_ album: Album) throws {
        let context = ModelContext(container)
        let albumId = album.id

        guard
            let offlineAlbum = try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ $0.id == albumId })).first,
            offlineAlbum.items?.isEmpty ?? true
        else { return }

        context.delete(offlineAlbum)
        try context.save()
    }

    /// Stores the downloaded item. Throws `StoreError.albumNotFound` when the item belongs to an album
    /// that isn't stored (anymore), so no item is stored without its album.
    func createOfflineItem(for item: Item, filename: String) throws -> Item {
        let context = ModelContext(container)
        var offlineAlbum: OfflineAlbum?

        if let albumId = item.albumId {
            offlineAlbum = try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ $0.id == albumId })).first

            if offlineAlbum == nil {
                throw StoreError.albumNotFound
            }
        }
        
        let offlineItem = OfflineItem(item, filename: filename, album: offlineAlbum)
 
        context.insert(offlineItem)
        try context.save()
        
        return Item(offlineItem)
    }
    
    @discardableResult func createOfflineAlbum(for album: Album) throws -> Album {
        let context = ModelContext(container)
        let offlineAlbum = OfflineAlbum(album)

        context.insert(offlineAlbum)
        try context.save()

        return Album(offlineAlbum)
    }

    /// Removes records that can't be used: items whose file isn't in `existingFilenames`, items whose album
    /// is gone, and albums without items. Returns the filenames of the remaining items.
    func cleanUp(keepingFilenames existingFilenames: Set<String>) throws -> Set<String> {
        let context = ModelContext(container)

        var deletedItemIds: Set<Int> = []
        for offlineItem in try context.fetch(FetchDescriptor<OfflineItem>()) {
            let isFileMissing = !existingFilenames.contains(offlineItem.filename)
            let isAlbumMissing = offlineItem.albumId != nil && offlineItem.album == nil

            if isFileMissing || isAlbumMissing {
                deletedItemIds.insert(offlineItem.id)
                context.delete(offlineItem)
            }
        }

        for offlineAlbum in try context.fetch(FetchDescriptor<OfflineAlbum>()) {
            let hasItems = offlineAlbum.items?.contains{ !deletedItemIds.contains($0.id) } ?? false

            if !hasItems {
                context.delete(offlineAlbum)
            }
        }

        try context.save()

        return Set(try context.fetch(FetchDescriptor<OfflineItem>()).map(\.filename))
    }

    /// Copies the editable fields of the (edited) item into its offline copy.
    /// Returns the updated offline item, or `nil` when the item isn't stored.
    func updateOfflineItem(from item: Item) throws -> Item? {
        let context = ModelContext(container)
        let itemId = item.id

        guard let offlineItem = try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.id == itemId })).first else { return nil }

        offlineItem.title = item.title
        offlineItem.artist = item.artist
        try context.save()

        return Item(offlineItem, entryId: item.entryId)
    }

    /// Copies the editable fields of the (edited) album into its offline copy.
    /// Returns the updated offline album, or `nil` when the album isn't stored.
    func updateOfflineAlbum(from album: Album) throws -> Album? {
        let context = ModelContext(container)
        let albumId = album.id

        guard let offlineAlbum = try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ $0.id == albumId })).first else { return nil }

        offlineAlbum.title = album.title
        offlineAlbum.artist = album.artist
        offlineAlbum.type = album.type
        offlineAlbum.artworkPath = album.artworkPath
        try context.save()

        return Album(offlineAlbum)
    }

    /// Copies the server's current data into the stored versions of the items, so offline mode shows it too.
    /// Only saves when something changed.
    func refresh(from items: [Item]) throws {
        let context = ModelContext(container)
        let itemIds = items.map(\.id)
        let itemsById = Dictionary(items.map{ ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        
        for offlineItem in try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ itemIds.contains($0.id) })) {
            guard let item = itemsById[offlineItem.id] else { continue }
            
            offlineItem.set(\.track, to: item.track)
            offlineItem.set(\.disc, to: item.disc)
            offlineItem.set(\.title, to: item.title)
            offlineItem.set(\.artist, to: item.artist)
            offlineItem.set(\.duration, to: item.duration.seconds)
            offlineItem.set(\.bitrate, to: item.bitrate)
            offlineItem.set(\.sampleRate, to: item.sampleRate)
            offlineItem.set(\.genre, to: item.genre)
            offlineItem.set(\.lyricist, to: item.lyricist)
            offlineItem.set(\.composer, to: item.composer)
            offlineItem.set(\.comments, to: item.comments)
            offlineItem.set(\.musicBrainzId, to: item.musicBrainzId)
            
            // Unknown to older servers: keep what's stored.
            if let albumType = item.albumType {
                offlineItem.set(\.albumType, to: albumType)
            }
            
            if let addedAt = item.addedAt {
                offlineItem.set(\.addedAt, to: addedAt)
            }
        }
        
        if context.hasChanges {
            try context.save()
        }
    }
    
    /// Copies the server's current data into the stored versions of the albums, so offline mode shows it too.
    /// Only saves when something changed.
    func refresh(from albums: [Album]) throws {
        let context = ModelContext(container)
        let albumIds = albums.map(\.id)
        let albumsById = Dictionary(albums.map{ ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        
        for offlineAlbum in try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ albumIds.contains($0.id) })) {
            guard let album = albumsById[offlineAlbum.id] else { continue }
            
            // The filter stays: it's the tab the album was downloaded from.
            offlineAlbum.set(\.title, to: album.title)
            offlineAlbum.set(\.artist, to: album.artist)
            offlineAlbum.set(\.type, to: album.type)
            offlineAlbum.set(\.genre, to: album.genre)
            offlineAlbum.set(\.style, to: album.style)
            offlineAlbum.set(\.year, to: album.year)
            offlineAlbum.set(\.discCount, to: album.discCount)
            offlineAlbum.set(\.label, to: album.label)
            offlineAlbum.set(\.isArtworkAvailable, to: album.isArtworkAvailable)
            offlineAlbum.set(\.artworkPath, to: album.artworkPath)
            offlineAlbum.set(\.addedAt, to: album.addedAt)
            offlineAlbum.set(\.media, to: album.media)
            offlineAlbum.set(\.catalogNumber, to: album.catalogNumber)
            offlineAlbum.set(\.barcode, to: album.barcode)
            offlineAlbum.set(\.asin, to: album.asin)
            offlineAlbum.set(\.discogsAlbumId, to: album.discogsAlbumId)
            offlineAlbum.set(\.discogsArtistId, to: album.discogsArtistId)
            offlineAlbum.set(\.discogsLabelId, to: album.discogsLabelId)
        }
        
        if context.hasChanges {
            try context.save()
        }
    }
}



extension PersistentModel {
    
    // MARK: - Functions
    
    /// Assigns the value only when it differs, so unchanged models aren't marked as changed.
    func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Self, Value>, to value: Value) {
        if self[keyPath: keyPath] != value {
            self[keyPath: keyPath] = value
        }
    }
}
