import Foundation

/// Finds the common elements of two integer sequences for the text comparison (CMP-006).
///
/// Large inputs are split at elements that occur exactly once on both sides (patience diff),
/// which gives readable results for source code; the gaps between them use Myers' algorithm. A
/// gap that would need more than ``maximumEdits`` steps counts as replaced, so the time stays
/// bounded for unrelated files.
enum SequenceAlignment {
    /// The bound of the edit search in one gap.
    static let maximumEdits = 1_500

    /// The matching index pairs, ascending on both sides.
    static func matches(_ left: [Int], _ right: [Int]) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        var stack: [(Range<Int>, Range<Int>)] = [(left.indices, right.indices)]
        while let (l, r) = stack.popLast() {
            var l = l, r = r
            while let a = l.first, let b = r.first, left[a] == right[b] {
                result.append((a, b))
                l = l.dropFirst()
                r = r.dropFirst()
            }
            while let a = l.last, let b = r.last, left[a] == right[b] {
                result.append((a, b))
                l = l.dropLast()
                r = r.dropLast()
            }
            if l.isEmpty || r.isEmpty { continue }
            let anchors = uniqueAnchors(left, l, right, r)
            if anchors.isEmpty {
                result.append(contentsOf: myers(left, l, right, r))
                continue
            }
            var previous = (l.lowerBound, r.lowerBound)
            for (a, b) in anchors {
                result.append((a, b))
                stack.append((previous.0 ..< a, previous.1 ..< b))
                previous = (a + 1, b + 1)
            }
            stack.append((previous.0 ..< l.upperBound, previous.1 ..< r.upperBound))
        }
        return result.sorted { $0.0 < $1.0 }
    }

    /// The elements that occur once in both ranges, reduced to the longest increasing sequence.
    private static func uniqueAnchors(_ left: [Int], _ l: Range<Int>, _ right: [Int], _ r: Range<Int>) -> [(Int, Int)] {
        // position, or -1 once the element occurred twice
        var inLeft: [Int: Int] = [:]
        for index in l { inLeft[left[index]] = inLeft[left[index]] == nil ? index : -1 }
        var inRight: [Int: Int] = [:]
        for index in r { inRight[right[index]] = inRight[right[index]] == nil ? index : -1 }
        let candidates: [(Int, Int)] = l.compactMap { index in
            guard inLeft[left[index]] == index, let partner = inRight[left[index]], partner >= 0 else { return nil }
            return (index, partner)
        }
        var tails: [Int] = []
        var previous = [Int?](repeating: nil, count: candidates.count)
        for (index, candidate) in candidates.enumerated() {
            var low = 0, high = tails.count
            while low < high {
                let middle = (low + high) / 2
                if candidates[tails[middle]].1 < candidate.1 { low = middle + 1 } else { high = middle }
            }
            previous[index] = low > 0 ? tails[low - 1] : nil
            if low == tails.count { tails.append(index) } else { tails[low] = index }
        }
        var result: [(Int, Int)] = []
        var current = tails.last
        while let index = current {
            result.append(candidates[index])
            current = previous[index]
        }
        return result.reversed()
    }

    /// Myers' greedy algorithm; empty when the ranges are further apart than ``maximumEdits``.
    private static func myers(_ left: [Int], _ l: Range<Int>, _ right: [Int], _ r: Range<Int>) -> [(Int, Int)] {
        let n = l.count, m = r.count
        let limit = min(n + m, maximumEdits)
        let offset = limit + 1
        var furthest = [Int](repeating: 0, count: 2 * limit + 3)
        var trace: [[Int]] = []
        for edits in 0 ... limit {
            // Only the diagonals this step can read are kept.
            trace.append(Array(furthest[(offset - edits - 1) ... (offset + edits + 1)]))
            for diagonal in stride(from: -edits, through: edits, by: 2) {
                let down = diagonal == -edits || (diagonal != edits && furthest[offset + diagonal - 1] < furthest[offset + diagonal + 1])
                var x = down ? furthest[offset + diagonal + 1] : furthest[offset + diagonal - 1] + 1
                while x < n, x - diagonal < m, x - diagonal >= 0, left[l.lowerBound + x] == right[r.lowerBound + x - diagonal] { x += 1 }
                furthest[offset + diagonal] = x
                if x >= n, x - diagonal >= m {
                    return backtrack(trace, edits: edits, diagonal: diagonal, end: (n, m), base: (l.lowerBound, r.lowerBound))
                }
            }
        }
        return []
    }

    private static func backtrack(_ trace: [[Int]], edits: Int, diagonal: Int, end: (Int, Int), base: (Int, Int)) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        var (x, y) = end
        for step in stride(from: edits, through: 0, by: -1) {
            let row = trace[step]
            func value(_ diagonal: Int) -> Int { row[diagonal + step + 1] }
            let diagonal = x - y
            if step == 0 {
                while x > 0, y > 0 {
                    x -= 1
                    y -= 1
                    result.append((base.0 + x, base.1 + y))
                }
                break
            }
            let down = diagonal == -step || (diagonal != step && value(diagonal - 1) < value(diagonal + 1))
            let previousDiagonal = down ? diagonal + 1 : diagonal - 1
            let previousX = value(previousDiagonal)
            let previousY = previousX - previousDiagonal
            while x > previousX, y > previousY {
                x -= 1
                y -= 1
                result.append((base.0 + x, base.1 + y))
            }
            x = previousX
            y = previousY
        }
        return result
    }
}
