import Foundation

// MARK: - Options / model

/// Rules that decide whether two lines count as "the same" when comparing.
public struct TextDiffOptions: Equatable, Sendable {
    public enum Whitespace: String, CaseIterable, Sendable {
        /// Lines must match exactly.
        case exact
        /// Ignore spaces/tabs at the end of a line.
        case ignoreTrailing
        /// Ignore every space/tab (so `a  b` equals `ab`).
        case ignoreAll
    }

    public var whitespace: Whitespace
    public var ignoreCase: Bool

    public init(whitespace: Whitespace = .exact, ignoreCase: Bool = false) {
        self.whitespace = whitespace
        self.ignoreCase = ignoreCase
    }
}

public enum TextDiffRowKind: Equatable, Sendable {
    case equal
    /// Only on the left side.
    case removed
    /// Only on the right side.
    case added
    /// Replaced: both sides carry a line, with inline highlights.
    case changed
}

/// One aligned row of a side-by-side comparison.
public struct TextDiffRow: Equatable, Identifiable, Sendable {
    public let id: Int
    public let kind: TextDiffRowKind
    /// 1-based line numbers; `nil` where the side has no line.
    public let leftLine: Int?
    public let rightLine: Int?
    public let leftText: String
    public let rightText: String
    /// UTF-16 ranges inside `leftText` / `rightText` that differ (changed rows only).
    public let leftHighlights: [NSRange]
    public let rightHighlights: [NSRange]
}

public struct TextDiffResult: Equatable, Sendable {
    public let rows: [TextDiffRow]
    /// Row index ranges of each run of non-equal rows, in order.
    public let hunks: [Range<Int>]
    public let leftLineCount: Int
    public let rightLineCount: Int
    public let addedLines: Int
    public let removedLines: Int
    public let changedLines: Int
    /// The inputs were too different to align line by line within the work
    /// budget; some regions are shown as plain replacements.
    public let isSimplified: Bool

    public var isIdentical: Bool { hunks.isEmpty }
}

// MARK: - Engine

/// Line-based diff for the editor's file comparison.
///
/// Lines are interned to integers and aligned with a linear-space Myers
/// algorithm (as in GNU diff), after trimming the common head and tail. Work is
/// bounded: when the inputs are too different, the remaining region degrades to
/// a replacement instead of hanging the app. Safe to call off the main thread.
public enum TextDiffEngine {
    /// Upper bound on inner-loop steps before the aligner gives up refining.
    public static let defaultWorkBudget = 400_000_000
    /// Lines longer than this are shown truncated and never get inline highlights.
    public static let maxInlineLineLength = 4_000

    public static func splitLines(_ text: String) -> [Substring] {
        guard !text.isEmpty else { return [] }
        // "\r\n" is a single Character in Swift, so split on scalars after
        // normalising rather than relying on Character comparison.
        let normalized: String
        if text.utf8.contains(0x0D) {
            normalized = text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
        } else {
            normalized = text
        }
        var lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        // A trailing newline terminates the last line; it does not start another.
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines
    }

    public static func diff(
        left: String,
        right: String,
        options: TextDiffOptions = TextDiffOptions(),
        workBudget: Int = defaultWorkBudget
    ) -> TextDiffResult {
        let leftLines = splitLines(left)
        let rightLines = splitLines(right)
        return diff(leftLines: leftLines, rightLines: rightLines, options: options, workBudget: workBudget)
    }

