//
//  FileDownloader.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 31/01/2025.
//

import Foundation
import Factory

@MainActor
@Observable
public class FileDownloader: NSObject, URLSessionTaskDelegate {
    
    // MARK: - Private Properties
    
    @ObservationIgnored
    @Injected(\.finchClient) private var finchClient
    
    @ObservationIgnored
    @Injected(\.store) private var store
    
    private var tasks: [Item: Task<Item, any Error>] = [:]
    private var albumTasks: [Album.ID: Task<[Item], any Error>] = [:]
    private var progressObservationTasks: [Item: Task<Void, Never>] = [:]
    private var initiatedDownloads: [URL: Item] = [:]
    
    
    
    // MARK: - Properties
    
    public private(set) var downloadsInProgress: [Item: Double] = [:]
    
    
    
    // MARK: - Functions
    
    public func isAvailableOffline(_ item: Item) async -> Bool {
        (try? await store.isAvailableOffline(item)) == true
    }
    
    public func isAvailableOffline(_ album: Album) async -> Bool {
        (try? await store.isAvailableOffline(album)) == true
    }
    
    public func download(_ items: [Item], from album: Album) async throws -> [Item] {
        if !(try await store.isAvailableOffline(album)) {
            try await store.createOfflineAlbum(for: album)
        }
        
        let task = Task {
            try await withThrowingTaskGroup(of: Item.self, returning: [Item].self) { taskGroup in
                for item in items {
                    taskGroup.addTask {
                        do {
                            return try await self.download(item)
                        } catch where !Task.isCancelled && Self.isCancellation(error) {
                            // Only this item was cancelled (for example from its own menu),
                            // keep downloading the rest of the album.
                            return item
                        }
                    }
                }

                var updatedItems: [Item] = []
                for try await result in taskGroup {
                    updatedItems.append(result)
                }

                return updatedItems
            }
        }

        albumTasks[album.id] = task
        defer { albumTasks.removeValue(forKey: album.id) }

        return try await withTaskCancellationHandler {
            try await task.value.sorted()
        } onCancel: {
            task.cancel()
        }
    }
    
    public func download(_ item: Item, from album: Album? = nil) async throws -> Item {
        if let album, !(try await store.isAvailableOffline(album)) {
            try await store.createOfflineAlbum(for: album)
        }
        
        return try await download(item)
    }
    
    public func isDownloading(_ item: Item) -> Bool {
        tasks.keys.contains(where: { $0.id == item.id })
    }

    public func isDownloading(_ album: Album) -> Bool {
        albumTasks[album.id] != nil
    }
    
    public func deleteDownload(for item: Item) async throws -> Item {
        try await store.deleteOfflineItem(for: item)
        return try await delete(item)
    }
    
    public func deleteDownload(for album: Album, items: [Item]) async throws -> [Item] {
        albumTasks[album.id]?.cancel()
        
        try await store.deleteOfflineAlbum(for: album)
        
        return try await items.asyncMap{ try await delete($0) }.sorted()
    }
    
    
    
    // MARK: URLSessionsTaskDelegate Functions
    
    nonisolated public func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        guard let url = task.originalRequest?.url else { return }
        
        Task {
            guard let item = await initiatedDownloads[url] else { return }
            await MainActor.run { _ = initiatedDownloads.removeValue(forKey: url) }
            
            let progressTask = Task {
                for await progress in task.progressStream {
                    await MainActor.run {
                        self.downloadsInProgress[item] = progress
                    }
                }
            }
            
            await MainActor.run { progressObservationTasks[item] = progressTask }
        }
    }
    
    
    
    // MARK: - Private Functions
    
    private func download(_ item: Item) async throws -> Item {
        guard !isDownloading(item), try await !store.isAvailableOffline(item), let offlineItemsPath = URL.offlineItemsPath else { return item }
        
        let task = Task {
            let filename = "\(item.id).\(item.format.lowercased())"
            let localURL = offlineItemsPath.appendingPathComponent(filename)
            
            downloadsInProgress[item] = 0

            defer {
                cancelProgressObservation(for: item)

                if let key = downloadsInProgress.keys.first(where: { $0.id == item.id }) {
                    downloadsInProgress.removeValue(forKey: key)
                }
            }

            let url = try await finchClient.streamURL(for: item)
            initiatedDownloads[url] = item

            let (tempURL, response) = try await URLSession.shared.download(from: url, delegate: self)
            cancelProgressObservation(for: item)

            let fileManager = FileManager.default

            do {
                try response.validate()

                let size = try fileManager.attributesOfItem(atPath: tempURL.path())[.size] as? Int ?? 0
                guard size > 0 else { throw URLError(.zeroByteResource) }
            } catch {
                try? fileManager.removeItem(at: tempURL)
                throw error
            }

            try fileManager.createDirectory(at: offlineItemsPath, withIntermediateDirectories: true)

            if fileManager.fileExists(atPath: localURL.path()) {
                try fileManager.removeItem(at: localURL)
            }

            try fileManager.copyItem(at: tempURL, to: localURL)
            try fileManager.removeItem(at: tempURL)

            return try await store.createOfflineItem(for: item, filename: filename)
        }
        
        tasks[item] = task

        defer {
            if let key = tasks.keys.first(where: { $0.id == item.id }) {
                tasks.removeValue(forKey: key)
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

    private nonisolated static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
    
    private func delete(_ item: Item) async throws -> Item {
        tasks[item]?.cancel()
        
        if let key = downloadsInProgress.keys.first(where: { $0.id == item.id }) {
            downloadsInProgress.removeValue(forKey: key)
        }
        
        if let offlineURL = item.offlineURL {
            try FileManager.default.removeItem(at: offlineURL)
        }
        
        var item = item
        item.fileRemoved()
        
        return item
    }
    
    private func cancelProgressObservation(for item: Item) {
        if let key = progressObservationTasks.keys.first(where: { $0.id == item.id }) {
            progressObservationTasks[key]?.cancel()
            progressObservationTasks.removeValue(forKey: key)
        }
    }
}
