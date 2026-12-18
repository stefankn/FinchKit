//
//  StreamFailure.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

/// What went wrong when a stream failed to play.
enum StreamFailure: Equatable {

    /// The server couldn't be reached: the stream can be tried again.
    case serverUnreachable

    /// The track can't be played: the server answered with an error, or the file is broken.
    case unplayable



    // MARK: - Construction

    /// - Parameter error: The player item's error. AVFoundation puts the URL loading error, if any, underneath it.
    init(_ error: Error?) {
        let isServerUnreachable = Self.errors(in: error.map{ $0 as NSError }).contains { error in
            error.domain == NSURLErrorDomain && URLError(URLError.Code(rawValue: error.code)).isServerUnreachable
        }

        self = isServerUnreachable ? .serverUnreachable : .unplayable
    }



    // MARK: - Private Functions

    /// The error and every error underneath it.
    private static func errors(in error: NSError?) -> [NSError] {
        guard let error else { return [] }

        return [error] + error.underlyingErrors.flatMap{ errors(in: $0 as NSError) }
    }
}