    static func diff(
        leftLines: [Substring],
        rightLines: [Substring],
        options: TextDiffOptions,
        workBudget: Int
    ) -> TextDiffResult {
        // Intern normalised lines so comparisons are integer compares.
        var table: [String: Int] = [:]
        table.reserveCapacity(min(leftLines.count + rightLines.count, 1 << 20))
        func ids(_ lines: [Substring]) -> [Int] {
            lines.map { line in
                let key = normalizedKey(line, options: options)
                if let existing = table[key] { return existing }
                let next = table.count
                table[key] = next
                return next
            }
        }
        let leftIDs = ids(leftLines)
        let rightIDs = ids(rightLines)

        let aligner = LineAligner(a: leftIDs, b: rightIDs, budget: workBudget)
        aligner.run()

        var rows: [TextDiffRow] = []
        rows.reserveCapacity(max(leftLines.count, rightLines.count))
        var hunks: [Range<Int>] = []
        var added = 0, removed = 0, changed = 0

        var i = 0, j = 0
        while i < leftLines.count || j < rightLines.count {
            if i < leftLines.count, j < rightLines.count, !aligner.aChanged[i], !aligner.bChanged[j] {
                rows.append(TextDiffRow(
                    id: rows.count, kind: .equal,
                    leftLine: i + 1, rightLine: j + 1,
                    leftText: clip(leftLines[i]), rightText: clip(rightLines[j]),
                    leftHighlights: [], rightHighlights: []
                ))
                i += 1
                j += 1
                continue
            }
            // Gather the run of changes on both sides.
            var removedRun: [Int] = []
            var addedRun: [Int] = []
            while i < leftLines.count, aligner.aChanged[i] { removedRun.append(i); i += 1 }
            while j < rightLines.count, aligner.bChanged[j] { addedRun.append(j); j += 1 }
            let hunkStart = rows.count
            let paired = min(removedRun.count, addedRun.count)
            for n in 0..<paired {
                let l = leftLines[removedRun[n]]
                let r = rightLines[addedRun[n]]
                let highlights = inlineChanges(left: l, right: r)
                rows.append(TextDiffRow(
                    id: rows.count, kind: .changed,
                    leftLine: removedRun[n] + 1, rightLine: addedRun[n] + 1,
                    leftText: clip(l), rightText: clip(r),
                    leftHighlights: highlights.left, rightHighlights: highlights.right
                ))
                changed += 1
            }
            for n in paired..<removedRun.count {
                rows.append(TextDiffRow(
                    id: rows.count, kind: .removed,
                    leftLine: removedRun[n] + 1, rightLine: nil,
                    leftText: clip(leftLines[removedRun[n]]), rightText: "",
                    leftHighlights: [], rightHighlights: []
                ))
                removed += 1
            }
            for n in paired..<addedRun.count {
                rows.append(TextDiffRow(
                    id: rows.count, kind: .added,
                    leftLine: nil, rightLine: addedRun[n] + 1,
                    leftText: "", rightText: clip(rightLines[addedRun[n]]),
                    leftHighlights: [], rightHighlights: []
                ))
                added += 1
            }
            if rows.count > hunkStart { hunks.append(hunkStart..<rows.count) }
            // Safety: a malformed aligner result must never loop forever.
            if removedRun.isEmpty && addedRun.isEmpty { i += 1; j += 1 }
        }

        return TextDiffResult(
            rows: rows,
            hunks: hunks,
            leftLineCount: leftLines.count,
            rightLineCount: rightLines.count,
            addedLines: added,
            removedLines: removed,
            changedLines: changed,
            isSimplified: aligner.exhausted
        )
    }

    private static func clip(_ line: Substring) -> String {
        line.utf16.count > maxInlineLineLength * 2
            ? String(line.prefix(maxInlineLineLength * 2)) + "…"
            : String(line)
    }

    private static func normalizedKey(_ line: Substring, options: TextDiffOptions) -> String {
        var key = String(line)
        if key.utf8.last == 0x0D { key.removeLast() } // stray CR from CRLF files
        switch options.whitespace {
        case .exact:
            break
        case .ignoreTrailing:
            while let last = key.unicodeScalars.last, last == " " || last == "\t" {
                key.unicodeScalars.removeLast()
            }
        case .ignoreAll:
            key.unicodeScalars.removeAll { $0 == " " || $0 == "\t" || $0 == "\r" }
        }
        if options.ignoreCase { key = key.lowercased() }
        return key
    }

    // MARK: Inline (word level) differences

    private struct Token {
        let range: NSRange
        let id: Int
    }

    /// Highlights the parts of two lines that differ, using a token-level
    /// alignment (words, whitespace runs, single punctuation marks).
    static func inlineChanges(left: Substring, right: Substring) -> (left: [NSRange], right: [NSRange]) {
        guard left.utf16.count <= maxInlineLineLength, right.utf16.count <= maxInlineLineLength else {
            return ([], [])
        }
        var table: [String: Int] = [:]
        let l = tokenize(left, table: &table)
        let r = tokenize(right, table: &table)
        let aligner = LineAligner(a: l.map(\.id), b: r.map(\.id), budget: 2_000_000)
        aligner.run()
        return (mergedRanges(l, changed: aligner.aChanged), mergedRanges(r, changed: aligner.bChanged))
    }

