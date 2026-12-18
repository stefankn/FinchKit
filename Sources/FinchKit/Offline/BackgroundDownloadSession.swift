//
//  BackgroundDownloadSession.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import os

/// Downloads with a background `URLSession`: the system keeps downloading while the app is suspended,
/// and relaunches the app in the background to deliver finished downloads.
///
/// A background session only works with a delegate, so each download is tracked by its task identifier.
/// The item and filename are stored in the task's `taskDescription`, which survives relaunches.
public final class BackgroundDownloadSession: NSObject, DownloadSession, URLSessionDownloadDelegate, @unchecked Sendable {

    // MARK: - Types

    /// What a task downloads, stored in its `taskDescription`.
    struct TaskDescription: Codable {

        // MARK: - Properties

        let item: Item
        let filename: String



        // MARK: - Construction

        init(item: Item, filename: String) {
            self.item = item
            self.filename = filename
        }

        init?(_ task: URLSessionTask) {
            guard
                let data = task.taskDescription?.data(using: .utf8),
                let description = try? JSONDecoder().decode(TaskDescription.self, from: data)
            else { return nil }

            self = description
        }



        // MARK: - Functions

        func encoded() throws -> String {
            String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        }
    }

    private struct Waiter {
        let continuation: CheckedContinuation<Void, any Error>
        let onProgress: @Sendable (Double) -> Void
        let localURL: URL
    }

    private struct State {
        var waiters: [Int: Waiter] = [:]
        var moveResults: [Int: Result<Void, any Error>] = [:]
        var completedTaskIds: Set<Int> = []
        var unstoredFilenames: Set<String> = []
        var finishedWithoutCallerHandler: (@Sendable (Item, String) async -> Void)?
        var unclaimedDownloads: [TaskDescription] = []
        var backgroundEventsCompletionHandler: (@Sendable () -> Void)?
    }



    // MARK: - Private Properties

    private let directory: URL
    private let state = OSAllocatedUnfairLock(uncheckedState: State())



    // MARK: - Properties

    public static let identifier = "\(Bundle.main.bundleIdentifier ?? "Finch").downloads"

    /// Created after `super.init()`, because the session needs `self` as its delegate.
    private(set) var session: URLSession!



    // MARK: - Construction

    /// - Parameters:
    ///   - configuration: Defaults to the background configuration; tests pass `.default`.
    ///   - directory: The offline items folder, where downloads finished without a caller are moved to.
    public init(configuration: URLSessionConfiguration = BackgroundDownloadSession.backgroundConfiguration(), directory: URL) {
        self.directory = directory

        super.init()

        // Recreating the session with the same identifier reconnects it to downloads from earlier launches.
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }



    // MARK: - Functions

    public static func backgroundConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false

