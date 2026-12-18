//
//  ConnectionMonitorTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import os
import Testing
@testable import FinchKit

/// Serialized: the forced offline mode is stored in `UserDefaults`.
@MainActor
@Suite(.serialized)
final class ConnectionMonitorTests {

    // MARK: - Private Properties

    private let wasForced = UserDefaults.standard.bool(for: .isOfflineModeForced)
    private let offlineState = OfflineState()
    private let results = OSAllocatedUnfairLock(initialState: [Bool]())



    // MARK: - Construction

    init() {
        UserDefaults.standard.set(false, for: .isOfflineModeForced)
    }

    deinit {
        UserDefaults.standard.set(wasForced, for: .isOfflineModeForced)
    }



    // MARK: - Functions

    @Test func startsOnline() {
        let monitor = makeMonitor()

        #expect(!monitor.isOffline)
        #expect(!offlineState.isOffline)
    }

    @Test func oneFailedCheckKeepsItOnline() async {
        // The second check, started right after the failure, succeeds.
        let monitor = makeMonitor(results: [false, true])

        await checkAndWait(monitor)

        #expect(monitor.isServerReachable)
        #expect(!offlineState.isOffline)
    }

    @Test func twoFailedChecksMakeItOffline() async {
        let monitor = makeMonitor(results: [false, false])

        await checkAndWait(monitor)

        #expect(!monitor.isServerReachable)
        #expect(monitor.isOffline)
        #expect(offlineState.isOffline)
    }

    @Test func oneSuccessfulCheckBringsItBackOnline() async {
        let monitor = makeMonitor(results: [false, false, true])

        await checkAndWait(monitor)
        #expect(monitor.isOffline)

        await checkAndWait(monitor)
        #expect(!monitor.isOffline)
        #expect(!offlineState.isOffline)
    }

    @Test func reportedConnectionFailureIsConfirmedByACheck() async throws {
        let monitor = makeMonitor(results: [false])

        offlineState.reportConnectionFailure()

        // The failure is read from a stream, then the check it starts runs.
        try await waitUntil { monitor.isOffline }
        #expect(offlineState.isOffline)
    }

    @Test func forcingOfflineModeIsStoredAndSkipsChecks() async {
        let monitor = makeMonitor(results: [])

        monitor.isOfflineModeForced = true
        await checkAndWait(monitor)

        #expect(monitor.isOffline)
        #expect(offlineState.isOffline)
        #expect(UserDefaults.standard.bool(for: .isOfflineModeForced))
        #expect(results.withLock { $0 }.isEmpty)
    }

    @Test func forcedOfflineModeIsRestored() {
        UserDefaults.standard.set(true, for: .isOfflineModeForced)

        let monitor = makeMonitor()

        #expect(monitor.isOfflineModeForced)
        #expect(offlineState.isOffline)
    }

    @Test func noChecksWhileInactive() async {
        let monitor = makeMonitor(results: [])

        monitor.isActive = false
        await checkAndWait(monitor)

        #expect(results.withLock { $0 }.isEmpty)
        #expect(!monitor.isOffline)
    }



    // MARK: - Private Functions

    /// - Parameter results: What the checks return, in order. A check beyond them fails the test.
    private func makeMonitor(results: [Bool] = []) -> ConnectionMonitor {
        self.results.withLock { $0 = results }
        let remaining = self.results

        return ConnectionMonitor(
            offlineState: offlineState,
            checkReachability: {
                remaining.withLock { results in
                    guard !results.isEmpty else {
                        Issue.record("Unexpected reachability check")
                        return true
                    }
                    return results.removeFirst()
                }
            },
            monitorsNetwork: false
        )
    }

    /// Checks, then waits for the checks that a failure starts.
    private func checkAndWait(_ monitor: ConnectionMonitor) async {
        monitor.check()

        for _ in 0..<3 {
            await monitor.waitForCheck()
            await Task.yield()
        }
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(condition())
    }
}
