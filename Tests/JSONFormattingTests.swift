import XCTest
@testable import NotepadPlusCore

final class JSONFormattingTests: XCTestCase {
    func testPreservesKeyOrderDuplicateKeysNumbersAndEscapes() throws {
        let source = #"{"z":1,"a":2,"z":3,"big":12345678901234567890,"dec":1.10,"exp":1E+5,"s":"\u4e2d\/\"x\""}"#
        let result = try JSONFormatter.format(source)
        XCTAssertFalse(result.wasRepaired)
        XCTAssertEqual(result.text, #"""
        {
          "z": 1,
          "a": 2,
          "z": 3,
          "big": 12345678901234567890,
          "dec": 1.10,
          "exp": 1E+5,
          "s": "\u4e2d\/\"x\""
        }
        """#)
    }

    func testEmptyContainersNestedAndNonASCII() throws {
        let result = try JSONFormatter.format(#"{"名称":"记事本","a":{},"b":[],"c":[{"d":[1,{}]}]}"#)
        XCTAssertEqual(result.text, """
        {
          "名称": "记事本",
          "a": {},
          "b": [],
          "c": [
            {
              "d": [
                1,
                {}
              ]
            }
          ]
        }
        """)
    }

    func testFormattingIsIdempotentAndMinifyRoundTrips() throws {
        let source = #"{"a":[1,2,{"b":null,"c":true}],"d":"x , : { } [ ]"}"#
        let pretty = try JSONFormatter.format(source).text
        XCTAssertEqual(try JSONFormatter.format(pretty).text, pretty)
        XCTAssertEqual(try JSONFormatter.minify(pretty).text, source)
    }

    func testCommentsArePreservedAndLineCommentsAlwaysEndTheLine() throws {
        let source = """
        {
          // 同步配置
          "a": 1, /* 内联 */ "b": [2, // 行尾
          3]
        }
        """
        let pretty = try JSONFormatter.format(source)
        XCTAssertFalse(pretty.wasRepaired)
        XCTAssertTrue(pretty.text.contains("// 同步配置\n"))
        XCTAssertTrue(pretty.text.contains("/* 内联 */"))
        XCTAssertTrue(pretty.text.contains("// 行尾\n"))

        let minified = try JSONFormatter.minify(source).text
        XCTAssertTrue(minified.contains("// 行尾\n"), "line comment must not swallow following tokens")
        XCTAssertEqual(try JSONFormatter.format(minified).text, try JSONFormatter.format(pretty.text).text)
    }

    func testRepairsTrailingCommasSingleQuotesAndBareKeys() throws {
        let result = try JSONFormatter.format("{group: 'it\\'s \"ok\"', list: [1, 2,], }")
        XCTAssertTrue(result.wasRepaired)
        XCTAssertEqual(result.text, #"""
        {
          "group": "it's \"ok\"",
          "list": [
            1,
            2
          ]
        }
        """#)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(result.text.utf8)) as? [String: Any])
        XCTAssertEqual(object["group"] as? String, #"it's "ok""#)
    }

    func testJSONLinesAreFormattedRecordByRecord() throws {
        let result = try JSONFormatter.minify("{\"a\": 1}\n\n{\"b\": [2]}\n")
        XCTAssertEqual(result.text, "{\"a\":1}\n{\"b\":[2]}")
    }

    func testSortingKeysIsExplicitAndStable() throws {
        let result = try JSONFormatter.formatSortingKeys(#"{"b":1,"a":{"d":1,"c":2},"b":0}"#)
        XCTAssertEqual(result.text, """
        {
          "a": {
            "c": 2,
            "d": 1
          },
          "b": 1,
          "b": 0
        }
        """)
        XCTAssertThrowsError(try JSONFormatter.formatSortingKeys("{\"a\":1 // c\n}")) { error in
            XCTAssertEqual(error as? JSONFormattingError, .commentsPreventKeySorting)
        }
    }

    func testInvalidInputReportsLineAndColumnAndNeverReturnsGarbage() {
        let cases: [(String, Int, Int)] = [
            ("{\n  \"a\": 1\n  \"b\": 2\n}", 3, 3),     // missing comma
            ("{\"a\": \"unterminated}", 1, 7),
            ("[1, 2", 1, 6),
            ("{\"a\": 1}}", 1, 9),
            ("{\"a\": 01}", 1, 7),
            ("[1,,2]", 1, 4),
            ("{\"a\" 1}", 1, 6),
            ("{\"中文\": x}", 1, 8)
        ]
        for (source, line, column) in cases {
            XCTAssertThrowsError(try JSONFormatter.format(source), source) { error in
                guard case let .syntax(actualLine, actualColumn, _, _)? = error as? JSONFormattingError else {
                    return XCTFail("unexpected error \(error) for \(source)")
                }
                XCTAssertEqual(actualLine, line, source)
                XCTAssertEqual(actualColumn, column, source)
            }
        }
        XCTAssertThrowsError(try JSONFormatter.format("  \n ")) { error in
            XCTAssertEqual(error as? JSONFormattingError, .emptyInput)
        }
    }

    func testSelectionKeepsSurroundingWhitespaceAndLineIndent() throws {
        let text = "let config = {\"a\":1,\"b\":[2]}\nnext line"
        let ns = text as NSString
        let selection = ns.range(of: "{\"a\":1,\"b\":[2]}\n")
        let edit = try XCTUnwrap(try JSONFormatter.planEdit(in: text, selection: selection, isJSONDocument: false))
        XCTAssertTrue(edit.selectsResult)
        let output = ns.replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertEqual(output, "let config = {\n  \"a\": 1,\n  \"b\": [\n    2\n  ]\n}\nnext line")

        let indented = "    {\"a\":1}"
        let indentedEdit = try XCTUnwrap(try JSONFormatter.planEdit(
            in: indented,
            selection: NSRange(location: 4, length: 7),
            isJSONDocument: false
        ))
        XCTAssertEqual(indentedEdit.replacement, "{\n      \"a\": 1\n    }")
    }

    func testNoSelectionInPlainTextFormatsWholeDocumentThenCaretLine() throws {
        let whole = #"{"id":"cn/x","created":0}"#
        let wholeEdit = try XCTUnwrap(try JSONFormatter.planEdit(
            in: whole, selection: NSRange(location: 3, length: 0), isJSONDocument: false
        ))
        XCTAssertEqual(wholeEdit.range, NSRange(location: 0, length: (whole as NSString).length))
        XCTAssertFalse(wholeEdit.selectsResult)

        let log = "2026-11-20 INFO response={\"ok\":true}\nsecond line"
        let logEdit = try XCTUnwrap(try JSONFormatter.planEdit(
            in: log, selection: NSRange(location: 5, length: 0), isJSONDocument: false
        ))
        XCTAssertEqual((log as NSString).substring(with: logEdit.range), "{\"ok\":true}")
        XCTAssertEqual(logEdit.replacement, "{\n  \"ok\": true\n}")

        XCTAssertNil(try JSONFormatter.planEdit(
            in: "{\n  \"a\": 1\n}\n", selection: NSRange(location: 0, length: 0), isJSONDocument: true
        ))
    }

    func testErrorOffsetIsRelativeToWholeDocument() {
        let text = "line one\nvalue = {\"a\": 1 \"b\": 2}"
        let ns = text as NSString
        let selection = ns.range(of: "{\"a\": 1 \"b\": 2}")
        XCTAssertThrowsError(try JSONFormatter.planEdit(in: text, selection: selection, isJSONDocument: false)) { error in
            guard case let .syntax(line, column, offset, _)? = error as? JSONFormattingError else {
                return XCTFail("unexpected \(error)")
            }
            XCTAssertEqual(line, 2)
            XCTAssertEqual(column, 17)
            XCTAssertEqual(ns.substring(with: NSRange(location: offset, length: 3)), "\"b\"")
        }
    }

    func testSelectionWithSurroundingTextFormatsInnerJSONSpan() throws {
        let text = "2026-11-20 INFO response={\"ok\":true,\"n\":[1]} done\nnext"
        let ns = text as NSString
        let selection = ns.lineRange(for: NSRange(location: 0, length: 0))
        let edit = try XCTUnwrap(try JSONFormatter.planEdit(in: text, selection: selection, isJSONDocument: false))
        XCTAssertTrue(edit.selectsResult)
        XCTAssertEqual(ns.substring(with: edit.range), "{\"ok\":true,\"n\":[1]}")
        XCTAssertEqual(edit.replacement, "{\n  \"ok\": true,\n  \"n\": [\n    1\n  ]\n}")
    }

    func testPlainTextWithMultilineJSONAndPrefixFallsBackToDocumentSpan() throws {
        let text = "接口返回：\n{\"object\":\"list\",\n\"data\":[{\"id\":\"cn/x\"}]}\n以上"
        let ns = text as NSString
        let edit = try XCTUnwrap(try JSONFormatter.planEdit(
            in: text, selection: NSRange(location: 0, length: 0), isJSONDocument: false
        ))
        XCTAssertEqual(ns.substring(with: edit.range).first, "{")
        XCTAssertEqual(ns.substring(with: edit.range).last, "}")
        let output = ns.replacingCharacters(in: edit.range, with: edit.replacement)
        XCTAssertTrue(output.hasPrefix("接口返回：\n{\n  \"object\": \"list\""))
        XCTAssertTrue(output.hasSuffix("}\n以上"))
    }

    func testJSONDocumentNeverFormatsAPartialSpan() {
        let text = "garbage {\"a\":1}"
        XCTAssertThrowsError(try JSONFormatter.planEdit(
            in: text, selection: NSRange(location: 0, length: 0), isJSONDocument: true
        ))
    }

    func testErrorFromMostJSONLikeCandidateIsReported() {
        let text = "INFO response={\"a\": 1 \"b\": 2}"
        XCTAssertThrowsError(try JSONFormatter.planEdit(
            in: text, selection: NSRange(location: 0, length: 0), isJSONDocument: false
        )) { error in
            guard case let .syntax(_, _, offset, message)? = error as? JSONFormattingError else {
                return XCTFail("unexpected \(error)")
            }
            XCTAssertEqual((text as NSString).substring(with: NSRange(location: offset, length: 3)), "\"b\"")
            XCTAssertTrue(message.contains("逗号"), message)
        }
    }

    func testCustomIndentAndSortedKeysThroughPlanEdit() throws {
        let text = "  {\"b\":1,\"a\":[2]}"
        let four = try XCTUnwrap(try JSONFormatter.planEdit(
            in: text, selection: NSRange(location: 0, length: 0), isJSONDocument: true,
            style: .pretty(indent: "    ")
        ))
        XCTAssertEqual(four.replacement, "  {\n      \"b\": 1,\n      \"a\": [\n          2\n      ]\n  }")

        let sorted = try XCTUnwrap(try JSONFormatter.planEdit(
            in: text, selection: NSRange(location: 0, length: 0), isJSONDocument: true,
            style: .prettySortedKeys(indent: "  ")
        ))
        XCTAssertEqual(sorted.replacement, "  {\n    \"a\": [\n      2\n    ],\n    \"b\": 1\n  }")
    }

    func testNonJSONWhitespaceIsNotSilentlyKept() {
        XCTAssertThrowsError(try JSONFormatter.formatFragment("\u{3000}{\"a\":1}"))
        XCTAssertEqual(try JSONFormatter.formatFragment("\n {\"a\":1} \n").text, "\n {\n  \"a\": 1\n} \n")
    }

    func testValidateMatchesFormatterRules() throws {
        XCTAssertEqual(try JSONFormatter.validate("{\"a\":1}"), JSONValidationReport(isStrict: true, needsRepair: false, hasComments: false))
        XCTAssertEqual(try JSONFormatter.validate("{a:1,}"), JSONValidationReport(isStrict: false, needsRepair: true, hasComments: false))
        XCTAssertEqual(try JSONFormatter.validate("{\"a\":1 // c\n}"), JSONValidationReport(isStrict: false, needsRepair: false, hasComments: true))
        XCTAssertThrowsError(try JSONFormatter.validate("{\"a\":1 \"b\":2}"))
    }

    func testLargeSingleLinePlanEditIsFast() throws {
        var items: [String] = []
        items.reserveCapacity(120_000)
        for index in 0..<120_000 {
            items.append(#"{"id":"cn/Doubao-Seed-2.1-\#(index)","object":"model","created":0,"owned_by":"trae-cn","traex":{"protocol":"agent-text-chat","reasoning_effort":["light","high"],"tools":false,"vision":false}}"#)
        }
        let source = #"{"object":"list","data":["# + items.joined(separator: ",") + "]}"
        let start = Date()
        let edit = try XCTUnwrap(try JSONFormatter.planEdit(
            in: source, selection: NSRange(location: 5, length: 0), isJSONDocument: false
        ))
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(edit.range, NSRange(location: 0, length: (source as NSString).length))
        XCTAssertLessThan(elapsed, 5, "planEdit on ~25 MB single line took \(elapsed)s")
    }

    func testLargeDocumentIsFastAndSemanticallyIdentical() throws {
        var items: [String] = []
        items.reserveCapacity(120_000)
        for index in 0..<120_000 {
            items.append(#"{"id":"cn/model-\#(index)","object":"model","created":\#(index),"owned_by":"trae-cn","traex":{"protocol":"agent-text-chat","reasoning_effort":["light","high"],"tools":false,"vision":false}}"#)
        }
        let source = #"{"data":["# + items.joined(separator: ",") + "]}"
        XCTAssertGreaterThan(source.utf8.count, 20_000_000)

        let start = Date()
        let pretty = try JSONFormatter.format(source)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 5, "formatting ~20 MB JSON took \(elapsed)s")

        let original = try JSONSerialization.jsonObject(with: Data(source.utf8)) as? NSDictionary
        let formatted = try JSONSerialization.jsonObject(with: Data(pretty.text.utf8)) as? NSDictionary
        XCTAssertEqual(original, formatted)
        XCTAssertEqual(try JSONFormatter.minify(pretty.text).text, source)
    }
}
