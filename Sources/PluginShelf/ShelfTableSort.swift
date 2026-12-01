import SwiftUI

extension Binding where Value: SortComparator {
    var tableSortOrder: Binding<[Value]> {
        Binding<[Value]>(
            get: { [wrappedValue] },
            set: { sorts in
                if let first = sorts.first, first != wrappedValue { wrappedValue = first }
            }
        )
    }
}