        return configuration
    }

    /// Call from `application(_:handleEventsForBackgroundURLSession:completionHandler:)`.
    /// Returns whether the events are for this session.
    @discardableResult public func handleEvents(forBackgroundURLSession identifier: String, completionHandler: @escaping @Sendable () -> Void) -> Bool {
        guard identifier == session.configuration.identifier else { return false }

        state.withLockUnchecked { $0.backgroundEventsCompletionHandler = completionHandler }
        return true
    }


    // MARK: DownloadSession Functions

    public func download(_ item: Item, from url: URL, to localURL: URL, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        let task = session.downloadTask(with: url)
        task.taskDescription = try TaskDescription(item: item, filename: localURL.lastPathComponent).encoded()

        try await wait(for: task, localURL: localURL, onProgress: onProgress, resumes: true)
    }

    public func runningDownloads() async -> [Item] {
        await activeTasks().compactMap{ TaskDescription($0)?.item }
    }

    public func waitForDownload(of item: Item, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        guard
            let task = await activeTasks().first(where: { TaskDescription($0)?.item.id == item.id }),
            let description = TaskDescription(task)
        else { throw DownloadSessionError.notRunning }

        try await wait(for: task, localURL: directory.appendingPathComponent(description.filename), onProgress: onProgress, resumes: false)
    }

    public func pendingFilenames() async -> Set<String> {
        let runningFilenames = await activeTasks().compactMap{ TaskDescription($0)?.filename }

        return state.withLockUnchecked { $0.unstoredFilenames }.union(runningFilenames)
    }

    public func setFinishedWithoutCallerHandler(_ handler: @escaping @Sendable (Item, String) async -> Void) {
        // Downloads may have finished before the handler was set, for example right after a relaunch.
        let unclaimedDownloads = state.withLockUnchecked { state in
            state.finishedWithoutCallerHandler = handler
            defer { state.unclaimedDownloads = [] }
            return state.unclaimedDownloads
        }

        for description in unclaimedDownloads {
            deliverWithoutCaller(description, to: handler)
        }
    }


    public func cancelAllDownloads() async {
        for task in await session.allTasks {
            task.cancel()
        }
    }
    
    
    // MARK: URLSessionDownloadDelegate Functions

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }

        let onProgress = state.withLockUnchecked { $0.waiters[downloadTask.taskIdentifier]?.onProgress }
        onProgress?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let taskId = downloadTask.taskIdentifier

        // The temporary file is removed when this returns, so it's moved now.
        let localURL = state.withLockUnchecked { $0.waiters[taskId]?.localURL }
            ?? TaskDescription(downloadTask).map{ directory.appendingPathComponent($0.filename) }

        let result: Result<Void, any Error>
        if let localURL {
            result = Result { try DownloadedFile.validateAndMove(from: location, response: downloadTask.response, to: localURL) }
        } else {
            try? FileManager.default.removeItem(at: location)
            result = .failure(URLError(.cannotCreateFile))
        }

        state.withLockUnchecked { $0.moveResults[taskId] = result }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let taskId = task.taskIdentifier

        let (waiter, moveResult) = state.withLockUnchecked { state in
            let waiter = state.waiters.removeValue(forKey: taskId)
            if waiter == nil {
                state.completedTaskIds.insert(taskId)
            }

            return (waiter, state.moveResults.removeValue(forKey: taskId))
        }

        let result: Result<Void, any Error> = if let error { .failure(error) } else { moveResult ?? .failure(URLError(.unknown)) }

        if let waiter {
            waiter.continuation.resume(with: result)
            return
        }

        // Nobody is waiting, for example because the app was relaunched: hand a finished download to the handler.
        guard let description = TaskDescription(task), case .success = result else { return }

        let handler = state.withLockUnchecked { state in
            state.unstoredFilenames.insert(description.filename)

            if state.finishedWithoutCallerHandler == nil {
                state.unclaimedDownloads.append(description)
            }

            return state.finishedWithoutCallerHandler
        }

        if let handler {
            deliverWithoutCaller(description, to: handler)
        }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let completionHandler = state.withLockUnchecked({ state in
            defer { state.backgroundEventsCompletionHandler = nil }
            return state.backgroundEventsCompletionHandler
        }) else { return }

        DispatchQueue.main.async(execute: completionHandler)
    }



    // MARK: - Private Functions

    /// Waits for the task to complete, and cancels it when the calling task is cancelled.
    private func wait(for task: URLSessionTask, localURL: URL, onProgress: @escaping @Sendable (Double) -> Void, resumes: Bool) async throws {
        let taskId = task.taskIdentifier

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let isRegistered = state.withLockUnchecked { state in
                    // Completed between finding the task and registering: its download was handled without a caller.
                    guard !state.completedTaskIds.contains(taskId) else { return false }

                    state.waiters[taskId] = Waiter(continuation: continuation, onProgress: onProgress, localURL: localURL)
                    return true
                }

                if !isRegistered {
                    continuation.resume(throwing: DownloadSessionError.notRunning)
                } else if resumes {
                    task.resume()
                }
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func activeTasks() async -> [URLSessionTask] {
        await session.allTasks.filter{ $0.state == .running || $0.state == .suspended }
    }

    private func deliverWithoutCaller(_ description: TaskDescription, to handler: @escaping @Sendable (Item, String) async -> Void) {
        Task {
            await handler(description.item, description.filename)
            state.withLockUnchecked { _ = $0.unstoredFilenames.remove(description.filename) }
        }
    }
}
