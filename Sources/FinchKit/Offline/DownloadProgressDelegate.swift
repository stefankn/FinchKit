//
//  DownloadProgressDelegate.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import os

/// Reports the progress of a single download. Create one per download and pass it as the
/// task delegate; call `invalidate()` once the download has ended.
final class DownloadProgressDelegate: NSObject, URLSessionTaskDelegate, Sendable {

    // MARK: - Types

    private struct State {
        var observation: NSKeyValueObservation?
        var isInvalidated = false
    }



    // MARK: - Private Properties

    private let onProgress: @Sendable (Double) -> Void
    private let state = OSAllocatedUnfairLock(uncheckedState: State())



    // MARK: - Construction

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }



    // MARK: - Functions

    func invalidate() {
        let observation = state.withLockUnchecked { state in
            state.isInvalidated = true
            defer { state.observation = nil }
            return state.observation
        }

        observation?.invalidate()
    }



    // MARK: URLSessionTaskDelegate Functions

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let observation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            guard let self, !self.state.withLockUnchecked({ $0.isInvalidated }) else { return }

            self.onProgress(progress.fractionCompleted)
        }

        let isInvalidated = state.withLockUnchecked { state in
            if !state.isInvalidated {
                state.observation = observation
            }

            return state.isInvalidated
        }

        if isInvalidated {
            observation.invalidate()
        }
    }
}
