//
//  PlayerTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Factory
import FinchProtocol
import Testing
@testable import FinchKit

@MainActor
struct PlayerTests {

    // MARK: - Construction

    init() {
        let store = Store(inMemory: true)
        let offlineState = OfflineState(isOffline: false)

        Container.shared.store.register { store }
        Container.shared.offlineState.register { offlineState }
        Container.shared.finchClient.register { FinchClient(store: store, offlineState: offlineState, offlineArtwork: nil) }
        // On macOS the player listens for remote control: on any free port, not the app's.
        Container.shared.remoteControlServer.register { Server(host: "127.0.0.1", port: 0) }
    }



    // MARK: - Functions

    @Test func playerIsFreed() {
        weak var player: Player?

        do {
            let createdPlayer = Player()
            player = createdPlayer
            #expect(player != nil)
        }

        #expect(player == nil)
    }
}
