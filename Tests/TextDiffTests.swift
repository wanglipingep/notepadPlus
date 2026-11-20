import XCTest
@testable import NotepadPlusCore

final class TextDiffTests: XCTestCase {
    private func diff(_ left: String, _ right: String, _ options: TextDiffOptions = TextDiffOptions()) -> TextDiffResult {
        TextDiffEngine.diff(left: left, right: right, options: options)
    }

    func testIdenticalTextHasNoHunks() {
        let result = diff("a\nb\nc\n", "a\nb\nc\n")
        XCTAssertTrue(result.isIdentical)
        XCTAssertEqual(result.rows.count, 3)
        XCTAssertEqual(result.rows.map(\.kind), [.equal, .equal, .equal])
    }

    func testEmptyInputs() {
        XCTAssertTrue(diff("", "").isIdentical)
        let added = diff("", "a\nb")
        XCTAssertEqual(added.addedLines, 2)
        XCTAssertEqual(added.rows.map(\.rightLine), [1, 2])
        let removed = diff("a\nb", "")
        XCTAssertEqual(removed.removedLines, 2)
    }

    func testTrailingNewlineDoesNotCreateALine() {
        XCTAssertTrue(diff("a\nb\n", "a\nb").isIdentical)
        XCTAssertEqual(diff("a\n\n", "a\n").removedLines, 1)
    }

    func testInsertDeleteAndChange() {
        let result = diff("one\ntwo\nthree\nfour", "one\n2\nthree\nfour\nfive")
        XCTAssertEqual(result.changedLines, 1)
        XCTAssertEqual(result.addedLines, 1)
        XCTAssertEqual(result.removedLines, 0)
        XCTAssertEqual(result.hunks.count, 2)
        let changed = result.rows.first { $0.kind == .changed }
        XCTAssertEqual(changed?.leftLine, 2)
        XCTAssertEqual(changed?.rightLine, 2)
        XCTAssertEqual(changed?.leftText, "two")
        XCTAssertEqual(changed?.rightText, "2")
    }

    func testInlineHighlightsMarkOnlyTheChangedWord() {
        let result = diff("let value = 10;", "let value = 20;")
        let row = result.rows[0]
        XCTAssertEqual(row.kind, .changed)
        XCTAssertEqual(row.leftHighlights, [NSRange(location: 12, length: 2)])
        XCTAssertEqual(row.rightHighlights, [NSRange(location: 12, length: 2)])
    }

    func testInlineHighlightsUseUTF16Offsets() {
        let result = diff("😀 name: a", "😀 name: b")
        let row = result.rows[0]
        XCTAssertEqual(row.leftHighlights, [NSRange(location: 9, length: 1)])
        let text = row.leftText as NSString
        XCTAssertEqual(text.substring(with: row.leftHighlights[0]), "a")
    }

    func testIgnoreTrailingWhitespace() {
        XCTAssertFalse(diff("a  \nb", "a\nb").isIdentical)
        XCTAssertTrue(diff("a  \nb", "a\nb", TextDiffOptions(whitespace: .ignoreTrailing)).isIdentical)
        XCTAssertFalse(diff("a b", "ab", TextDiffOptions(whitespace: .ignoreTrailing)).isIdentical)
    }

    func testIgnoreAllWhitespaceAndCase() {
        XCTAssertTrue(diff("a  b\tc", "abc", TextDiffOptions(whitespace: .ignoreAll)).isIdentical)
        XCTAssertFalse(diff("ABC", "abc").isIdentical)
        XCTAssertTrue(diff("ABC", "abc", TextDiffOptions(ignoreCase: true)).isIdentical)
    }

    func testCarriageReturnsDoNotCountAsDifferences() {
        XCTAssertTrue(diff("a\r\nb\r\n", "a\nb\n").isIdentical)
    }

    func testMovedBlockIsReportedAsRemoveAndAdd() {
        let result = diff("a\nb\nc\nd", "c\nd\na\nb")
        XCTAssertEqual(result.removedLines + result.changedLines, result.addedLines + result.changedLines)
        XCTAssertFalse(result.isIdentical)
    }

    // MARK: Correctness against a reference LCS

    private func lcsLength(_ a: [String], _ b: [String]) -> Int {
        var table = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 1...max(a.count, 1) where i <= a.count {
            for j in 1...max(b.count, 1) where j <= b.count {
                table[i][j] = a[i - 1] == b[j - 1]
                    ? table[i - 1][j - 1] + 1
                    : max(table[i - 1][j], table[i][j - 1])
            }
        }
        return table[a.count][b.count]
    }

