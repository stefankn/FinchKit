//
//  FileDownloader.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 31/01/2025.
//

import Foundation
import OSLog
import Factory

@MainActor
@Observable
public class FileDownloader {

    // MARK: - Types

    private enum ItemDownloadOutcome: Sendable {
        case downloaded(Item)
        case skipped
        case failed
    }

    private struct Download {
        let albumId: Album.ID?
        let task: Task<Item, any Error>
    }



    // MARK: - Private Properties
    
    @ObservationIgnored
    @Injected(\.finchClient) private var finchClient
    
    @ObservationIgnored
    @Injected(\.store) private var store

    @ObservationIgnored
    @Injected(\.downloadSession) private var downloadSession

    private var tasks: [Item.ID: Download] = [:]
    private var albumTasks: [Album.ID: Task<AlbumDownloadResult, any Error>] = [:]

    /// Cleans up leftovers from earlier launches. Downloads wait for it, so it can't remove a download that's starting.
    @ObservationIgnored
    private var cleanUpTask: Task<Void, Never>?

    /// The covers of downloaded albums. Only on iOS, like the clean up.
    @ObservationIgnored
    private let offlineArtwork: OfflineArtwork?

    /// Where downloaded items are stored.
    @ObservationIgnored
    private let offlineItemsDirectory: URL?

    
    
    // MARK: - Properties
    
    public private(set) var downloadsInProgress: [Item.ID: Double] = [:]

    /// Changes whenever a download is stored or deleted, for example to refresh `downloadsSize()`.
    public private(set) var storageRevision = 0



    // MARK: - Construction

    public convenience init() {
        // Only the iOS app downloads. Skipping the preparation elsewhere also keeps tests (run on macOS)
        // from touching the user's folders.
        #if os(iOS)
        self.init(offlineItemsDirectory: .offlineItemsPath, offlineArtwork: .default, preparesStorage: true)
        #else
        self.init(offlineItemsDirectory: .offlineItemsPath, offlineArtwork: nil, preparesStorage: false)
        #endif
    }

    /// - Parameters:
    ///   - offlineItemsDirectory: Where downloaded items are stored; tests pass a temporary folder.
    ///   - offlineArtwork: Where the covers of downloaded albums are stored, or `nil` to not store them.
    ///   - preparesStorage: Prepares the offline items folder (see `OfflineStorage.prepare()`), cleans up
    ///     leftovers from earlier launches, and picks up downloads still running in the background session.
    init(offlineItemsDirectory: URL?, offlineArtwork: OfflineArtwork?, preparesStorage: Bool) {
        self.offlineItemsDirectory = offlineItemsDirectory
        self.offlineArtwork = offlineArtwork

        // Only clean up when the downloads are where the store expects them, otherwise every record
        // would look like it has no file.
        guard preparesStorage, OfflineStorage.prepare(), let offlineItemsDirectory else { return }

        let store = store
        let downloadSession = downloadSession
        cleanUpTask = Task {
            do {
                try await OfflineStorage.cleanUp(directory: offlineItemsDirectory, store: store, keepingPendingFilenames: { await downloadSession.pendingFilenames() })
                offlineArtwork?.cleanUp(keeping: try await store.offlineAlbumIds())
            } catch {
                Logger.offline.error("Failed to clean up offline storage: \(String(describing: error), privacy: .public)")
            }
        }

        // Downloads that finished while the app wasn't running (or before anyone waited for them).
        // Stored after the clean up, which keeps their files in the meantime (see `pendingFilenames()`).
        downloadSession.setFinishedWithoutCallerHandler { [weak self] item, filename in
            await self?.storeDownloadFinishedWithoutCaller(item, filename: filename)
        }

        Task {
            await cleanUpTask?.value
            await adoptRunningDownloads()
        }
    }



    // MARK: - Functions
    
    public func isAvailableOffline(_ item: Item) async -> Bool {
        (try? await store.isAvailableOffline(item)) == true
    }
    
