//
//  ConnectionMonitor.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Network
import Factory

/// Decides whether the app is offline: when the user forces it, or when the server can't be reached.
///
/// The server is checked when the network changes, when the app becomes active, after a request failed to
/// reach it, and every 30 seconds while it can't be reached. It's only considered unreachable after two
/// failures in a row, so one dropped request doesn't switch the app; one success brings it back online.
@MainActor
@Observable
public final class ConnectionMonitor {

    // MARK: - Types

    public typealias ReachabilityCheck = @Sendable () async -> Bool



    // MARK: - Private Properties

    @ObservationIgnored
    private let offlineState: OfflineState

    @ObservationIgnored
    private let checkReachability: ReachabilityCheck

    @ObservationIgnored
    private let retryInterval: Duration

    @ObservationIgnored
    private let pathMonitor: NWPathMonitor?

    @ObservationIgnored
    private var failedChecks = 0

    @ObservationIgnored
    private var checkTask: Task<Void, Never>?

    @ObservationIgnored
    private var retryTask: Task<Void, Never>?

    @ObservationIgnored
    private var failuresTask: Task<Void, Never>?



    // MARK: - Properties

    /// Whether the user chose to use downloads only. Stored, and the server isn't checked while it's set.
    public var isOfflineModeForced: Bool {
        didSet {
            guard isOfflineModeForced != oldValue else { return }

            UserDefaults.standard.set(isOfflineModeForced, for: .isOfflineModeForced)
            publish()

            if !isOfflineModeForced {
                check()
            }
        }
    }

    public private(set) var isServerReachable = true {
        didSet {
            guard isServerReachable != oldValue else { return }

            publish()
            scheduleRetry()
        }
    }

    /// Whether the app is active. Set by the app: the server is only checked while it's active.
    public var isActive = true {
        didSet {
            guard isActive != oldValue else { return }

            if isActive {
                check()
            } else {
                retryTask?.cancel()
            }
        }
    }

    public var isOffline: Bool {
        isOfflineModeForced || !isServerReachable
    }



    // MARK: - Construction

    /// - Parameters:
    ///   - checkReachability: Whether the server responds; tests pass a stub.
    ///   - monitorsNetwork: Whether to check again when the network changes. Tests turn it off.
    public init(
        offlineState: OfflineState? = nil,
        checkReachability: ReachabilityCheck? = nil,
        retryInterval: Duration = .seconds(30),
        monitorsNetwork: Bool = true
    ) {
        let offlineState = offlineState ?? Container.shared.offlineState()

        self.offlineState = offlineState
        self.checkReachability = checkReachability ?? Self.serverResponds
        self.retryInterval = retryInterval
        self.isOfflineModeForced = UserDefaults.standard.bool(for: .isOfflineModeForced)
        self.pathMonitor = monitorsNetwork ? NWPathMonitor() : nil

        publish()

        failuresTask = Task { [weak self] in
            for await _ in offlineState.connectionFailures {
                self?.recordFailure()
            }
        }

        pathMonitor?.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        pathMonitor?.start(queue: .global(qos: .utility))
    }



    // MARK: - Functions

    /// Checks whether the server responds, unless offline mode is forced or a check is running.
    public func check() {
        guard !isOfflineModeForced, isActive, checkTask == nil else { return }

        checkTask = Task {
            let isReachable = await checkReachability()

            checkTask = nil

            guard !Task.isCancelled else { return }

            if isReachable {
                recordSuccess()
            } else {
                recordFailure()
            }
        }
    }

    /// Waits for the running check, if any. For tests.
    func waitForCheck() async {
        await checkTask?.value
    }



    // MARK: - Private Functions

    private func recordSuccess() {
        failedChecks = 0
        isServerReachable = true
    }

    private func recordFailure() {
        guard !isOfflineModeForced else { return }

        failedChecks += 1

        if failedChecks >= 2 {
            isServerReachable = false
        } else {
            // Confirm (or not) the failure right away rather than waiting for the next change.
            check()
        }
    }

    /// While the server can't be reached, checks it again now and then, as nothing else tells when it's back.
    private func scheduleRetry() {
        retryTask?.cancel()

        guard !isServerReachable else { return }

        let retryInterval = retryInterval
        retryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: retryInterval)

                guard !Task.isCancelled else { return }

                self?.check()
            }
        }
    }

    private func publish() {
        offlineState.setOffline(isOffline)
    }

    private static let serverResponds: ReachabilityCheck = {
        guard let url = await Container.shared.finchClient().url else { return false }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 3
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        do {
            // Any answer, even an error, means the server can be reached.
            let (_, response) = try await session.data(from: url.appending(path: "api/v1/stats"))
            return response is HTTPURLResponse
        } catch {
            return false
        }
    }
}
