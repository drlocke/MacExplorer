import Foundation

/// The byte by byte comparison of two files (CMP-010).
public struct ByteComparison: Hashable, Sendable {
    /// The bytes of one row.
    public static let bytesPerRow = 16

    /// A row of bytes in which the files differ.
    public struct Row: Hashable, Sendable {
        /// The position of the first byte of the row.
        public var offset: Int64
        /// The left bytes, fewer than ``ByteComparison/bytesPerRow`` at the end of the file.
        public var left: [UInt8]
        /// The right bytes.
        public var right: [UInt8]

        /// A row.
        public init(offset: Int64, left: [UInt8], right: [UInt8]) {
            self.offset = offset
            self.left = left
            self.right = right
        }

        /// Whether the byte at `index` differs or exists on one side only.
        public func differs(at index: Int) -> Bool {
            let l = index < left.count ? left[index] : nil
            let r = index < right.count ? right[index] : nil
            return l != r
        }
    }

    /// The size of the left file.
    public var leftSize: Int64
    /// The size of the right file.
    public var rightSize: Int64
    /// The position of the first difference, `nil` for equal files.
    public var firstDifference: Int64?
    /// The differing bytes in the part both files have.
    public var differingBytes: Int64
    /// The rows that differ, at most as many as the comparison was asked for.
    public var rows: [Row]
    /// Whether more rows differ than ``rows`` lists.
    public var hasMoreRows: Bool

    /// A result.
    public init(leftSize: Int64, rightSize: Int64, firstDifference: Int64? = nil, differingBytes: Int64 = 0, rows: [Row] = [], hasMoreRows: Bool = false) {
        self.leftSize = leftSize
        self.rightSize = rightSize
        self.firstDifference = firstDifference
        self.differingBytes = differingBytes
        self.rows = rows
        self.hasMoreRows = hasMoreRows
    }

    /// Whether both files have the same contents.
    public var isEqual: Bool { firstDifference == nil }
    /// The bytes that only the longer file has.
    public var additionalBytes: Int64 { abs(leftSize - rightSize) }
}