    public func isAvailableOffline(_ album: Album) async -> Bool {
        (try? await store.isAvailableOffline(album)) == true
    }
    
    /// Downloads the items of the album. An item that fails doesn't stop the others: it's reported
    /// in the result's `failedItems`. Throws when the album can't be stored or the download is cancelled.
    public func download(_ items: [Item], from album: Album) async throws -> AlbumDownloadResult {
        // Already downloading this album (for example after a quick second tap): wait for that download.
        if let existingTask = albumTasks[album.id] {
            return try await withTaskCancellationHandler {
                try await existingTask.value
            } onCancel: {
                existingTask.cancel()
            }
        }

        // Registered before the first suspension point, so a second call can't start another download.
        let task = Task {
            await cleanUpTask?.value

            if !(try await store.isAvailableOffline(album)) {
                try await store.createOfflineAlbum(for: album)
            }

            await storeArtwork(of: album)

            let outcomes = try await withThrowingTaskGroup(of: (Item.ID, ItemDownloadOutcome).self, returning: [Item.ID: ItemDownloadOutcome].self) { taskGroup in
                for item in items {
                    taskGroup.addTask {
                        do {
                            return (item.id, .downloaded(try await self.download(item)))
                        } catch where !Task.isCancelled {
                            // Only this item failed or was cancelled (for example from its own menu),
                            // keep downloading the rest of the album.
                            if error.isCancellation {
                                return (item.id, .skipped)
                            }

                            Logger.offline.error("Failed to download \(item.artist, privacy: .private) - \(item.title, privacy: .private): \(String(describing: error), privacy: .public)")
                            return (item.id, .failed)
                        }
                    }
                }

                var outcomes: [Item.ID: ItemDownloadOutcome] = [:]
                for try await (itemId, outcome) in taskGroup {
                    outcomes[itemId] = outcome
                }

                return outcomes
            }

            try Task.checkCancellation()

            let failedItems = items.filter{ if case .failed = outcomes[$0.id] { true } else { false } }
            let updatedItems = items.map{ item in
                if case let .downloaded(downloadedItem) = outcomes[item.id] { downloadedItem } else { item }
            }

            return AlbumDownloadResult(items: updatedItems.sorted(), failedItems: failedItems.sorted())
        }

        albumTasks[album.id] = task

        let result = await withTaskCancellationHandler {
            await task.result
        } onCancel: {
            task.cancel()
        }

        if albumTasks[album.id] == task {
            albumTasks.removeValue(forKey: album.id)
        }

        // Every item may have failed or been cancelled, don't leave an empty album behind.
        if !tasks.values.contains(where: { $0.albumId == album.id }) {
            try? await store.deleteOfflineAlbumIfEmpty(album)
            await removeArtworkIfAlbumIsDeleted(album.id)
        }

        return try result.get()
    }
    
    public func download(_ item: Item, from album: Album? = nil) async throws -> Item {
        await cleanUpTask?.value

        if let album {
            if !(try await store.isAvailableOffline(album)) {
                try await store.createOfflineAlbum(for: album)
            }

            await storeArtwork(of: album)
        }
        
        return try await download(item)
    }
    
    public func isDownloading(_ item: Item) -> Bool {
        tasks[item.id] != nil
    }

    /// The progress (0...1) of the item's download, or `nil` when it isn't downloading.
    public func progress(for item: Item) -> Double? {
        downloadsInProgress[item.id]
    }

    public func isDownloading(_ album: Album) -> Bool {
        albumTasks[album.id] != nil
    }

    /// The items, marked downloaded or not according to the store (a local query, no network).
    /// Use it to keep a list up to date while downloads finish, see `storageRevision`.
    public func withOfflineState(_ items: [Item]) async -> [Item] {
        guard let offlineItems = try? await store.offlineItems(for: items) else { return items }

        return items.map { item in
            if let offlineItem = offlineItems[item.id] {
                return item.availableOffline(as: offlineItem)
            }

            var item = item
            item.fileRemoved()
            return item
        }
    }

