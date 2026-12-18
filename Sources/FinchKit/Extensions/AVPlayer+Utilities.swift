//
//  AVPlayer+Utilities.swift
//  Finch
//
//  Created by Stefan Klein Nulent on 31/01/2025.
//

import Foundation
import AVFoundation

extension AVPlayer {

    // MARK: - Functions
    
    @discardableResult func seek(to duration: Duration) async -> Bool {
        await withCheckedContinuation { continuation in
            let time = CMTime(seconds: duration.seconds, preferredTimescale: 60000)
            
            seek(to: time) { isCompleted in
                continuation.resume(with: .success(isCompleted))
            }
        }
    }
}