    func testRandomInputsReconstructBothSidesAndAreMinimal() {
        var generator = SeededGenerator(seed: 42)
        for _ in 0..<400 {
            let alphabet = ["a", "b", "c", "d", "e"]
            let left = (0..<Int.random(in: 0...14, using: &generator)).map { _ in alphabet.randomElement(using: &generator)! }
            let right = (0..<Int.random(in: 0...14, using: &generator)).map { _ in alphabet.randomElement(using: &generator)! }
            let result = diff(left.joined(separator: "\n"), right.joined(separator: "\n"))

            var rebuiltLeft: [String] = []
            var rebuiltRight: [String] = []
            var equalCount = 0
            for row in result.rows {
                if row.leftLine != nil { rebuiltLeft.append(row.leftText) }
                if row.rightLine != nil { rebuiltRight.append(row.rightText) }
                if row.kind == .equal { equalCount += 1 }
            }
            XCTAssertEqual(rebuiltLeft, left, "left \(left) right \(right)")
            XCTAssertEqual(rebuiltRight, right, "left \(left) right \(right)")
            XCTAssertEqual(equalCount, lcsLength(left, right), "not minimal: \(left) vs \(right)")
        }
    }

    func testLineNumbersAreMonotonic() {
        var generator = SeededGenerator(seed: 7)
        let alphabet = ["x", "y", "z", "w"]
        let left = (0..<300).map { _ in alphabet.randomElement(using: &generator)! }
        let right = (0..<300).map { _ in alphabet.randomElement(using: &generator)! }
        let result = diff(left.joined(separator: "\n"), right.joined(separator: "\n"))
        var lastLeft = 0, lastRight = 0
        for row in result.rows {
            if let l = row.leftLine { XCTAssertEqual(l, lastLeft + 1); lastLeft = l }
            if let r = row.rightLine { XCTAssertEqual(r, lastRight + 1); lastRight = r }
        }
        XCTAssertEqual(lastLeft, left.count)
        XCTAssertEqual(lastRight, right.count)
    }

    // MARK: Scale

    func testLargeFileWithScatteredEditsIsFast() {
        let lines = (0..<200_000).map { "line \($0) value=\($0 % 97)" }
        var edited = lines
        for index in stride(from: 100, to: edited.count, by: 5_000) { edited[index] = "CHANGED \(index)" }
        edited.remove(at: 150_000)
        edited.insert("inserted", at: 70_000)
        let left = lines.joined(separator: "\n")
        let right = edited.joined(separator: "\n")

        let start = Date()
        let result = diff(left, right)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertFalse(result.isSimplified)
        XCTAssertEqual(result.changedLines, 40)
        XCTAssertEqual(result.addedLines, 1)
        XCTAssertEqual(result.removedLines, 1)
        XCTAssertLessThan(elapsed, 10, "diff took \(elapsed)s")
    }

    func testCompletelyDifferentLargeInputsStayBounded() {
        let left = (0..<40_000).map { "left \($0)" }.joined(separator: "\n")
        let right = (0..<40_000).map { "right \($0)" }.joined(separator: "\n")
        let start = Date()
        let result = TextDiffEngine.diff(left: left, right: right, workBudget: 20_000_000)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(result.changedLines, 40_000)
        XCTAssertLessThan(elapsed, 10, "diff took \(elapsed)s")
    }

    func testBudgetExhaustionDegradesToReplacement() {
        // Interleaved lines force real alignment work; a tiny budget must still
        // produce a valid (if coarse) result.
        let left = (0..<2_000).map { $0 % 2 == 0 ? "same \($0)" : "left \($0)" }.joined(separator: "\n")
        let right = (0..<2_000).map { $0 % 2 == 0 ? "same \($0)" : "right \($0)" }.joined(separator: "\n")
        let result = TextDiffEngine.diff(left: left, right: right, workBudget: 50)
        XCTAssertTrue(result.isSimplified)
        XCTAssertEqual(result.leftLineCount, 2_000)
        XCTAssertEqual(result.rows.compactMap(\.leftLine).count, 2_000)
        XCTAssertEqual(result.rows.compactMap(\.rightLine).count, 2_000)
    }

    func testHugeSingleLineIsTruncatedForDisplay() {
        let long = String(repeating: "x", count: 5_000_000)
        let result = diff(long + "A", long + "B")
        XCTAssertEqual(result.rows.count, 1)
        XCTAssertEqual(result.rows[0].kind, .changed)
        XCTAssertLessThan(result.rows[0].leftText.utf16.count, 10_000)
        XCTAssertTrue(result.rows[0].leftHighlights.isEmpty)
    }

    // MARK: Unified patch

    func testUnifiedPatch() {
        let result = diff("a\nb\nc\nd\ne\nf\ng\nh", "a\nb\nc\nX\ne\nf\ng\nh")
        let patch = TextDiffEngine.unifiedPatch(result, leftName: "old.txt", rightName: "new.txt", context: 2)
        XCTAssertEqual(patch, """
        --- old.txt
        +++ new.txt
        @@ -2,5 +2,5 @@
         b
         c
        -d
        +X
         e
         f

        """)
        XCTAssertEqual(TextDiffEngine.unifiedPatch(diff("a", "a"), leftName: "l", rightName: "r"), "")
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
