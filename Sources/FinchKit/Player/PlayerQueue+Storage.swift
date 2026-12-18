//
//  PlayerQueue+Storage.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

extension Player.Queue {
    
    // MARK: - Functions
    
    /// Saves the queue, or removes the saved one when it's `nil`. The track list can be long, so it's only
    /// saved when it changed from `previousQueue`; the current track is saved every time.
    static func save(_ queue: Player.Queue?, replacing previousQueue: Player.Queue?, in defaults: UserDefaults = .standard) {
        if queue?.context != previousQueue?.context {
            defaults.set(queue?.context, for: .queueContext)
        }
        
        defaults.set(queue?.current, for: .queueCurrentItem)
    }
    
    /// The saved queue. A queue saved whole, by an earlier version, is read once and saved the current way.
    static func saved(in defaults: UserDefaults = .standard) -> Player.Queue? {
        if
            let context = defaults.object(Context.self, for: .queueContext),
            let current = defaults.object(Item.self, for: .queueCurrentItem) {
            
            return Player.Queue(context: context, initialItem: current)
        }
        
        guard defaults.contains(.queue) else { return nil }
        
        let queue = defaults.object(Player.Queue.self, for: .queue)
        defaults.remove(for: .queue)
        save(queue, replacing: nil, in: defaults)
        
        return queue
    }
}
