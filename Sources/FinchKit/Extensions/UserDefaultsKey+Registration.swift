//
//  UserDefaultsKey+Registration.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 26/01/2025.
//

import Foundation

extension UserDefaults.Key {
    
    // MARK: - Constants
    
    static let host: UserDefaults.Key = "host"
    static let queue: UserDefaults.Key = "queue"
    static let playbackPosition: UserDefaults.Key = "playbackPosition"
    
    /// Keeps the raw value of the earlier `isOfflineModeEnabled` key, so the choice survives the update.
    static let isOfflineModeForced: UserDefaults.Key = "isOfflineModeEnabled"
}
