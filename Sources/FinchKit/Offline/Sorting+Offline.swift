//
//  Sorting+Offline.swift
//  FinchKit
//
//  Created by Stefan Klein Nulent on 18/12/2026.
//

import Foundation

extension Sorting {
    
    // MARK: - Functions
    
    /// Sorts offline values the way the server sorts its lists: by title then artist, by artist then title,
    /// or by the date added. Ties (and missing dates, which go last) are ordered by ID, so the order is stable.
    func sort<Value: Identifiable>(
        _ values: [Value],
        title: KeyPath<Value, String>,
        artist: KeyPath<Value, String>,
        addedAt: (Value) -> Date?
    ) -> [Value] where Value.ID: Comparable {
        values.sorted { lhs, rhs in
            let order: ComparisonResult
            
            switch key {
            case .title:
                order = compare(lhs[keyPath: title], rhs[keyPath: title], then: lhs[keyPath: artist], rhs[keyPath: artist])
            case .artist:
                order = compare(lhs[keyPath: artist], rhs[keyPath: artist], then: lhs[keyPath: title], rhs[keyPath: title])
            case .added:
                switch (addedAt(lhs), addedAt(rhs)) {
                case let (lhsDate?, rhsDate?):
                    order = direction == .ascending ? compare(lhsDate, rhsDate) : compare(rhsDate, lhsDate)
                case (nil, _?):
                    return false
                case (_?, nil):
                    return true
                case (nil, nil):
                    order = .orderedSame
                }
                
                return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
            }
            
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }
    
    
    
    // MARK: - Private Functions
    
    /// Compares by the primary values in the sorting's direction, then by the secondary values ascending.
    private func compare(_ lhs: String, _ rhs: String, then lhsSecondary: String, _ rhsSecondary: String) -> ComparisonResult {
        let primary = direction == .ascending ? lhs.localizedStandardCompare(rhs) : rhs.localizedStandardCompare(lhs)
        
        return primary == .orderedSame ? lhsSecondary.localizedStandardCompare(rhsSecondary) : primary
    }
    
    private func compare(_ lhs: Date, _ rhs: Date) -> ComparisonResult {
        lhs == rhs ? .orderedSame : (lhs < rhs ? .orderedAscending : .orderedDescending)
    }
}