    private static func mergedRanges(_ tokens: [Token], changed: [Bool]) -> [NSRange] {
        var result: [NSRange] = []
        for (index, token) in tokens.enumerated() where changed[index] {
            if let last = result.last, NSMaxRange(last) == token.range.location {
                result[result.count - 1] = NSRange(location: last.location, length: last.length + token.range.length)
            } else {
                result.append(token.range)
            }
        }
        return result
    }

    private static func tokenize(_ line: Substring, table: inout [String: Int]) -> [Token] {
        enum Class { case word, space, other }
        func classify(_ scalar: Unicode.Scalar) -> Class {
            if scalar == " " || scalar == "\t" { return .space }
            if scalar == "_" || CharacterSet.alphanumerics.contains(scalar) { return .word }
            return .other
        }
        var tokens: [Token] = []
        var current = ""
        var currentClass: Class?
        var start = 0
        var offset = 0
        func flush() {
            guard !current.isEmpty else { return }
            let id: Int
            if let existing = table[current] {
                id = existing
            } else {
                id = table.count
                table[current] = id
            }
            tokens.append(Token(range: NSRange(location: start, length: offset - start), id: id))
            current = ""
        }
        for scalar in line.unicodeScalars {
            let kind = classify(scalar)
            if kind != currentClass || kind == .other {
                flush()
                start = offset
                currentClass = kind
            }
            current.unicodeScalars.append(scalar)
            offset += scalar.utf16.count
        }
        flush()
        return tokens
    }

    // MARK: Unified patch

    /// Renders the result as a unified diff (`diff -u` style) for copying.
    public static func unifiedPatch(
        _ result: TextDiffResult,
        leftName: String,
        rightName: String,
        context: Int = 3
    ) -> String {
        guard !result.isIdentical else { return "" }
        var output = "--- \(leftName)\n+++ \(rightName)\n"
        let rows = result.rows
        var index = 0
        while index < rows.count {
            // Find the next hunk start, then extend while changes stay within 2*context.
            guard let first = result.hunks.first(where: { $0.upperBound > index }) else { break }
            var lo = max(0, first.lowerBound - context)
            lo = max(lo, index)
            var hi = min(rows.count, first.upperBound + context)
            var hunkIndex = result.hunks.firstIndex(of: first)! + 1
            while hunkIndex < result.hunks.count, result.hunks[hunkIndex].lowerBound - hi <= context {
                hi = min(rows.count, result.hunks[hunkIndex].upperBound + context)
                hunkIndex += 1
            }
            let slice = rows[lo..<hi]
            let leftStart = slice.compactMap(\.leftLine).first ?? 0
            let rightStart = slice.compactMap(\.rightLine).first ?? 0
            let leftCount = slice.filter { $0.leftLine != nil }.count
            let rightCount = slice.filter { $0.rightLine != nil }.count
            output += "@@ -\(leftCount == 0 ? max(0, leftStart - 1) : leftStart),\(leftCount) "
            output += "+\(rightCount == 0 ? max(0, rightStart - 1) : rightStart),\(rightCount) @@\n"
            for row in slice {
                switch row.kind {
                case .equal: output += " \(row.leftText)\n"
                case .removed: output += "-\(row.leftText)\n"
                case .added: output += "+\(row.rightText)\n"
                case .changed:
                    output += "-\(row.leftText)\n+\(row.rightText)\n"
                }
            }
            index = hi
        }
        return output
    }
}

// MARK: - Aligner (linear-space Myers)

/// Marks which elements of `a` were deleted and which of `b` were inserted.
/// Port of the GNU diff `compareseq` strategy: trim common ends, find the
/// middle snake from both directions, and recurse on the two halves.
final class LineAligner {
    private let a: [Int]
    private let b: [Int]
    private(set) var aChanged: [Bool]
    private(set) var bChanged: [Bool]
    private var budget: Int
    private(set) var exhausted = false

    private let forward: UnsafeMutablePointer<Int>
    private let backward: UnsafeMutablePointer<Int>
    private let offset: Int
    private let capacity: Int

