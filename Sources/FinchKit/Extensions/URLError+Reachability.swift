//
//  URLError+Reachability.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

extension URLError {

    // MARK: - Properties

    /// Whether the request failed because the server couldn't be reached, rather than because of what it answered.
    var isServerUnreachable: Bool {
        switch code {
        case .cannotFindHost,
             .cannotConnectToHost,
             .dnsLookupFailed,
             .networkConnectionLost,
             .notConnectedToInternet,
             .timedOut,
             .internationalRoamingOff,
             .dataNotAllowed,
             .secureConnectionFailed:
            true
        default:
            false
        }
    }
}