    /// Stops every download and deletes all downloaded items, albums and covers. Stored playlists are kept.
    public func deleteAllDownloads() async throws {
        // Wait for downloads in progress to stop, so none of them can store an item afterwards.
        await cancelDownloads(Array(albumTasks.values))
        await cancelDownloads(tasks.values.map(\.task))
        await downloadSession.cancelAllDownloads()

        let filenames = try await store.deleteAllDownloads()

        try removeFiles(named: filenames)
        offlineArtwork?.cleanUp(keeping: [])
        storageRevision += 1
    }

    /// The space downloads take on disk, in bytes.
    public func downloadsSize() async -> Int64 {
        let directories = [offlineItemsDirectory, offlineArtwork?.directory].compactMap{ $0 }

        return await Task.detached(priority: .utility) {
            directories.reduce(0) { $0 + OfflineStorage.size(of: $1) }
        }.value
    }
    
    public func deleteDownload(for item: Item) async throws -> Item {
        // Wait for a download in progress to stop, so it can't store the item after it was deleted.
        await cancelDownloads(tasks[item.id]?.task)

        // Keep the album while the rest of it is still downloading.
        let keepsEmptyAlbum = item.albumId.map{ albumTasks[$0] != nil } ?? false
        let filename = try await store.deleteOfflineItem(for: item, keepsEmptyAlbum: keepsEmptyAlbum)

        try removeFiles(named: [filename, item.offlineFilename].compactMap{ $0 })

        // Deleting the album's last item deletes the album.
        if let albumId = item.albumId {
            await removeArtworkIfAlbumIsDeleted(albumId)
        }

        storageRevision += 1

        var item = item
        item.fileRemoved()

        return item
    }

    public func deleteDownload(for album: Album, items: [Item]) async throws -> [Item] {
        // Wait for the album download, and any of its items downloaded on their own, to stop,
        // so none of them can store an item after the album was deleted.
        await cancelDownloads(albumTasks[album.id])
        await cancelDownloads(tasks.values.filter{ $0.albumId == album.id }.map(\.task))

        let filenames = try await store.deleteOfflineAlbum(for: album)

        try removeFiles(named: filenames + items.compactMap(\.offlineFilename))
        offlineArtwork?.remove(for: [album.id])
        storageRevision += 1

        return items.map{ item in
            var item = item
            item.fileRemoved()
            return item
        }.sorted()
    }



    // MARK: - Private Functions

    /// Stores the album's cover for offline mode, when it has one that isn't stored yet. Fetched before the
    /// tracks, while the app is still active. A failure doesn't fail the download: the cover is fetched
    /// again when the album shows up in a list online.
    private func storeArtwork(of album: Album) async {
        guard
            let offlineArtwork,
            album.isArtworkAvailable,
            !offlineArtwork.contains(album.id),
            let url = await finchClient.artworkThumbnailURL(for: album),
            !url.isFileURL
        else { return }

        do {
            try await offlineArtwork.download(from: url, for: album.id)
        } catch {
            Logger.offline.error("Failed to download the cover of \(album.artist, privacy: .private) - \(album.title, privacy: .private): \(String(describing: error), privacy: .public)")
        }
    }

    private func removeArtworkIfAlbumIsDeleted(_ albumId: Album.ID) async {
        guard let offlineArtwork, (try? await store.offlineAlbum(for: albumId)) == nil else { return }

        offlineArtwork.remove(for: [albumId])
    }

    /// Stores the downloaded item, whose file is at `filename` in the offline items folder.
    /// Removes the file when the item can't be stored, or the download was cancelled in the meantime.
    private func storeDownloadedItem(_ item: Item, filename: String) async throws -> Item {
        do {
            // Cancelled while the file was being moved, or the album was deleted in the meantime:
            // don't keep a file that isn't stored.
            try Task.checkCancellation()
            let offlineItem = try await store.createOfflineItem(for: item, filename: filename)
            storageRevision += 1

            return offlineItem
        } catch {
            try? removeFiles(named: [filename])
            throw error
        }
    }

