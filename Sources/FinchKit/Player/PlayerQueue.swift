//
//  PlayerQueue.swift
//  Finch
//
//  Created by Stefan Klein Nulent on 26/01/2025.
//

import Foundation

extension Player {
    public struct Queue: Codable, Sendable {
        
        // MARK: - Types
        
        public enum Context: Codable, Equatable, Sendable {
            case album(Album, items: [Item])
            case playlist(Playlist, items: [Item])
            case singleton([Item])
            
            var items: [Item] {
                switch self {
                case .album(_, let items):
                    return items
                case .playlist(_, let items):
                    return items
                case .singleton(let items):
                    return items
                }
            }
        }
        
        
        
        // MARK: - Private Properties
        
        /// The position of the current item, found by entry so the right copy is found when a playlist
        /// holds the same item more than once.
        private var currentIndex: Int? {
            context.items.firstIndex{ $0.queueIdentity == current.queueIdentity }
        }
        
        
        
        // MARK: - Properties
        
        public private(set) var current: Item
        public private(set) var context: Context
        
        public var previousItems: [Item] {
            guard let index = currentIndex else { return [] }
            
            return Array(context.items.prefix(upTo: index))
        }
        
        public var nextItems: [Item] {
            guard let index = currentIndex else { return [] }
            
            return Array(context.items.suffix(from: index + 1))
        }
        
        
        
        // MARK: - Construction
        
        public init(context: Context, initialItem: Item) {
            current = initialItem
            self.context = context
        }
        
        
        
        // MARK: - Functions
        
        /// The upcoming items that still have to be loaded in the player: those after the last item it already
        /// holds. All of `nextItems` when it holds none, or when its last item isn't upcoming.
        ///
        /// - Parameter queuedItems: The items in the player after the current one, in order.
        static func itemsToLoad(nextItems: [Item], queuedItems: [Item]) -> [Item] {
            guard
                let lastQueuedItem = queuedItems.last,
                let index = nextItems.firstIndex(where: { $0.queueIdentity == lastQueuedItem.queueIdentity }) else { return nextItems }
            
            return Array(nextItems.suffix(from: index + 1))
        }
        
        public mutating func select(_ item: Item) {
            guard context.items.contains(where: { $0.queueIdentity == item.queueIdentity }) else { return }
            
            current = item
        }
        
        /// Updates every copy of the item, except the current one. Each copy keeps its playlist entry.
        public mutating func replace(_ item: Item) {
            let currentIdentity = current.queueIdentity
            let replaced = { (queued: Item) in
                queued.id == item.id && queued.queueIdentity != currentIdentity ? item.asEntry(queued.entryId) : queued
            }
            
            switch context {
            case .album(let album, let items):
                context = .album(album, items: items.map(replaced))
            case .playlist(let playlist, let items):
                context = .playlist(playlist, items: items.map(replaced))
            case .singleton(let items):
                context = .singleton(items.map(replaced))
            }
        }
        
        public mutating func delete(_ entry: PlaylistEntry) {
            guard
                case let .playlist(playlist, items) = context,
                items.contains(where: { $0.entryId == entry.id }) else { return }
            
            context = .playlist(playlist, items: items.filter{ $0.entryId != entry.id })
        }
    }
}
