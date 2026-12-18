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
        
        public enum Context: Codable, Sendable {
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
        
        
        
        // MARK: - Properties
        
        public private(set) var current: Item
        public private(set) var context: Context
        
        public var previousItems: [Item] {
            let items = context.items
            if let index = items.firstIndex(where: { $0.id == current.id }) {
                if index > 0 {
                    return Array(items.prefix(upTo: index))
                }
            }
            
            return []
        }
        
        public var nextItems: [Item] {
            let items = context.items
            if let index = items.firstIndex(where: { $0.id == current.id }) {
                if index + 1 < items.count {
                    return Array(items.suffix(from: index + 1))
                }
            }
            
            return []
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
                let index = nextItems.firstIndex(where: { isSameEntry($0, lastQueuedItem) }) else { return nextItems }

            return Array(nextItems.suffix(from: index + 1))
        }

        public mutating func select(_ item: Item) {
            guard context.items.contains(where: { $0.id == item.id }) else { return }
            
            current = item
        }
        
        public mutating func replace(_ item: Item) {
            guard context.items.contains(where: { $0.id == item.id }), item.id != current.id else { return }
            
            switch context {
            case .album(let album, let items):
                context = .album(album, items: items.map{ $0.id == item.id ? item : $0 })
            case .playlist(let playlist, let items):
                context = .playlist(playlist, items: items.map{ $0.entryId == item.entryId ? item : $0 })
            case .singleton(let items):
                context = .singleton(items.map{ $0.id == item.id ? item : $0 })
            }
        }
        
        public mutating func delete(_ entry: PlaylistEntry) {
            guard
                case let .playlist(playlist, items) = context,
                items.contains(where: { $0.entryId == entry.id }) else { return }
            
            context = .playlist(playlist, items: items.filter{ $0.entryId != entry.id })
        }



        // MARK: - Private Functions

        /// Playlist entries are matched by entry, as a playlist can hold the same item more than once.
        private static func isSameEntry(_ lhs: Item, _ rhs: Item) -> Bool {
            if let lhsEntryId = lhs.entryId, let rhsEntryId = rhs.entryId {
                return lhsEntryId == rhsEntryId
            }

            return lhs.id == rhs.id
        }
    }
}
