//
//  Logger+Finch.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import OSLog

extension Logger {

    // MARK: - Constants

    private static let subsystem = Bundle.main.bundleIdentifier ?? "Finch"

    /// Playback, the queue and remote control.
    public static let player = Logger(subsystem: subsystem, category: "player")

    /// Requests to the Finch server.
    public static let network = Logger(subsystem: subsystem, category: "network")

    /// Downloads and offline storage.
    public static let offline = Logger(subsystem: subsystem, category: "offline")

    /// Loading and changing playlists.
    public static let playlists = Logger(subsystem: subsystem, category: "playlists")

    /// The app's screens.
    public static let ui = Logger(subsystem: subsystem, category: "ui")
}