    init(a: [Int], b: [Int], budget: Int) {
        self.a = a
        self.b = b
        self.aChanged = [Bool](repeating: false, count: a.count)
        self.bChanged = [Bool](repeating: false, count: b.count)
        self.budget = budget
        // Diagonals d = x - y live in [-(m+1), n+1].
        capacity = a.count + b.count + 3
        offset = b.count + 1
        forward = .allocate(capacity: capacity)
        backward = .allocate(capacity: capacity)
        forward.initialize(repeating: 0, count: capacity)
        backward.initialize(repeating: 0, count: capacity)
    }

    deinit {
        forward.deallocate()
        backward.deallocate()
    }

    func run() {
        compare(0, a.count, 0, b.count)
    }

    private func markReplaced(_ aLo: Int, _ aHi: Int, _ bLo: Int, _ bHi: Int) {
        for i in aLo..<aHi { aChanged[i] = true }
        for j in bLo..<bHi { bChanged[j] = true }
    }

    private func compare(_ aLo0: Int, _ aHi0: Int, _ bLo0: Int, _ bHi0: Int) {
        var aLo = aLo0, aHi = aHi0, bLo = bLo0, bHi = bHi0
        while aLo < aHi, bLo < bHi, a[aLo] == b[bLo] { aLo += 1; bLo += 1 }
        while aLo < aHi, bLo < bHi, a[aHi - 1] == b[bHi - 1] { aHi -= 1; bHi -= 1 }

        if aLo == aHi {
            for j in bLo..<bHi { bChanged[j] = true }
            return
        }
        if bLo == bHi {
            for i in aLo..<aHi { aChanged[i] = true }
            return
        }
        guard !exhausted, let split = middleSnake(aLo, aHi, bLo, bHi),
              // Both halves must be strictly smaller, or recursion would spin.
              (split.x - aLo) + (split.y - bLo) < (aHi - aLo) + (bHi - bLo),
              (aHi - split.x) + (bHi - split.y) < (aHi - aLo) + (bHi - bLo)
        else {
            markReplaced(aLo, aHi, bLo, bHi)
            return
        }
        compare(aLo, split.x, bLo, split.y)
        compare(split.x, aHi, split.y, bHi)
    }

    /// Returns a point on an optimal edit path near its middle.
    private func middleSnake(_ xoff: Int, _ xlim: Int, _ yoff: Int, _ ylim: Int) -> (x: Int, y: Int)? {
        let fd = forward + offset
        let bd = backward + offset
        let dmin = xoff - ylim
        let dmax = xlim - yoff
        let fmid = xoff - yoff
        let bmid = xlim - ylim
        var fmin = fmid, fmax = fmid
        var bmin = bmid, bmax = bmid
        let odd = (fmid - bmid) & 1 != 0

        fd[fmid] = xoff
        bd[bmid] = xlim

        var cost = 1
        while true {
            if fmin > dmin { fmin -= 1; fd[fmin - 1] = -1 } else { fmin += 1 }
            if fmax < dmax { fmax += 1; fd[fmax + 1] = -1 } else { fmax -= 1 }
            budget -= (fmax - fmin) / 2 + 1
            if budget < 0 { exhausted = true; return nil }

            var d = fmax
            while d >= fmin {
                let tlo = fd[d - 1], thi = fd[d + 1]
                var x = tlo >= thi ? tlo + 1 : thi
                var y = x - d
                let startX = x
                while x < xlim, y < ylim, a[x] == b[y] { x += 1; y += 1 }
                budget -= x - startX
                fd[d] = x
                if odd, bmin <= d, d <= bmax, bd[d] <= x { return (x, y) }
                d -= 2
            }

            if bmin > dmin { bmin -= 1; bd[bmin - 1] = Int.max } else { bmin += 1 }
            if bmax < dmax { bmax += 1; bd[bmax + 1] = Int.max } else { bmax -= 1 }

            d = bmax
            while d >= bmin {
                let tlo = bd[d - 1], thi = bd[d + 1]
                var x = tlo < thi ? tlo : thi - 1
                var y = x - d
                let startX = x
                while xoff < x, yoff < y, a[x - 1] == b[y - 1] { x -= 1; y -= 1 }
                budget -= startX - x
                bd[d] = x
                if !odd, fmin <= d, d <= fmax, x <= fd[d] { return (x, y) }
                d -= 2
            }
            cost += 1
            if cost > xlim - xoff + ylim - yoff + 2 { return nil }
        }
    }
}
