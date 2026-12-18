//
//  DownloadSession.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

/// Downloads the file of an item for offline use.
public protocol DownloadSession: AnyObject, Sendable {

    // MARK: - Functions

    /// Downloads the item's file from `url`, validates it, and moves it to `localURL`.
    /// Returns once the file is at `localURL`; cancelling the calling task cancels the download.
    func download(_ item: Item, from url: URL, to localURL: URL, onProgress: @escaping @Sendable (Double) -> Void) async throws

    /// The items of downloads that are still running, for example from before the app was relaunched.
    func runningDownloads() async -> [Item]

    /// Waits for the running download of the item (see `runningDownloads()`) to finish.
    /// Throws `DownloadSessionError.notRunning` when it isn't running (anymore).
    func waitForDownload(of item: Item, onProgress: @escaping @Sendable (Double) -> Void) async throws

    /// Filenames of downloads that are running, or finished but not stored yet: their files must be kept.
    func pendingFilenames() async -> Set<String>

    /// Sets the handler for downloads that finished without a caller waiting for them (for example after the
    /// app was relaunched): it should store the item, whose file is at `filename` in the offline items folder.
    func setFinishedWithoutCallerHandler(_ handler: @escaping @Sendable (Item, String) async -> Void)
    
    /// Cancels every download of the session, also those nobody waits for (for example from an earlier launch).
    func cancelAllDownloads() async
}

public enum DownloadSessionError: Error {
    case notRunning
}



/// Helpers for handling a downloaded temporary file, shared by the download sessions.
enum DownloadedFile {

    // MARK: - Functions

    /// Validates the response and the downloaded file, then moves it to `localURL`.
    /// Removes the temporary file when this fails.
    static func validateAndMove(from tempURL: URL, response: URLResponse?, to localURL: URL) throws {
        do {
            try response?.validate()

            let size = try FileManager.default.attributesOfItem(atPath: tempURL.path(percentEncoded: false))[.size] as? Int ?? 0
            guard size > 0 else { throw URLError(.zeroByteResource) }
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }

        try move(from: tempURL, to: localURL)
    }

    /// Moves a downloaded temporary file to its offline location, replacing an existing file
    /// and creating the folder when needed. Removes the temporary file when this fails.
    static func move(from tempURL: URL, to localURL: URL) throws {
        let fileManager = FileManager.default

        do {
            try OfflineStorage.prepareDirectory(at: localURL.deletingLastPathComponent())

            if fileManager.fileExists(atPath: localURL.path(percentEncoded: false)) {
                try fileManager.removeItem(at: localURL)
            }

            try fileManager.moveItem(at: tempURL, to: localURL)
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw error
        }
    }
}



/// Downloads with `URLSession.shared`. Downloads stop when the app is suspended.
public final class ForegroundDownloadSession: DownloadSession {

    // MARK: - Construction

    public init() {}



    // MARK: - Functions

    public func download(_ item: Item, from url: URL, to localURL: URL, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        let progressDelegate = DownloadProgressDelegate(onProgress: onProgress)
        defer { progressDelegate.invalidate() }

        let (tempURL, response) = try await URLSession.shared.download(from: url, delegate: progressDelegate)
        progressDelegate.invalidate()

        try DownloadedFile.validateAndMove(from: tempURL, response: response, to: localURL)
    }

    // Downloads don't outlive the app, so there's never a running download to wait for.

    public func runningDownloads() async -> [Item] {
        []
    }

    public func waitForDownload(of item: Item, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        throw DownloadSessionError.notRunning
    }

    public func pendingFilenames() async -> Set<String> {
        []
    }

    public func setFinishedWithoutCallerHandler(_ handler: @escaping @Sendable (Item, String) async -> Void) {}
    
    // Its downloads stop when their Swift task is cancelled.
    public func cancelAllDownloads() async {}
}
