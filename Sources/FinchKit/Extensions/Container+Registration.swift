//
//  Container+Registration.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 31/01/2025.
//

import Foundation
import Factory
import FinchProtocol

public extension Container {
    
    // MARK: - Properties
    
    var finchClient: Factory<Client> {
        Factory(self) { FinchClient(store: self.store(), offlineState: self.offlineState()) }.singleton
    }
    
    var offlineState: Factory<OfflineState> {
        Factory(self) { OfflineState() }.singleton
    }

    var store: Factory<Store> {
        Factory(self) { Store() }.singleton
    }

    var downloadSession: Factory<any DownloadSession> {
        Factory(self) {
            #if os(iOS)
            // Keeps downloading while the app is suspended. Only one session per identifier may exist.
            BackgroundDownloadSession(directory: URL.offlineItemsPath ?? FileManager.default.temporaryDirectory)
            #else
            ForegroundDownloadSession()
            #endif
        }.singleton
    }
    
    var playlistEventCenter: Factory<PlaylistEventCenter> {
        Factory(self) { PlaylistEventCenter() }.singleton
    }
    
    var remoteControlServer: Factory<Server> {
        Factory(self) { Server() }.singleton
    }
}
