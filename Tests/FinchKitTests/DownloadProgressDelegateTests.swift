//
//  DownloadProgressDelegateTests.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation
import os
import Testing
@testable import FinchKit

struct DownloadProgressDelegateTests {

    // MARK: - Functions

    @Test func reportsProgressOfCreatedTask() {
        let (delegate, values) = makeDelegate()
        let task = makeTask()

        delegate.urlSession(.shared, didCreateTask: task)
        task.progress.totalUnitCount = 4
        task.progress.completedUnitCount = 1
        task.progress.completedUnitCount = 4

        #expect(values.withLock { $0 }.suffix(2) == [0.25, 1])
    }

    @Test func reportsNothingAfterInvalidate() {
        let (delegate, values) = makeDelegate()
        let task = makeTask()

        delegate.urlSession(.shared, didCreateTask: task)
        task.progress.totalUnitCount = 4
        delegate.invalidate()
        let countAtInvalidate = values.withLock { $0.count }
        task.progress.completedUnitCount = 2

        #expect(values.withLock { $0.count } == countAtInvalidate)
    }

    @Test func doesNotObserveTaskCreatedAfterInvalidate() {
        let (delegate, values) = makeDelegate()
        let task = makeTask()

        delegate.invalidate()
        delegate.urlSession(.shared, didCreateTask: task)
        task.progress.totalUnitCount = 4
        task.progress.completedUnitCount = 2

        #expect(values.withLock { $0 }.isEmpty)
    }



    // MARK: - Private Functions

    private func makeDelegate() -> (DownloadProgressDelegate, OSAllocatedUnfairLock<[Double]>) {
        let values = OSAllocatedUnfairLock<[Double]>(initialState: [])
        let delegate = DownloadProgressDelegate { progress in
            values.withLock { $0.append(progress) }
        }

        return (delegate, values)
    }

    private func makeTask() -> URLSessionTask {
        // Never resumed, so no request is made.
        URLSession.shared.downloadTask(with: URL(string: "http://localhost:25520/api/v1/items/1/stream")!)
    }
}
