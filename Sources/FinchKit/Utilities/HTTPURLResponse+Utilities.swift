//
//  HTTPURLResponse+Utilities.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 26/01/2025.
//

import Foundation

extension HTTPURLResponse {
    
    // MARK: - Properties
    
    var status: HTTPStatus {
        HTTPStatus(statusCode)
    }
}

extension URLResponse {

    // MARK: - Functions

    /// Throws when the response is an HTTP response with a non-2xx status.
    /// Non-HTTP responses (such as `file://` URLs) are accepted.
    func validate() throws {
        guard let response = self as? HTTPURLResponse, !response.status.isSuccess else { return }

        if response.status == .notFound {
            throw APIError.notFound
        } else {
            throw APIError.failure(response.status, nil)
        }
    }
}
