//
//  QueuePlayerItem.swift
//  Finch
//
//  Created by Stefan Klein Nulent on 31/01/2025.
//

import Foundation
import AVFoundation

/// A player item that knows which queue item it plays, so nothing has to be kept track of separately:
/// the item goes when the player is done with it.
final class QueuePlayerItem: AVPlayerItem {

    // MARK: - Properties

    let item: Item



    // MARK: - Construction

    init(asset: AVAsset, item: Item) {
        self.item = item
        super.init(asset: asset, automaticallyLoadedAssetKeys: nil)
    }
}
