//
//  ErrorCancellationTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

struct ErrorCancellationTests {
    
    // MARK: - Functions
    
    @Test func cancellationsAreRecognized() {
        #expect(CancellationError().isCancellation)
        #expect(URLError(.cancelled).isCancellation)
    }
    
    @Test func failuresAreNotCancellations() {
        #expect(!URLError(.notConnectedToInternet).isCancellation)
        #expect(!APIError.unavailableOffline.isCancellation)
        #expect(!CocoaError(.fileNoSuchFile).isCancellation)
    }
}
