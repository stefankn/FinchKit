//
//  Error+Cancellation.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

extension Error {
    
    // MARK: - Properties
    
    /// Whether the error means the work was cancelled (for example a cancelled download), rather than failed.
    public var isCancellation: Bool {
        self is CancellationError || (self as? URLError)?.code == .cancelled
    }
}