    private func storeDownloadFinishedWithoutCaller(_ item: Item, filename: String) async {
        await cleanUpTask?.value

        do {
            _ = try await storeDownloadedItem(item, filename: filename)
        } catch {
            Logger.offline.error("Failed to store \(item.artist, privacy: .private) - \(item.title, privacy: .private), downloaded in the background: \(String(describing: error), privacy: .public)")
        }
    }

    /// Tracks downloads that are still running from before the app was relaunched, like downloads
    /// started now: with progress, "Cancel download", and storing the item when it's done.
    private func adoptRunningDownloads() async {
        for item in await downloadSession.runningDownloads() where tasks[item.id] == nil {
            let filename = "\(item.id).\(item.format.lowercased())"

            let task = Task {
                downloadsInProgress[item.id] = 0
                defer { downloadsInProgress.removeValue(forKey: item.id) }

                do {
                    try await downloadSession.waitForDownload(of: item) { progress in
                        Task { @MainActor in self.updateProgress(progress, for: item) }
                    }
                } catch DownloadSessionError.notRunning {
                    // Finished in the meantime, and stored by the finished-without-caller handler.
                    guard let offlineItem = try await store.offlineItem(for: item) else { throw DownloadSessionError.notRunning }
                    return offlineItem
                }

                return try await storeDownloadedItem(item, filename: filename)
            }

            tasks[item.id] = Download(albumId: item.albumId, task: task)

            Task {
                _ = await task.result

                if tasks[item.id]?.task == task {
                    tasks.removeValue(forKey: item.id)
                }
            }
        }
    }

    private func download(_ item: Item) async throws -> Item {
        // Already downloading this item (for example after a quick second tap): wait for that download.
        if let existingTask = tasks[item.id]?.task {
            return try await withTaskCancellationHandler {
                try await existingTask.value
            } onCancel: {
                existingTask.cancel()
            }
        }

        guard let offlineItemsDirectory else { return item }

        // Registered before the first suspension point, so a second call can't start another download.
        let task = Task {
            await cleanUpTask?.value

            if let offlineItem = try await store.offlineItem(for: item) {
                return offlineItem
            }

            let filename = "\(item.id).\(item.format.lowercased())"
            let localURL = offlineItemsDirectory.appendingPathComponent(filename)

            downloadsInProgress[item.id] = 0
            defer { downloadsInProgress.removeValue(forKey: item.id) }

            let url = try await finchClient.streamURL(for: item)

            try await downloadSession.download(item, from: url, to: localURL) { progress in
                Task { @MainActor in self.updateProgress(progress, for: item) }
            }

            return try await storeDownloadedItem(item, filename: filename)
        }
        
        tasks[item.id] = Download(albumId: item.albumId, task: task)

        defer {
            if tasks[item.id]?.task == task {
                tasks.removeValue(forKey: item.id)
            }
        }

        // The download runs in an unstructured task (so it can be cancelled per item),
        // forward cancellation of the caller to it.
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func cancelDownloads<Success>(_ tasks: [Task<Success, any Error>]) async {
        tasks.forEach{ $0.cancel() }

        for task in tasks {
            _ = await task.result
        }
    }

    private func cancelDownloads<Success>(_ task: Task<Success, any Error>?) async {
        await cancelDownloads(task.map{ [$0] } ?? [])
    }

    /// Removes the offline files, ignoring files that don't exist (anymore).
    private func removeFiles(named filenames: [String]) throws {
        guard let offlineItemsDirectory else { return }

        for filename in Set(filenames) {
            do {
                try FileManager.default.removeItem(at: offlineItemsDirectory.appendingPathComponent(filename))
            } catch CocoaError.fileNoSuchFile {
                continue
            }
        }
    }
    
    /// Only updates a download that is still in progress, so a late progress update
    /// can't add an entry back after the download has ended.
    private func updateProgress(_ progress: Double, for item: Item) {
        guard downloadsInProgress[item.id] != nil else { return }

        downloadsInProgress[item.id] = progress
    }
}
