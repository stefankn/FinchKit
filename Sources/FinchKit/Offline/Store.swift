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
    
    func getOfflineAlbums(filter: AlbumFilter) throws -> [Album] {
        let context = ModelContext(container)
        let filterRawValue = filter.rawValue
        
        let offlineAlbums = try context.fetch(FetchDescriptor<OfflineAlbum>(predicate: #Predicate{ $0.filter == filterRawValue }))
        return offlineAlbums.map(Album.init)
    }
    
    func items(for album: Album) throws -> [Item] {
        let context = ModelContext(container)
        let albumId = album.id
        
        let offlineItems = try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.albumId == albumId }))
        return offlineItems.map{ Item($0) }
    }
    
    func getOfflineSingletons() throws -> [Item] {
        let context = ModelContext(container)
        
        let offlineItems = try context.fetch(FetchDescriptor<OfflineItem>(predicate: #Predicate{ $0.albumId == nil }))
        return offlineItems.map{ Item($0) }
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
}
