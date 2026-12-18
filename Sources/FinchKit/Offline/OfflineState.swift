//
//  OfflineState.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import os

/// Whether only downloaded content is used, readable from any thread. `ConnectionMonitor` decides it;
/// `FinchClient` and `Player` read it, and `FinchClient` reports the requests that couldn't reach the server.
public final class OfflineState: Sendable {

    // MARK: - Private Properties

    private let state = OSAllocatedUnfairLock(initialState: false)
    private let failures: (stream: AsyncStream<Void>, continuation: AsyncStream<Void>.Continuation)



    // MARK: - Properties

    public var isOffline: Bool {
        state.withLock { $0 }
    }

    /// An element for every request that couldn't reach the server. Read by one consumer.
    var connectionFailures: AsyncStream<Void> {
        failures.stream
    }



    // MARK: - Construction

    public init(isOffline: Bool = false) {
        state.withLock { $0 = isOffline }
        failures = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }



    // MARK: - Functions

    func setOffline(_ isOffline: Bool) {
        state.withLock { $0 = isOffline }
    }

    func reportConnectionFailure() {
        failures.continuation.yield()
    }
}
