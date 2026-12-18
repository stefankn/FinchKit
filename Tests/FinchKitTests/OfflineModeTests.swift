//
//  OfflineModeTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Testing

/// Groups the suites that switch offline mode, a global flag in `UserDefaults`, so they never run at the same time.
@Suite(.serialized)
struct OfflineModeTests {}
