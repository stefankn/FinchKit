//
//  HTTPResponseValidationTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import Testing
@testable import FinchKit

struct HTTPResponseValidationTests {

    // MARK: - Functions

    @Test(arguments: [200, 204, 206])
    func successStatusPasses(statusCode: Int) throws {
        try makeResponse(statusCode: statusCode).validate()
    }

    @Test func notFoundThrowsNotFound() {
        #expect {
            try makeResponse(statusCode: 404).validate()
        } throws: { error in
            guard case APIError.notFound = error else { return false }
            return true
        }
    }

    @Test(arguments: [400, 401, 500, 503])
    func failureStatusThrowsFailure(statusCode: Int) {
        #expect {
            try makeResponse(statusCode: statusCode).validate()
        } throws: { error in
            guard case let APIError.failure(status, _) = error else { return false }
            return status.code == statusCode
        }
    }

    @Test func nonHTTPResponsePasses() throws {
        let response = URLResponse(url: URL(filePath: "/tmp/track.flac"), mimeType: nil, expectedContentLength: 0, textEncodingName: nil)

        try response.validate()
    }



    // MARK: - Private Functions

    private func makeResponse(statusCode: Int) -> URLResponse {
        HTTPURLResponse(url: URL(string: "http://localhost:25520/api/v1/items/1/stream")!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
    }
}
