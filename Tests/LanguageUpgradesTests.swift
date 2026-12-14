import XCTest
@testable import NotepadPlusCore

final class LanguageUpgradesTests: XCTestCase {
    func testContentAutoDetectionRecognizesJSONAndSQLFast() {
        XCTAssertEqual(SyntaxLanguage.detectFromContent("{\"name\": \"NotepadPlus\", \"version\": 2}"), .json)
        XCTAssertEqual(SyntaxLanguage.detectFromContent("// comment\n{\n  \"enabled\": true\n}"), .json)
        XCTAssertEqual(SyntaxLanguage.detectFromContent("[{\"id\": 1}, {\"id\": 2}]"), .json)
        XCTAssertEqual(SyntaxLanguage.detectFromContent("-- report\nselect id, name from users where active = 1;"), .sql)
        XCTAssertEqual(SyntaxLanguage.detectFromContent("CREATE TABLE orders (id INT PRIMARY KEY);"), .sql)
        XCTAssertNil(SyntaxLanguage.detectFromContent("今天开会讨论需求，不涉及结构化数据。"))

        // Bounded O(1) sniff on a multi-megabyte JSON payload must stay sub-5ms.
        let largeJSON = "{\n" + String(repeating: "  \"item\": {\"a\": 1, \"b\": \"text\"},\n", count: 80_000) + "  \"end\": true\n}"
        let started = Date()
        XCTAssertEqual(SyntaxLanguage.detectFromContent(largeJSON), .json)
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.05)
    }

    func testJSONPathAtCaretStripCommentsAndEscapeRoundTrip() {
        let json = """
        {
          // comment
          "records": [
            {"id": 1, "name": "alpha"},
            {"id": 2, "user-name": "beta"}
          ]
        }
        """
        let ns = json as NSString
        let betaLoc = ns.range(of: "beta").location
        XCTAssertEqual(JSONFormatter.jsonPath(in: json, atUTF16Offset: betaLoc), "$.records[1]['user-name']")

        let alphaLoc = ns.range(of: "alpha").location
        XCTAssertEqual(JSONFormatter.jsonPath(in: json, atUTF16Offset: alphaLoc), "$.records[0].name")

        let stripped = JSONFormatter.stripComments(json)
        XCTAssertFalse(stripped.contains("// comment"))
        XCTAssertTrue(stripped.contains("\"beta\""))

        let raw = "line1\n\"quoted\"\\path\tend"
        let escaped = JSONFormatter.escapeString(raw)
        XCTAssertEqual(escaped, #"line1\n\"quoted\"\\path\tend"#)
        XCTAssertEqual(JSONFormatter.unescapeString(escaped), raw)
    }

    func testJSONMarkdownAndSQLOutlines() {
        let json = """
        {
          "meta": { "version": 1 },
          "users": [1, 2, 3],
          "settings": {}
        }
        """
        let jsonSymbols = FunctionListEngine.symbols(in: json, language: .json)
        XCTAssertEqual(jsonSymbols.map(\.name), ["meta", "users", "settings"])

        let md = """
        # Overview
        ```bash
        # not a heading
        ```
        ## Details
        ### Subtopic
        """
        let mdSymbols = FunctionListEngine.symbols(in: md, language: .markdown)
        XCTAssertEqual(mdSymbols.map(\.name), ["Overview", "Details", "Subtopic"])

        let sql = """
        -- schema
        CREATE TABLE IF NOT EXISTS `users` (
          id BIGINT PRIMARY KEY
        );
        CREATE OR REPLACE VIEW active_users AS SELECT * FROM users;
        CREATE INDEX idx_users_name ON users(name);
        """
        let sqlSymbols = FunctionListEngine.symbols(in: sql, language: .sql)
        XCTAssertEqual(sqlSymbols.map(\.name), ["users", "active_users", "idx_users_name"])
    }

    func testSQLFormatterMinifyCaseTransformAndValidation() {
        let raw = "select u.id, count(o.id) as cnt from users u left join orders o on u.id = o.user_id where u.status = 'active''s' and o.total > 100 group by u.id order by cnt desc limit 10;"
        let formatted = SQLFormatter.format(raw, indentWidth: 2, uppercaseKeywords: true)
        XCTAssertTrue(formatted.contains("SELECT u.id,\n  COUNT(o.id) AS cnt"))
        XCTAssertTrue(formatted.contains("\nFROM users u"))
        XCTAssertTrue(formatted.contains("\nLEFT JOIN orders o"))
        XCTAssertTrue(formatted.contains("'active''s'"))
        XCTAssertTrue(formatted.contains("\nGROUP BY u.id"))
        XCTAssertTrue(formatted.contains("\nORDER BY cnt DESC"))

        let minified = SQLFormatter.minify("-- leading comment\n" + formatted)
        XCTAssertFalse(minified.contains("\n"))
        XCTAssertFalse(minified.contains("leading comment"))
        XCTAssertTrue(minified.contains("'active''s'"))

        let lower = SQLFormatter.transformKeywords("SELECT 'FROM' AS `select` FROM users -- SELECT", uppercase: false)
        XCTAssertTrue(lower.hasPrefix("select 'FROM' as `select` from users -- SELECT"))

        XCTAssertNil(SQLFormatter.validateStructure(formatted))
        let unclosedQuote = SQLFormatter.validateStructure("SELECT 'unterminated FROM users;")
        XCTAssertNotNil(unclosedQuote)
        let unclosedParen = SQLFormatter.validateStructure("SELECT * FROM (SELECT 1;")
        XCTAssertNotNil(unclosedParen)
    }

    func testSQLAndMarkdownPerformanceOnLargeInputs() {
        let largeSQL = String(repeating: "select id, name, count(*) from users where status = 'ok' group by id order by id desc;\n", count: 2_000)
        let t0 = Date()
        let formatted = SQLFormatter.format(largeSQL)
        let sqlElapsed = Date().timeIntervalSince(t0)
        XCTAssertFalse(formatted.isEmpty)
        XCTAssertLessThan(sqlElapsed, 1.5)

        let largeMD = (1...2_000).map { "## Section \($0)\n\n普通中文段落内容，无复杂内联语法，测试快速路径渲染性能。\n" }.joined(separator: "\n")
        let t1 = Date()
        let body = MarkdownHTMLRenderer.renderBody(largeMD, emptyMessage: "空")
        let mdElapsed = Date().timeIntervalSince(t1)
        XCTAssertTrue(body.contains("Section 2000"))
        XCTAssertLessThan(mdElapsed, 0.5)
    }

    func testEncodingTransformationsBase64AndURL() {
        let sample = "Hello 你好 +/="
        let encoded = TextTransformation.base64Encode.apply(to: sample)
        XCTAssertEqual(TextTransformation.base64Decode.apply(to: encoded), sample)

        // URL-safe base64 without padding (JWT-style)
        let urlSafeUnpadded = encoded
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        XCTAssertEqual(TextTransformation.base64Decode.apply(to: urlSafeUnpadded), sample)

        let query = "a=1&name=雅江 项目"
        let urlEncoded = TextTransformation.urlEncode.apply(to: query)
        XCTAssertFalse(urlEncoded.contains(" "))
        XCTAssertTrue(urlEncoded.contains("%"))
        XCTAssertEqual(TextTransformation.urlDecode.apply(to: urlEncoded), query)
    }

    func testRemoveEmptyLinesWholeDocumentAndAffixes() {
        let raw = "first\n\n   \nsecond\n\t\nthird"
        let cleaned = LineEditingEngine.apply(.removeEmptyLines, to: raw, selection: NSRange(location: 0, length: 0), language: .plainText)
        XCTAssertEqual(cleaned.text, "first\nsecond\nthird")

        let affixedSkip = LineEditingEngine.addAffixes(
            to: "alpha\n\nbeta",
            selection: NSRange(location: 0, length: 0),
            prefix: "'",
            suffix: "',",
            skipEmptyLines: true
        )
        XCTAssertEqual(affixedSkip.text, "'alpha',\n\n'beta',")

        let affixedInclude = LineEditingEngine.addAffixes(
            to: "alpha\n\nbeta",
            selection: NSRange(location: 0, length: 0),
            prefix: "- ",
            suffix: "",
            skipEmptyLines: false
        )
        XCTAssertEqual(affixedInclude.text, "- alpha\n- \n- beta")
    }

    func testBookmarkLineOperationsAndExtractMatchingLines() {
        let log = "INFO start\nERROR db timeout\nINFO retry\nERROR auth failed\nINFO done"
        let bookmarks: Set<Int> = [2, 4]

        let extractedBookmarks = BookmarkLineOperations.extractBookmarkedLines(from: log, bookmarks: bookmarks)
        XCTAssertEqual(extractedBookmarks.lineCount, 2)
        XCTAssertEqual(extractedBookmarks.text, "ERROR db timeout\nERROR auth failed")

        let removed = BookmarkLineOperations.filterLines(in: log, bookmarks: bookmarks, keepOnlyBookmarked: false)
        XCTAssertEqual(removed.text, "INFO start\nINFO retry\nINFO done")
        XCTAssertEqual(removed.removedCount, 2)

        let kept = BookmarkLineOperations.filterLines(in: log, bookmarks: bookmarks, keepOnlyBookmarked: true)
        XCTAssertEqual(kept.text, "ERROR db timeout\nERROR auth failed")
        XCTAssertEqual(kept.removedCount, 3)

        XCTAssertEqual(BookmarkLineOperations.invertBookmarks(lineCount: 5, bookmarks: bookmarks), Set([1, 3, 5]))

        let matches = (try? SearchEngine.matches(in: log, query: "ERROR", options: SearchOptions())) ?? []
        XCTAssertEqual(BookmarkLineOperations.lineNumbers(for: matches, in: log), Set([2, 4]))

        let extracted = BookmarkLineOperations.extractMatchingLines(from: log, matchRanges: matches)
        XCTAssertEqual(extracted.lineCount, 2)
        XCTAssertEqual(extracted.text, "ERROR db timeout\nERROR auth failed")
    }
}
