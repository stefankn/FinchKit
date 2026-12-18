//
//  PlaybackError.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

extension Player {

    /// Why playback stopped, or skipped a track, to show the user.
    public enum PlaybackError: Equatable, Sendable {

        /// The server couldn't be reached while streaming, also after trying again. Paused where it failed,
        /// until playback resumes.
        case serverUnreachable

        /// The track couldn't be played, and was skipped. Shown for a few seconds.
        case unplayable(Item)
    }
}
