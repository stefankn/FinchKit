//
//  Player.swift
//  Finch
//
//  Created by Stefan Klein Nulent on 26/01/2025.
//

import Combine
import OSLog
import MediaPlayer
import Factory
import FinchProtocol
#if os(iOS) || os(tvOS)
import UIKit
#else
import AppKit
#endif

@MainActor
@Observable
public final class Player {
    
    // MARK: - Private Properties
    
    @ObservationIgnored
    @Injected(\.finchClient) private var finchClient
    
    @ObservationIgnored
    @Injected(\.remoteControlServer) private var remoteControlServer

    @ObservationIgnored
    @Injected(\.store) private var store

    @ObservationIgnored
    @Injected(\.offlineState) private var offlineState

    private let player = AVQueuePlayer()
    /// Loads the upcoming items, see `loadNext()`.
    private var loadQueueTask: Task<Void, Never>?

    /// Loads the current item of a new queue, see `loadQueue(_:restorePlaybackPosition:startPosition:autoplay:)`.
    private var loadCurrentTask: Task<Void, Never>?

    /// Goes up with every queue that's loaded, so a load can tell whether a newer one replaced it.
    private var loadGeneration = 0

    /// The time observer, remote-command handlers and event listener, removed when the player is freed.
    private let registrations = Registrations()
    private var subscriptions: Set<AnyCancellable> = []
    
    /// Watches player items that play a downloaded file for failures, see `observeFailures(of:item:)`.
    private var failureObservations: [ObjectIdentifier: AnyCancellable] = [:]

    /// The player items at the last item change, see `stopObservingRemovedItems()`.
    private var previousPlayerItems: Set<ObjectIdentifier> = []

    /// Items whose downloaded file failed to play: they're streamed instead, or skipped offline.
    /// Forgotten when the queue is cleared, so a file that was downloaded again is tried again.
    private var itemsWithUnplayableFile: Set<Item.ID> = []
    
    /// The stream that was tried again after the server couldn't be reached, see `streamFailed(_:item:error:)`.
    /// Forgotten once something plays, so a stream that fails again later is tried again too.
    private var retriedStream: Item.QueueIdentity?
    
    /// Whether upcoming streams were taken out of the player because the server couldn't be reached.
    /// They're loaded again when the current track ends, see `playerItemFinished(_:)`.
    private var upcomingStreamsFailed = false
    
    /// The album artwork shown on the lock screen, see `loadNowPlayingArtwork(for:from:)`.
    private var nowPlayingArtwork: (albumId: Album.ID, artwork: MPMediaItemArtwork)?
    
    /// Loads `nowPlayingArtwork` for the album with the given id.
    private var nowPlayingArtworkTask: (albumId: Album.ID, task: Task<Void, Never>)?
    
    /// The album of the queue, if it plays one.
    private var currentAlbumId: Album.ID? {
        guard case .album(let album, _) = queue?.context else { return nil }
        return album.id
    }
    
    /// Whether a queue is being loaded, see `loadQueue(_:restorePlaybackPosition:startPosition:autoplay:)`.
    private var isLoadingQueue: Bool {
        loadCurrentTask?.isCancelled == false
    }
    
    private var isOfflineModeEnabled: Bool {
        offlineState.isOffline
    }
    
    
    
    // MARK: - Properties

    public private(set) var status: AVPlayer.TimeControlStatus = .paused
    public private(set) var artworkURL: URL?
    
    public private(set) var currentPlaybackPosition: Duration?
    
    /// Why playback stopped or skipped a track, to show the user. `nil` while it plays as it should.
    public private(set) var playbackError: PlaybackError?
    
    public private(set) var queue: Queue? {
        didSet {
            updateInfoCenter()
            Queue.save(queue, replacing: oldValue)
        }
    }
    
    /// Also while waiting, for example while a stream buffers: playback was asked for, so it can be paused.
    public var isPlaying: Bool {
        status != .paused
    }
    
    public var isPreviousTrackAvailable: Bool {
        guard let queue else { return false }
        
        return !queue.previousItems.isEmpty || queue.current == queue.context.items.first
    }
    
