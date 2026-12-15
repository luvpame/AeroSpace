public typealias StrArrSlice = [String]

// The default ArraySlice that is shipped with Swift stdlib is wrong (my subjective opinion). Their subscript is not zero-based.
// Their Slice is not properly encapsulated
extension Array {
    public var slice: [Element] { self }
    public func slice(_ range: PartialRangeFrom<Int>) -> [Element]? { slice(range.lowerBound ..< count) }

    public func slice(_ range: Range<Int>) -> [Element]? {
        range.isSubRange(of: indices) ? Array(self[range]) : nil
    }
}

extension Range<Int> {
    func isSubRange(of outer: Range<Int>) -> Bool {
        outer.lowerBound <= self.lowerBound && self.upperBound <= outer.upperBound
    }
}
