import Foundation

extension Sequence {
    /// Sorts by the table's sort order, then by `tieBreak`.
    ///
    /// Many rows share a value (dozens of apps sit at 0% CPU). Without a tiebreak their order can
    /// change between samples, and every change makes the table move rows and re-measure them,
    /// which costs far more than the sort itself.
    func sorted(using order: [KeyPathComparator<Element>], tieBreak: (Element, Element) -> Bool) -> [Element] {
        sorted { lhs, rhs in
            for comparator in order {
                switch comparator.compare(lhs, rhs) {
                case .orderedAscending: return true
                case .orderedDescending: return false
                case .orderedSame: continue
                }
            }
            return tieBreak(lhs, rhs)
        }
    }
}
