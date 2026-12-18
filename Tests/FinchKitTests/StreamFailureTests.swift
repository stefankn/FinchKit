//
//  StreamFailureTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import AVFoundation
import Foundation
import Testing
@testable import FinchKit

struct StreamFailureTests {

    // MARK: - Private Functions

    /// An error as AVFoundation reports it, with the given error underneath.
    private func playerError(underlying: Error?) -> NSError {
        var userInfo: [String: Any] = [:]
        userInfo[NSUnderlyingErrorKey] = underlying
        return NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue, userInfo: userInfo)
    }



    // MARK: - Functions

    @Test(arguments: [URLError.Code.networkConnectionLost, .timedOut, .cannotConnectToHost, .notConnectedToInternet])
    func unreachableServerUnderneathIsServerUnreachable(code: URLError.Code) {
        #expect(StreamFailure(playerError(underlying: URLError(code))) == .serverUnreachable)
    }

    @Test func unreachableServerDeeperDownIsServerUnreachable() {
        let coreMediaError = NSError(domain: "CoreMediaErrorDomain", code: -12938, userInfo: [NSUnderlyingErrorKey: URLError(.networkConnectionLost)])

        #expect(StreamFailure(playerError(underlying: coreMediaError)) == .serverUnreachable)
    }

    @Test func httpErrorIsUnplayable() {
        // A 404 from the server, as CoreMedia reports it: no URL error underneath.
        let coreMediaError = NSError(domain: "CoreMediaErrorDomain", code: -12938)

        #expect(StreamFailure(playerError(underlying: coreMediaError)) == .unplayable)
    }

    @Test func otherURLErrorIsUnplayable() {
        #expect(StreamFailure(playerError(underlying: URLError(.badServerResponse))) == .unplayable)
    }

    @Test func errorWithoutUnderlyingErrorIsUnplayable() {
        #expect(StreamFailure(playerError(underlying: nil)) == .unplayable)
    }

    @Test func missingErrorIsUnplayable() {
        #expect(StreamFailure(nil) == .unplayable)
    }
}