    public var isNextTrackAvailable: Bool {
        guard let queue else { return false }
        return !queue.nextItems.isEmpty
    }
    
    
    
    // MARK: - Construction
    
    public init(_ initialQueue: Queue? = nil) {
        player.actionAtItemEnd = .advance
        
        #if os(iOS)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        } catch {
            assertionFailure("Failed to configure `AVAudioSession`: \(error.localizedDescription)")
        }
        #endif
        
        setupRemoteControl()
        
        player
            .publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.statusUpdated($0) }
            .store(in: &subscriptions)
        
        player
            .publisher(for: \.currentItem)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.playerItemUpdated($0) }
            .store(in: &subscriptions)

        NotificationCenter.default
            .publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
            .compactMap{ $0.object as? AVPlayerItem }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.playerItemFinished($0) }
            .store(in: &subscriptions)

        let timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 10), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                
                self.currentPlaybackPosition = .seconds(time.seconds)
                self.storePlaybackPosition()
            }
        }
        registrations.timeObserver = (player, timeObserver)
        
        #if os(macOS)
        startEventListener()
        #endif
        
        if let initialQueue {
            queue = initialQueue
            Task { await refreshArtworkURL() }
        } else if let queue = Queue.saved() {
            loadQueue(queue, restorePlaybackPosition: true)
        }
    }
    
    
    
    // MARK: - Functions
    
    public func loadContext(_ context: Queue.Context, initialItem: Item, autoplay: Bool = true) {
        clearQueue()
        
        playbackError = nil
        
        let queue = Queue(context: context, initialItem: initialItem)
        loadQueue(queue, autoplay: autoplay)
    }
    
    public func play() {
        // Nothing to play, for example after a stream failed: load the current track again, where it was.
        if player.items().isEmpty, !isLoadingQueue, let queue {
            loadQueue(Queue(context: queue.context, initialItem: queue.current), restorePlaybackPosition: true, autoplay: true)
            return
        }
        
        player.play()
        
        updateInfoCenter()
    }
    
    public func pause() {
        player.pause()
        
        updateInfoCenter()
    }
    
    public func toggle() {
        isPlaying ? pause() : play()
    }
    
    public func play(_ item: Item) {
        guard let queue, queue.context.items.contains(item) else { return }
        
        loadQueueTask?.cancel()
        
        pause()
        removeAllPlayerItems()
        
        loadQueue(Queue(context: queue.context, initialItem: item), autoplay: true)
    }
    
    public func previous() {
        guard let queue else { return }
        
        if let position = currentPlaybackPosition, position > .seconds(10) || queue.current.queueIdentity == queue.context.items.first?.queueIdentity {
            Task { await seek(to: .zero) }
        } else if let previousItem = queue.previousItems.last {
            play(previousItem)
        }
    }
    
    public func next() {
        player.advanceToNextItem()
        Task { await seek(to: .zero) }
    }
    
    @discardableResult public func seek(to duration: Duration) async -> Bool {
        let isSuccess = await player.seek(to: duration)
        if isSuccess {
            storePlaybackPosition(isExact: true)
        }
        
        updateInfoCenter()
        
        return isSuccess
    }
    
    public func seek(to percentage: Double) async -> Bool {
        if let duration = queue?.current.duration {
            return await seek(to: .seconds(percentage * duration.seconds))
        }
        
        return false
    }
    
    public func seekBackward(_ duration: Duration) async {
        guard isPlaying, let currentPlaybackPosition else { return }
        
        let updatedDuration = currentPlaybackPosition - duration
        await seek(to: updatedDuration.seconds < 0 ? .zero : updatedDuration)
    }
    
    public func seekForward(_ duration: Duration) async {
        guard isPlaying, let currentPlaybackPosition, let currentDuration = queue?.current.duration else { return }
        
        let updatedDuration = currentPlaybackPosition + duration
        if updatedDuration < currentDuration {
            await seek(to: updatedDuration)
        }
    }
    
    public func isPlaying(_ item: Item, album: Album? = nil, playlist: Playlist? = nil) -> Bool {
        guard let queue else { return false }
        
        switch queue.context {
        case .album(let currentAlbum, _):
            return album?.id == currentAlbum.id && queue.current.id == item.id
        case .playlist(let currentPlaylist, _):
            return playlist?.id == currentPlaylist.id && queue.current.entryId == item.entryId
        case .singleton:
            return album == nil && playlist == nil && queue.current.id == item.id
        }
    }
    
    public func isAlbumLoaded(_ album: Album) -> Bool {
        if let queue, case let .album(currentAlbum, _) = queue.context, currentAlbum == album {
            return true
        }
        
        return false
    }
    
    public func clearQueue() {
        guard queue != nil else { return }

        loadCurrentTask?.cancel()
        loadQueueTask?.cancel()
        player.pause()
        
        queue = nil
        removeAllPlayerItems()
        itemsWithUnplayableFile.removeAll()
        retriedStream = nil
        playbackError = nil
        artworkURL = nil
    }
    
    /// Keeps the queue when the app goes offline or back online. Offline, a downloaded current track plays
    /// on and a streamed one is replaced by the first downloaded track from there (the queue is cleared
    /// when there's none). Either way the next tracks are loaded again, leaving out those that can't play now.
    public func offlineStateChanged() {
        guard let queue else { return }

        let currentPlayerItem = player.currentItem
        let isPlayingFile = (currentPlayerItem?.asset as? AVURLAsset)?.url.isFileURL == true

        if offlineState.isOffline && !isPlayingFile {
            // A track downloaded since it started streaming continues from its file, at the same position.
            let position = currentPlayerItem?.currentTime().seconds
            let wasPlaying = player.rate > 0 || status != .paused

            loadQueueTask?.cancel()
            removeAllPlayerItems()
            loadQueue(
                Queue(context: queue.context, initialItem: queue.current),
                // Without a player item, for example after a stream failed, from the saved position.
                restorePlaybackPosition: currentPlayerItem == nil,
                startPosition: position.flatMap { $0.isFinite ? .seconds($0) : nil },
                autoplay: wasPlaying
            )
        } else {
            updatePlayerItems()
        }
    }

    public func updateQueue(for item: Item) {
        guard let queue else { return }
        
        self.queue?.replace(item)
        
        // When the item is upcoming, update the player items. By item, as every copy in a playlist is updated.
        guard queue.nextItems.contains(where: { $0.id == item.id }) else { return }
        
        updatePlayerItems()
    }
    
    public func delete(_ entry: PlaylistEntry) {
        guard let queue, case .playlist = queue.context else { return }
        
        let isScheduled = queue.nextItems.contains(where: { $0.entryId == entry.id })
        self.queue?.delete(entry)
        
        if isScheduled {
            updatePlayerItems()
        }
    }
    
    
    
    // MARK: - Private Functions
    
    /// - Parameter startPosition: Where to start the current item, when it can be played.
    private func loadQueue(_ queue: Queue, restorePlaybackPosition: Bool = false, startPosition: Duration? = nil, autoplay: Bool = false) {
        self.queue = queue
        
        if !restorePlaybackPosition {
            UserDefaults.standard.remove(for: .playbackPosition)
        }
        
        loadCurrentTask?.cancel()
        loadGeneration += 1
        let generation = loadGeneration

        loadCurrentTask = Task {
            defer {
                if isCurrentLoad(generation) {
                    loadCurrentTask = nil
                }
            }
            
            await refreshArtworkURL()
            guard isCurrentLoad(generation) else { return }

            // The current item may not be playable (for example in offline mode when it isn't downloaded),
            // start at the first item that is.
            let loadedItem = await loadFirstPlayableItem(of: [queue.current] + queue.nextItems)
            guard isCurrentLoad(generation) else { return }

            guard let loadedItem else {
                clearQueue()
                return
            }

            let isCurrentItemLoaded = loadedItem.queueIdentity == queue.current.queueIdentity
            if !isCurrentItemLoaded {
                self.queue?.select(loadedItem)
            }

            if isCurrentItemLoaded, restorePlaybackPosition, let playbackPosition = UserDefaults.standard.integer(for: .playbackPosition) {
                await seek(to: Duration.seconds(playbackPosition))
            } else if isCurrentItemLoaded, let startPosition, startPosition > .zero {
                await seek(to: startPosition)
            }

            if autoplay, isCurrentLoad(generation) {
                play()
            }
        }
    }

    /// Whether a queue load is still wanted: it's cancelled by `clearQueue()`, and replaced by a newer queue.
    private func isCurrentLoad(_ generation: Int) -> Bool {
        !Task.isCancelled && generation == loadGeneration
    }

    /// Loads the upcoming items that aren't in the player yet. On iOS all of them, so the player moves on to
    /// the next track while the app is in the background; elsewhere only the next one.
    private func loadNext() {
        // Without a current item the queue is still being loaded, which loads the next items when it's done.
        guard let queue, player.currentItem != nil else { return }

        loadQueueTask?.cancel()

        let queuedItems = player.items().dropFirst().compactMap{ item(for: $0) }
        var items = Queue.itemsToLoad(nextItems: queue.nextItems, queuedItems: queuedItems)

        #if !os(iOS)
        items = queuedItems.isEmpty ? Array(items.prefix(1)) : []
        #endif

        guard !items.isEmpty else { return }

        loadQueueTask = Task {
            for item in items {
                guard !Task.isCancelled else { return }
                await load(item)
            }

            // Done, unless it was cancelled: then it's been replaced, or the queue was cleared.
            if !Task.isCancelled {
                loadQueueTask = nil
            }
        }
    }
    
    private func playerItemUpdated(_ playerItem: AVPlayerItem?) {
        guard let item = item(for: playerItem) else { return }
        
        Logger.player.debug("Player item changed to \(item.artist, privacy: .private) - \(item.title, privacy: .private)")
        
        queue?.select(item)
        loadNext()
        stopObservingRemovedItems()
    }

    /// Stops watching the player items that were played or skipped, as their observations keep them in memory.
    /// Items that left the player since the last item change are watched a little longer: a file that failed to
    /// open can make the player move past its item before the failure is handled, see `downloadedFileFailed(_:item:)`.
    private func stopObservingRemovedItems() {
        let playerItems = Set(player.items().map(ObjectIdentifier.init))
        let observedItems = playerItems.union(previousPlayerItems)

        failureObservations = failureObservations.filter{ observedItems.contains($0.key) }
        previousPlayerItems = playerItems
    }

    /// When the last item in the player played to its end, loads it again, paused at the start: the queue then
    /// shows the track that played last, and play plays it again. Offline, the queue can still hold tracks after
    /// it that can't be played.
    private func playerItemFinished(_ playerItem: AVPlayerItem) {
        let isLoadingNextItems = loadQueueTask?.isCancelled == false

        guard
            let queue,
            let item = item(for: playerItem),
            player.items().allSatisfy({ $0 === playerItem }),
            !isLoadingNextItems else { return }

        // The queue player can keep its rate without items, and would play the reloaded item straight away.
        pause()
        
        // Upcoming streams failed while this track played: try the next track again.
        if upcomingStreamsFailed, let nextItem = queue.nextItems.first {
            removeAllPlayerItems()
            loadQueue(Queue(context: queue.context, initialItem: nextItem), autoplay: true)
            return
        }
        
        removeAllPlayerItems()
        currentPlaybackPosition = .zero

        loadQueue(Queue(context: queue.context, initialItem: item))
    }

    private func item(for playerItem: AVPlayerItem?) -> Item? {
        (playerItem as? QueuePlayerItem)?.item
    }
    
    /// Loads the first item that can be played, and returns it.
    private func loadFirstPlayableItem(of items: [Item]) async -> Item? {
        for item in items {
            guard !Task.isCancelled else { return nil }

            if await load(item) {
                return item
            }
        }

        return nil
    }

    /// Inserts the item in the player, and returns whether it could be. Nothing is inserted once the task is cancelled.
    @discardableResult private func load(_ item: Item) async -> Bool {
        do {
            // Ask the store rather than trusting the (possibly saved) queued item: its download may have
            // been deleted or added since it was queued. A file that failed to play is treated as missing.
            let offlineItem = itemsWithUnplayableFile.contains(item.id) ? nil : try? await store.offlineItem(for: item)
            guard !Task.isCancelled else { return false }

            let finchClient = finchClient

            let url = try await PlaybackSource.url(offlineItem: offlineItem, isOfflineModeEnabled: isOfflineModeEnabled) {
                try await finchClient.streamURL(for: item)
            }

            guard let url, !Task.isCancelled else { return false }

            let playerItem = QueuePlayerItem(asset: AVURLAsset(url: url), item: item)

            guard player.canInsert(playerItem, after: nil) else { return false }

            player.insert(playerItem, after: nil)
            observeFailures(of: playerItem, item: item)

            return true
        } catch {
            Logger.player.error("Failed to load \(item.artist, privacy: .private) - \(item.title, privacy: .private) into the player: \(String(describing: error), privacy: .public)")
            return false
        }
    }
    
    private func removeAllPlayerItems() {
        failureObservations.removeAll()
        upcomingStreamsFailed = false
        player.removeAllItems()
    }
    
    /// Watches a player item for failing to open (`status`) or failing partway (`failedToPlayToEndTime`).
    /// A downloaded file is then streamed instead, see `downloadedFileFailed(_:item:)`, and a failed stream is
    /// tried again or skipped, see `streamFailed(_:item:error:)`.
    private func observeFailures(of playerItem: AVPlayerItem, item: Item) {
        let isFile = (playerItem.asset as? AVURLAsset)?.url.isFileURL == true
        
        let failedToOpen = playerItem.publisher(for: \.status)
            .filter{ $0 == .failed }
            .map{ [weak playerItem] _ in playerItem?.error }
        
        // The error of a failure partway is in the notification, not in the item.
        let failedPartway = NotificationCenter.default
            .publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: playerItem)
            .map{ $0.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error }
        
        failureObservations[ObjectIdentifier(playerItem)] = failedToOpen
            .merge(with: failedPartway)
            .first()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak playerItem] error in
                guard let self, let playerItem else { return }
                
                if isFile {
                    self.downloadedFileFailed(playerItem, item: item)
                } else {
                    self.streamFailed(playerItem, item: item, error: error)
                }
            }
    }
    
    /// Plays the item again without its downloaded file: streamed when online, skipped offline (see `load(_:)`).
    private func downloadedFileFailed(_ playerItem: AVPlayerItem, item: Item) {
        failureObservations[ObjectIdentifier(playerItem)] = nil
        
        guard let queue, queue.context.items.contains(where: { $0.queueIdentity == item.queueIdentity }) else { return }
        
        let error = playerItem.error.map{ "\($0)" } ?? "unknown error"
        Logger.player.error("Failed to play the downloaded file of \(item.artist, privacy: .private) - \(item.title, privacy: .private) (\(item.offlineFilename ?? "?", privacy: .private)): \(error, privacy: .public)")
        
        itemsWithUnplayableFile.insert(item.id)
        
        // The queue player may already have moved past an item that failed to open, so an item that's no
        // longer in the player was the current one too.
        let wasCurrentItem = player.currentItem === playerItem || !player.items().contains(playerItem)
        
        if wasCurrentItem {
            let position = playerItem.currentTime().seconds
            let wasPlaying = player.rate > 0 || status != .paused
            
            loadQueueTask?.cancel()
            removeAllPlayerItems()
            loadQueue(
                Queue(context: queue.context, initialItem: item),
                startPosition: position.isFinite ? .seconds(position) : nil,
                autoplay: wasPlaying
            )
        } else {
            // A preloaded next item: load the next items again.
            updatePlayerItems()
        }
    }
    
    /// When the server couldn't be reached, the connection monitor is told (it takes the app offline when the
    /// server is gone) and the current stream is tried again once, a few seconds later; if that fails too, it's
    /// paused where it failed. Failed upcoming streams are taken out of the player, so it doesn't run through
    /// them. Any other failure skips the track.
    private func streamFailed(_ playerItem: AVPlayerItem, item: Item, error: Error?) {
        failureObservations[ObjectIdentifier(playerItem)] = nil
        
        guard let queue, queue.context.items.contains(where: { $0.queueIdentity == item.queueIdentity }) else { return }
        
        let failure = StreamFailure(error)
        Logger.player.error("Failed to stream \(item.artist, privacy: .private) - \(item.title, privacy: .private) (\(String(describing: failure), privacy: .public)): \(error.map{ "\($0)" } ?? "unknown error", privacy: .public)")
        
        switch failure {
        case .serverUnreachable:
            offlineState.reportConnectionFailure()
            
            // The queue player may already have moved past an item that failed to open.
            let isPlayerItemGone = !player.items().contains(playerItem)
            let wasCurrentItem = player.currentItem === playerItem
                || (isPlayerItemGone && queue.current.queueIdentity == item.queueIdentity)
            
            if wasCurrentItem {
                retryStream(playerItem, item: item, queue: queue)
            } else {
                // An upcoming stream: take it and those after it out of the player.
                for upcomingItem in player.items().drop(while: { $0 !== playerItem }) {
                    failureObservations[ObjectIdentifier(upcomingItem)] = nil
                    player.remove(upcomingItem)
                }
                
                upcomingStreamsFailed = true
            }
        case .unplayable:
            if player.currentItem === playerItem, player.items().count > 1 {
                player.advanceToNextItem()
            } else {
                player.remove(playerItem)
            }
            
            // It was the last track: play loads it again, see `play()`.
            if player.items().isEmpty {
                pause()
            }
            
            showPlaybackError(.unplayable(item), for: .seconds(5))
        }
    }
    
    /// Empties the player and keeps the position the stream failed at, so `play()` loads it again from there.
    /// It's played again a few seconds later, once per stream; otherwise the user is told the server can't be
    /// reached. Nothing is loaded right away: with the server gone, that would fail again, and again.
    private func retryStream(_ playerItem: AVPlayerItem, item: Item, queue: Queue) {
        let position = playerItem.currentTime().seconds
        let shouldRetry = isPlaying && retriedStream != item.queueIdentity
        retriedStream = item.queueIdentity
        
        pause()
        loadQueueTask?.cancel()
        removeAllPlayerItems()
        self.queue?.select(item)
        
        if position.isFinite {
            currentPlaybackPosition = .seconds(position)
            storePlaybackPosition(isExact: true)
        }
        
        guard shouldRetry else {
            playbackError = .serverUnreachable
            return
        }
        
        let generation = loadGeneration
        
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            
            // Not when another queue was loaded, the queue was cleared, or playback was resumed meanwhile.
            guard let self, generation == self.loadGeneration, self.queue != nil, !self.isPlaying else { return }
            
            self.play()
        }
    }
    
    /// Shows the error, and hides it after `duration` unless another error replaced it.
    private func showPlaybackError(_ error: PlaybackError, for duration: Duration) {
        playbackError = error
        
        Task { [weak self] in
            try? await Task.sleep(for: duration)
            
            if self?.playbackError == error {
                self?.playbackError = nil
            }
        }
    }
    
    /// Something playing means the server can be reached again, and a stream that fails later is tried again.
    private func statusUpdated(_ status: AVPlayer.TimeControlStatus) {
        self.status = status
        
        if status == .playing {
            retriedStream = nil
            
            if playbackError == .serverUnreachable {
                playbackError = nil
            }
        }
    }
    
    private func refreshArtworkURL() async {
        guard let queue else {
            artworkURL = nil
            return
        }
        
        switch queue.context {
        case .album(let album, _):
            let artworkURL = await finchClient.artworkThumbnailURL(for: album)
            
            // The queue can have changed meanwhile.
            guard currentAlbumId == album.id else { return }
            
            if artworkURL != self.artworkURL {
                self.artworkURL = artworkURL
            }
            
            loadNowPlayingArtwork(for: album, from: artworkURL)
        case .singleton, .playlist:
            self.artworkURL = nil
        }
    }
    
    private func storePlaybackPosition(isExact: Bool = false) {
        if let currentPlaybackPosition {
            if isExact || Int(currentPlaybackPosition.seconds) % 10 == 0 {
                UserDefaults.standard.set(Int(currentPlaybackPosition.seconds), for: .playbackPosition)
            }
        } else {
            UserDefaults.standard.remove(for: .playbackPosition)
        }
    }
    
    private func updatePlayerItems() {
        guard let queue else { return }
        
        loadQueueTask?.cancel()
        
        let nextItems = Set(queue.nextItems.map(\.queueIdentity))
        
        for playerItem in player.items() where playerItem !== player.currentItem {
            guard let item = item(for: playerItem), nextItems.contains(item.queueIdentity) else { continue }
            
            failureObservations[ObjectIdentifier(playerItem)] = nil
            player.remove(playerItem)
        }
        
        loadNext()
    }
    
    /// Shows the current track on the lock screen. Synchronous, so a later update can't be overtaken by an
    /// earlier one; the album artwork is loaded apart from it, see `loadNowPlayingArtwork(for:from:)`.
    private func updateInfoCenter() {
        MPRemoteCommandCenter.shared().previousTrackCommand.isEnabled = queue?.previousItems.isEmpty == false
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = queue?.nextItems.isEmpty == false
        
        guard let queue else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        
        let item = queue.current
        var info: [String: Any] = [
            MPMediaItemPropertyArtist: item.artist,
            MPMediaItemPropertyTitle: item.title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentItem?.currentTime().seconds ?? 0,
            MPMediaItemPropertyPlaybackDuration: item.duration.seconds,
            MPNowPlayingInfoPropertyPlaybackRate: player.rate
        ]
        
        switch queue.context {
        case .album(let album, _):
            info[MPMediaItemPropertyAlbumTitle] = album.title
            
            // Only this album's artwork: another album's is left out until this one's is loaded.
            if let nowPlayingArtwork, nowPlayingArtwork.albumId == album.id {
                info[MPMediaItemPropertyArtwork] = nowPlayingArtwork.artwork
            }
        case .singleton, .playlist:
            break
        }
        
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    
    /// Loads the album's artwork for the lock screen, unless it's loaded or being loaded. A load for another
    /// album is cancelled, and a load that finishes after the album changed is dropped.
    private func loadNowPlayingArtwork(for album: Album, from url: URL?) {
        guard nowPlayingArtwork?.albumId != album.id, nowPlayingArtworkTask?.albumId != album.id else { return }
        
        nowPlayingArtworkTask?.task.cancel()
        nowPlayingArtworkTask = nil
        
        guard let url else { return }
        
        let task = Task { [weak self] in
            let data: Data?
            do {
                (data, _) = try await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad))
            } catch {
                if !error.isCancellation {
                    Logger.player.error("Failed to load the artwork of \(album.title, privacy: .private): \(String(describing: error), privacy: .public)")
                }
                data = nil
            }
            
            guard let self, !Task.isCancelled else { return }
            
            self.nowPlayingArtworkTask = nil
            
            guard self.currentAlbumId == album.id, let data, let artwork = Self.artwork(from: data) else { return }
            
            self.nowPlayingArtwork = (album.id, artwork)
            self.updateInfoCenter()
        }
        
        nowPlayingArtworkTask = (album.id, task)
    }
    
    private nonisolated static func artwork(from data: Data) -> MPMediaItemArtwork? {
        #if os(iOS) || os(tvOS)
        guard let image = UIImage(data: data) else { return nil }
        #else
        guard let image = NSImage(data: data) else { return nil }
        #endif
        
        return MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
    
    private func setupRemoteControl() {
        let commandCenter = MPRemoteCommandCenter.shared()
        
        addTarget(to: commandCenter.playCommand) { player, _ in player.play() }
        addTarget(to: commandCenter.pauseCommand) { player, _ in player.pause() }
        addTarget(to: commandCenter.changePlaybackPositionCommand) { player, event in
            if let event = event as? MPChangePlaybackPositionCommandEvent {
                Task { await player.seek(to: .seconds(event.positionTime)) }
            }
        }
        addTarget(to: commandCenter.previousTrackCommand) { player, _ in player.previous() }
        addTarget(to: commandCenter.nextTrackCommand) { player, _ in player.next() }
    }
    
    /// Adds a handler that doesn't keep the player in memory, and is removed when the player is freed.
    private func addTarget(to command: MPRemoteCommand, handler: @escaping (Player, MPRemoteCommandEvent) -> Void) {
        let token = command.addTarget { [weak self] event in
            guard let self else { return .commandFailed }
            
            handler(self, event)
            return .success
        }
        
        registrations.remoteCommands.append((command, token))
    }
    
    private func startEventListener() {
        // Weak here too: the inner handler's weak capture would otherwise make this task hold the player.
        registrations.eventListener = Task { [weak self, remoteControlServer] in
            do {
                try await remoteControlServer.start { [weak self] message in
                    guard let self else { return nil }
                    
                    Logger.player.debug("Received remote control message: \(String(describing: message), privacy: .private)")
                    
                    switch message {
                    case .nowPlayingInfo:
                        let nowPlayingInfo = await NowPlayingInfo(artist: self.queue?.current.artist, title: self.queue?.current.title)
                        let data = try JSONEncoder().encode(nowPlayingInfo)
                        return data
                    case .playPlaylist(let playlistId, let shuffle):
                        let playlist = try await self.finchClient.getPlaylist(for: playlistId)
                        var entries = try await self.finchClient.getEntries(for: playlist)
                        if shuffle {
                            entries = entries.shuffled()
                        }
                        
                        let items = entries.map{ $0.item }
                        if let item = items.first {
                            await self.loadContext(.playlist(playlist, items: items), initialItem: item)
                        }
                        
                        return nil
                    case .playAlbum(let albumId, let shuffle):
                        let album = try await self.finchClient.getAlbum(for: albumId)
                        var items = try await self.finchClient.getItems(for: album)
                        if shuffle {
                            items = items.shuffled()
                        }
                        
                        if let item = items.first {
                            await self.loadContext(.album(album, items: items), initialItem: item)
                        }
                        
                        return nil
                    case .playPreviousTrack:
                        await self.previous()
                        let result = PlayResult.track(await NowPlayingInfo(artist: self.queue?.current.artist, title: self.queue?.current.title))
                        return try JSONEncoder().encode(result)
                    case .playNextTrack:
                        let result: PlayResult
                        if await self.queue?.nextItems.isEmpty == true {
                            result = .unavailable("Current track is the last track in the queue")
                        } else {
                            await self.next()
                            result = .track(await NowPlayingInfo(artist: self.queue?.current.artist, title: self.queue?.current.title))
                        }
                        
                        return try JSONEncoder().encode(result)
                    case .play:
                        await self.play()
                        let result = PlayResult.track(await NowPlayingInfo(artist: self.queue?.current.artist, title: self.queue?.current.title))
                        return try JSONEncoder().encode(result)
                    case .pause:
                        await self.pause()
                        return nil
                    }
                }
            } catch {
                Logger.player.error("Remote control server stopped: \(String(describing: error), privacy: .public)")
            }
        }
    }
}



// MARK: - Registrations

extension Player {
    
    /// Removes the player's time observer and remote-command handlers, and stops its event listener, when
    /// the player is freed. A separate object, as the player's main actor `deinit` can't reach its properties.
    private final class Registrations: @unchecked Sendable {
        
        // MARK: - Properties
        
        var timeObserver: (player: AVPlayer, token: Any)?
        var remoteCommands: [(command: MPRemoteCommand, token: Any)] = []
        var eventListener: Task<Void, Never>?
        
        
        
        // MARK: - Construction
        
        deinit {
            if let timeObserver {
                timeObserver.player.removeTimeObserver(timeObserver.token)
            }
            
            for (command, token) in remoteCommands {
                command.removeTarget(token)
            }
            
            eventListener?.cancel()
        }
    }
}
