import Foundation

/// JSON 的格式化结果。`wasRepaired` 为 `true` 表示格式化时已自动修复了常见的小语法问题。
public struct JSONFormattingResult: Equatable, Sendable {
    public let text: String
    public let wasRepaired: Bool

    public init(text: String, wasRepaired: Bool) {
        self.text = text
        self.wasRepaired = wasRepaired
    }
}

public enum JSONFormattingError: LocalizedError, Equatable, Sendable {
    case emptyInput
    /// `utf16Offset` is relative to the string handed to the formatter.
    case syntax(line: Int, column: Int, utf16Offset: Int, message: String)
    case commentsPreventKeySorting
    case nestingTooDeep

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            "没有可格式化的 JSON 内容。"
        case let .syntax(line, column, _, message):
            "第 \(line) 行第 \(column) 列：\(message)"
        case .commentsPreventKeySorting:
            "JSON 含注释，排序键会丢失注释位置，已取消。"
        case .nestingTooDeep:
            "JSON 嵌套层级过深。"
        }
    }

    func shifted(by utf16Delta: Int, in text: NSString) -> JSONFormattingError {
        guard case let .syntax(_, _, offset, message) = self, utf16Delta != 0 else { return self }
        let absolute = min(text.length, max(0, offset + utf16Delta))
        let position = JSONFormatter.lineAndColumn(in: text, utf16Offset: absolute)
        return .syntax(line: position.line, column: position.column, utf16Offset: absolute, message: message)
    }
}

public enum JSONFormatStyle: Equatable, Sendable {
    case pretty(indent: String)
    case minified
    /// Pretty printed with object keys sorted (refuses input with comments).
    case prettySortedKeys(indent: String)
}

/// Result of a non-mutating JSON check, using the same rules as the formatter.
public struct JSONValidationReport: Equatable, Sendable {
    /// Strict JSON: no repairs needed and no comments.
    public let isStrict: Bool
    /// Trailing commas, single quotes or bare keys were found (formatting repairs them).
    public let needsRepair: Bool
    public let hasComments: Bool
}

/// A pending editor replacement produced by `JSONFormatter.planEdit`.
public struct JSONFormatEdit: Equatable, Sendable {
    /// UTF-16 range in the full editor text.
    public let range: NSRange
    public let replacement: String
    public let wasRepaired: Bool
    /// True when the user explicitly selected text; the result is reselected.
    public let selectsResult: Bool
}

/// Order-preserving JSON formatter for the editor.
///
/// Works directly on UTF-8 bytes in a single pass and never round-trips through
/// `JSONSerialization`, so key order, duplicate keys, number spelling
/// (`1.10`, `12345678901234567890`) and string escapes (`\u4e2d`, `\/`) are kept
/// exactly. Comments are preserved. Trailing commas, single-quoted strings and
/// bare object keys are repaired (reported via `wasRepaired`). Multiple top-level
/// values (JSON Lines) are formatted one after another.
public enum JSONFormatter {
    public static let defaultIndent = "  "

    public static func format(
        _ source: String,
        indent: String = defaultIndent,
        baseIndent: String = ""
    ) throws -> JSONFormattingResult {
        try run(source, style: .pretty(indent: indent), baseIndent: baseIndent).result
    }

    public static func minify(_ source: String) throws -> JSONFormattingResult {
        try run(source, style: .minified, baseIndent: "").result
    }

    /// Pretty prints with object keys sorted (stable for duplicate keys).
    public static func formatSortingKeys(
        _ source: String,
        indent: String = defaultIndent,
        baseIndent: String = ""
    ) throws -> JSONFormattingResult {
        let compact = try run(source, style: .minified, baseIndent: "")
        guard !compact.sawComment else { throw JSONFormattingError.commentsPreventKeySorting }
        let bytes = Array(compact.result.text.utf8)
        var parser = SortedTreeBuilder(bytes: bytes)
        let tree = try parser.parseDocument()
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        for (index, node) in tree.enumerated() {
            if index > 0 { output.append(0x0A) }
            node.write(into: &output, bytes: bytes)
        }
        let sorted = try run(String(decoding: output, as: UTF8.self), style: .pretty(indent: indent), baseIndent: baseIndent)
        return JSONFormattingResult(text: sorted.result.text, wasRepaired: compact.result.wasRepaired)
    }

    /// Checks `source` with the formatter's rules without producing output text
    /// the caller has to keep. Throws `.syntax` with an exact position.
    public static func validate(_ source: String) throws -> JSONValidationReport {
        let output = try run(source, style: .minified, baseIndent: "")
        return JSONValidationReport(
            isStrict: !output.result.wasRepaired && !output.sawComment,
            needsRepair: output.result.wasRepaired,
            hasComments: output.sawComment
        )
    }

    /// Strips `//` and `/* */` JSONC comments in a single UTF-8 pass while
    /// preserving string literals verbatim (no regex backtracking).
    public static func stripComments(_ source: String) -> String {
        guard source.utf8.contains(0x2F) else { return source }
        var copy = source
        copy.makeContiguousUTF8()
        return copy.utf8.withContiguousStorageIfAvailable { bytes -> String in
            let n = bytes.count
            var out: [UInt8] = []
            out.reserveCapacity(n)
            var i = 0
            var inString = false
            var escaped = false
            while i < n {
                let b = bytes[i]
                if inString {
                    out.append(b)
                    if escaped { escaped = false }
                    else if b == 0x5C { escaped = true }
                    else if b == 0x22 { inString = false }
                    i += 1
                    continue
                }
                if b == 0x22 {
                    inString = true
                    out.append(b)
                    i += 1
                    continue
                }
                if b == 0x2F, i + 1 < n {
                    if bytes[i + 1] == 0x2F {
                        i += 2
                        while i < n && bytes[i] != 0x0A { i += 1 }
                        continue
                    }
                    if bytes[i + 1] == 0x2A {
                        i += 2
                        while i + 1 < n && !(bytes[i] == 0x2A && bytes[i + 1] == 0x2F) {
                            if bytes[i] == 0x0A { out.append(0x0A) }
                            i += 1
                        }
                        i = min(n, i + 2)
                        continue
                    }
                }
                out.append(b)
                i += 1
            }
            return String(decoding: out, as: UTF8.self)
        } ?? source
    }

    /// Escapes a JSON string payload in a single pass (`\`, `"`, `\n`, `\r`, `\t`).
    public static func escapeString(_ source: String) -> String {
        var out = String()
        out.reserveCapacity(source.count + min(source.count / 8, 4096))
        for scalar in source.unicodeScalars {
            switch scalar {
            case "\\": out.append("\\\\")
            case "\"": out.append("\\\"")
            case "\n": out.append("\\n")
            case "\r": out.append("\\r")
            case "\t": out.append("\\t")
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// Unescapes a JSON-escaped string in a single pass (`\"`, `\\`, `\n`, `\r`, `\t`, `\/`, `\uXXXX`).
    public static func unescapeString(_ source: String) -> String {
        var out = String()
        out.reserveCapacity(source.count)
        let scalars = Array(source.unicodeScalars)
        let n = scalars.count
        var i = 0
        while i < n {
            let sc = scalars[i]
            if sc == "\\", i + 1 < n {
                let next = scalars[i + 1]
                switch next {
                case "\"": out.append("\""); i += 2; continue
                case "\\": out.append("\\"); i += 2; continue
                case "/": out.append("/"); i += 2; continue
                case "n": out.append("\n"); i += 2; continue
                case "r": out.append("\r"); i += 2; continue
                case "t": out.append("\t"); i += 2; continue
                case "b": out.append("\u{08}"); i += 2; continue
                case "f": out.append("\u{0C}"); i += 2; continue
                case "u" where i + 5 < n:
                    let hex = String(String.UnicodeScalarView(scalars[(i + 2)..<(i + 6)]))
                    if let code = UInt32(hex, radix: 16), let decoded = UnicodeScalar(code) {
                        out.unicodeScalars.append(decoded)
                        i += 6
                        continue
                    }
                default:
                    break
                }
            }
            out.unicodeScalars.append(sc)
            i += 1
        }
        return out
    }

    /// Computes the JSONPath (e.g. `$.records[42].name`) at `targetUTF16` using
    /// a single streaming UTF-8 pass without building any AST or dictionary tree.
    /// Runs in a few milliseconds even on multi-megabyte JSON documents.
    public static func jsonPath(in source: String, atUTF16Offset targetUTF16: Int) -> String? {
        var copy = source
        copy.makeContiguousUTF8()
        return copy.utf8.withContiguousStorageIfAvailable { bytes -> String? in
            enum Frame {
                case object(currentKey: String?, expectingKey: Bool)
                case array(index: Int, expectingElement: Bool)
            }
            let n = bytes.count
            let clampedTarget = max(0, targetUTF16)
            var stack: [Frame] = []
            var i = 0
            var utf16 = 0
            var sawRoot = false

            @inline(__always) func advance(_ b: UInt8) {
                if b & 0xC0 != 0x80 { utf16 += b >= 0xF0 ? 2 : 1 }
            }

            while i < n && utf16 <= clampedTarget {
                let b = bytes[i]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                    advance(b); i += 1; continue
                }
                // Skip JSONC comments
                if b == 0x2F, i + 1 < n {
                    if bytes[i + 1] == 0x2F {
                        while i < n && bytes[i] != 0x0A { advance(bytes[i]); i += 1 }
                        continue
                    } else if bytes[i + 1] == 0x2A {
                        advance(bytes[i]); advance(bytes[i + 1]); i += 2
                        while i + 1 < n && !(bytes[i] == 0x2A && bytes[i + 1] == 0x2F) {
                            advance(bytes[i]); i += 1
                        }
                        if i + 1 < n { advance(bytes[i]); advance(bytes[i + 1]); i += 2 }
                        continue
                    }
                }
                if b == 0x22 { // '"'
                    let strStartByte = i + 1
                    advance(b); i += 1
                    var escaped = false
                    while i < n {
                        let c = bytes[i]
                        advance(c); i += 1
                        if escaped { escaped = false }
                        else if c == 0x5C { escaped = true }
                        else if c == 0x22 { break }
                    }
                    let strEndByte = max(strStartByte, i - 1)
                    if let last = stack.last {
                        switch last {
                        case .object(_, true):
                            let rawKey = String(decoding: bytes[strStartByte..<strEndByte], as: UTF8.self)
                            let key = rawKey.contains("\\") ? unescapeString(rawKey) : rawKey
                            stack[stack.count - 1] = .object(currentKey: key, expectingKey: false)
                        case .array(let idx, true):
                            stack[stack.count - 1] = .array(index: idx, expectingElement: false)
                        default:
                            break
                        }
                    }
                    continue
                }
                if b == 0x7B { // '{'
                    sawRoot = true
                    if case .array(let idx, true) = stack.last {
                        stack[stack.count - 1] = .array(index: idx, expectingElement: false)
                    }
                    stack.append(.object(currentKey: nil, expectingKey: true))
                    advance(b); i += 1; continue
                }
                if b == 0x5B { // '['
                    sawRoot = true
                    if case .array(let idx, true) = stack.last {
                        stack[stack.count - 1] = .array(index: idx, expectingElement: false)
                    }
                    stack.append(.array(index: 0, expectingElement: true))
                    advance(b); i += 1; continue
                }
                if b == 0x7D || b == 0x5D { // '}' or ']'
                    if utf16 < clampedTarget, !stack.isEmpty {
                        stack.removeLast()
                    }
                    advance(b); i += 1; continue
                }
                if b == 0x2C { // ','
                    if let last = stack.last {
                        switch last {
                        case .object:
                            stack[stack.count - 1] = .object(currentKey: nil, expectingKey: true)
                        case .array(let idx, _):
                            stack[stack.count - 1] = .array(index: idx + 1, expectingElement: true)
                        }
                    }
                    advance(b); i += 1; continue
                }
                if b == 0x3A { // ':'
                    advance(b); i += 1; continue
                }
                // Scalar value token (number / true / false / null)
                if case .array(let idx, true) = stack.last {
                    stack[stack.count - 1] = .array(index: idx, expectingElement: false)
                }
                advance(b); i += 1
            }

            guard sawRoot else { return nil }
            var path = "$"
            for frame in stack {
                switch frame {
                case .object(let key?, _):
                    let needsBracket = key.isEmpty || key.utf8.contains { byte in
                        !((byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
                          || (byte >= 0x30 && byte <= 0x39) || byte == 0x5F || byte == 0x24)
                    }
                    if needsBracket {
                        let escapedKey = key.replacingOccurrences(of: "'", with: "\\'")
                        path += "['\(escapedKey)']"
                    } else {
                        path += ".\(key)"
                    }
                case .object(nil, _):
                    break
                case .array(let index, _):
                    path += "[\(index)]"
                }
            }
            return path
        } ?? nil
    }

    /// Formats `fragment` while keeping its leading/trailing whitespace, so a
    /// formatted selection does not merge with adjacent lines.
    public static func formatFragment(
        _ fragment: String,
        style: JSONFormatStyle = .pretty(indent: defaultIndent),
        baseIndent: String = ""
    ) throws -> JSONFormattingResult {
        // Only JSON whitespace: a leading NBSP / full-width space must reach the
        // engine (and be reported) instead of being silently kept.
        let scalars = fragment.unicodeScalars
        let leadingEnd = scalars.firstIndex(where: { !isJSONWhitespace($0) }) ?? scalars.endIndex
        let trailingStart = scalars.lastIndex(where: { !isJSONWhitespace($0) }).map { scalars.index(after: $0) } ?? leadingEnd
        let leading = String(scalars[scalars.startIndex..<leadingEnd])
        let trailing = trailingStart > leadingEnd ? String(scalars[trailingStart...]) : ""
        let formatted: JSONFormattingResult
        switch style {
        case .prettySortedKeys(let indent):
            formatted = try formatSortingKeys(fragment, indent: indent, baseIndent: baseIndent)
        case .pretty, .minified:
            formatted = try run(fragment, style: style, baseIndent: baseIndent).result
        }
        return JSONFormattingResult(text: leading + formatted.text + trailing, wasRepaired: formatted.wasRepaired)
    }

    /// Decides what to format and returns the replacement, or `nil` when the
    /// text is already formatted. Safe to call off the main thread.
    ///
    /// - With a selection, the selection is formatted; if it also contains
    ///   non-JSON text (e.g. `response={...}`), the `{…}`/`[…]` span inside it.
    /// - Without one, the whole document is formatted; in non-JSON documents
    ///   the JSON span on the caret line, then the document's outermost
    ///   `{…}`/`[…]` span are tried next (e.g. a log line or a pasted reply).
    public static func planEdit(
        in text: String,
        selection: NSRange,
        isJSONDocument: Bool,
        style: JSONFormatStyle = .pretty(indent: defaultIndent)
    ) throws -> JSONFormatEdit? {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let location = min(max(0, selection.location), ns.length)
        let length = min(max(0, selection.length), ns.length - location)
        let clamped = NSRange(location: location, length: length)

        var candidates: [NSRange]
        let selectsResult = clamped.length > 0
        if selectsResult {
            candidates = [clamped]
            if let inner = bracketSpan(in: ns, within: clamped), inner != clamped {
                candidates.append(inner)
            }
        } else {
            candidates = [full]
            if !isJSONDocument {
                if let line = lineCandidateRange(in: ns, around: location), line != full {
                    candidates.append(line)
                }
                if let span = bracketSpan(in: ns, within: full), !candidates.contains(span) {
                    candidates.append(span)
                }
            }
        }

        // Report the candidate that got furthest before failing: that is the
        // one that actually looked like JSON (a log prefix fails at offset 0).
        var bestError: JSONFormattingError?
        var bestProgress = -1
        for range in candidates {
            let fragment = ns.substring(with: range)
            let leadingLength = fragment.utf16.prefix(while: { $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }).count
            let base = baseIndent(in: ns, at: range.location + leadingLength)
            do {
                let result = try formatFragment(fragment, style: style, baseIndent: base)
                guard result.text != fragment else { return nil }
                return JSONFormatEdit(
                    range: range,
                    replacement: result.text,
                    wasRepaired: result.wasRepaired,
                    selectsResult: selectsResult
                )
            } catch let error as JSONFormattingError {
                let progress: Int
                if case let .syntax(_, _, offset, _) = error { progress = offset } else { progress = 0 }
                if progress > bestProgress || bestError == nil {
                    bestProgress = progress
                    bestError = error.shifted(by: range.location, in: ns)
                }
                // Explicit refusals are not "try the next span" situations.
                if error == .commentsPreventKeySorting || error == .nestingTooDeep { throw error }
            }
        }
        throw bestError ?? JSONFormattingError.emptyInput
    }

    /// The span from the first `{`/`[` to the last `}`/`]` inside `range`.
    public static func bracketSpan(in text: NSString, within range: NSRange) -> NSRange? {
        guard range.length > 0 else { return nil }
        let first = text.rangeOfCharacter(from: openers, options: [], range: range)
        guard first.location != NSNotFound else { return nil }
        let last = text.rangeOfCharacter(from: closers, options: .backwards, range: range)
        guard last.location != NSNotFound, last.location > first.location else { return nil }
        return NSRange(location: first.location, length: last.location - first.location + 1)
    }

    private static let openers = CharacterSet(charactersIn: "{[")
    private static let closers = CharacterSet(charactersIn: "}]")

    private static func isJSONWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r"
    }

    /// Leading spaces/tabs of the line containing `location`, capped at `location`.
    public static func baseIndent(in text: NSString, at location: Int) -> String {
        let clamped = min(max(0, location), text.length)
        let lineStart = text.lineRange(for: NSRange(location: clamped, length: 0)).location
        var end = lineStart
        while end < clamped {
            let character = text.character(at: end)
            guard character == 0x20 || character == 0x09 else { break }
            end += 1
        }
        return text.substring(with: NSRange(location: lineStart, length: end - lineStart))
    }

    /// The span from the first `{`/`[` to the last `}`/`]` on the caret line.
    public static func lineCandidateRange(in text: NSString, around location: Int) -> NSRange? {
        guard text.length > 0 else { return nil }
        let line = text.lineRange(for: NSRange(location: min(max(0, location), text.length), length: 0))
        return bracketSpan(in: text, within: line)
    }

    static func lineAndColumn(in text: NSString, utf16Offset: Int) -> (line: Int, column: Int) {
        let end = min(max(0, utf16Offset), text.length)
        var line = 1
        var lineStart = 0
        var index = 0
        while index < end {
            if text.character(at: index) == 0x0A {
                line += 1
                lineStart = index + 1
            }
            index += 1
        }
        return (line, end - lineStart + 1)
    }

    // MARK: Engine

    struct RunOutput {
        let result: JSONFormattingResult
        let sawComment: Bool
    }

    static func run(_ source: String, style: JSONFormatStyle, baseIndent: String) throws -> RunOutput {
        let bytes = Array(source.utf8)
        return try bytes.withUnsafeBufferPointer { buffer in
            var engine = Engine(
                bytes: buffer,
                style: style,
                baseIndent: Array(baseIndent.utf8)
            )
            try engine.run()
            return RunOutput(
                result: JSONFormattingResult(
                    text: String(decoding: engine.output, as: UTF8.self),
                    wasRepaired: engine.wasRepaired
                ),
                sawComment: engine.sawComment
            )
        }
    }

    private struct Engine {
        enum Expect { case value, valueOrClose, keyOrClose, key, colon, commaOrClose, end }
        enum Container { case object, array }

        let bytes: UnsafeBufferPointer<UInt8>
        let pretty: Bool
        let indentUnit: [UInt8]
        let baseIndent: [UInt8]
        var output: [UInt8] = []
        var wasRepaired = false
        var sawComment = false

        private var index = 0
        private var end = 0
        private var stack: [Container] = []
        private var expect: Expect = .value
        private var sawValue = false
        private var pendingBreak = false
        private var justOpened = false
        private var lastCommaOutputIndex: Int?
        private var indentCache: [[UInt8]] = []

        init(bytes: UnsafeBufferPointer<UInt8>, style: JSONFormatStyle, baseIndent: [UInt8]) {
            self.bytes = bytes
            switch style {
            case .pretty(let indent), .prettySortedKeys(let indent):
                pretty = true
                indentUnit = Array(indent.utf8)
            case .minified:
                pretty = false
                indentUnit = []
            }
            self.baseIndent = baseIndent
            output.reserveCapacity(pretty ? bytes.count + bytes.count / 2 : bytes.count)
        }

        mutating func run() throws {
            end = bytes.count
            if end >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { index = 3 }
            while end > index, Self.isWhitespace(bytes[end - 1]) { end -= 1 }

            while true {
                skipWhitespace()
                guard index < end else { break }
                let start = index
                let byte = bytes[index]
                switch byte {
                case 0x7B, 0x5B: // { [
                    try beginValue(at: start)
                    flushBreak()
                    output.append(byte)
                    stack.append(byte == 0x7B ? .object : .array)
                    expect = byte == 0x7B ? .keyOrClose : .valueOrClose
                    pendingBreak = true
                    justOpened = true
                    lastCommaOutputIndex = nil
                    index += 1
                case 0x7D, 0x5D: // } ]
                    try close(byte, at: start)
                    index += 1
                case 0x2C: // ,
                    guard expect == .commaOrClose else {
                        throw error(at: start, expect == .end ? "顶层值之后多了逗号" : "此处不应出现逗号")
                    }
                    flushBreak()
                    output.append(0x2C)
                    lastCommaOutputIndex = output.count - 1
                    pendingBreak = true
                    expect = stack.last == .object ? .key : .value
                    index += 1
                case 0x3A: // :
                    guard expect == .colon else { throw error(at: start, "此处不应出现冒号") }
                    output.append(0x3A)
                    if pretty { output.append(0x20) }
                    expect = .value
                    index += 1
                case 0x22: // "
                    let stringEnd = try scanString(from: start, quote: 0x22)
                    try emitStringToken {
                        $0.output.append(contentsOf: UnsafeBufferPointer(rebasing: $0.bytes[start..<stringEnd]))
                    }
                    index = stringEnd
                case 0x27: // '
                    let stringEnd = try scanString(from: start, quote: 0x27)
                    try emitStringToken { $0.appendSingleQuotedAsJSON(start: start, end: stringEnd) }
                    wasRepaired = true
                    index = stringEnd
                case 0x2F: // /
                    try emitComment(at: start)
                default:
                    if byte == 0x2D || Self.isDigit(byte) {
                        let numberEnd = try scanNumber(from: start)
                        try beginValue(at: start)
                        flushBreak()
                        output.append(contentsOf: UnsafeBufferPointer(rebasing: bytes[start..<numberEnd]))
                        finishValue()
                        index = numberEnd
                    } else if Self.isWordStart(byte) {
                        try emitWord(at: start)
                    } else {
                        throw error(at: start, "无法识别的字符")
                    }
                }
            }

            if let open = stack.last {
                throw error(at: end, open == .object ? "JSON 不完整：缺少 }" : "JSON 不完整：缺少 ]")
            }
            if expect == .colon || expect == .value, sawValue || !stack.isEmpty {
                throw error(at: end, "JSON 不完整：缺少值")
            }
            guard sawValue else { throw JSONFormattingError.emptyInput }
        }

        // MARK: Tokens

        private mutating func beginValue(at offset: Int) throws {
            switch expect {
            case .value, .valueOrClose:
                break
            case .end:
                // Another top-level value: JSON Lines / concatenated documents.
                output.append(0x0A)
                if pretty { output.append(contentsOf: baseIndent) }
                pendingBreak = false
            case .keyOrClose, .key:
                throw error(at: offset, "此处应为键名（字符串）")
            case .colon:
                throw error(at: offset, "缺少冒号")
            case .commaOrClose:
                throw error(at: offset, stack.last == .object ? "缺少逗号或 }" : "缺少逗号或 ]")
            }
            justOpened = false
        }

        private mutating func finishValue() {
            sawValue = true
            lastCommaOutputIndex = nil
            expect = stack.isEmpty ? .end : .commaOrClose
        }

        private mutating func emitStringToken(_ write: (inout Engine) -> Void) throws {
            if expect == .keyOrClose || expect == .key {
                justOpened = false
                flushBreak()
                write(&self)
                lastCommaOutputIndex = nil
                expect = .colon
            } else {
                try beginValue(at: index)
                flushBreak()
                write(&self)
                finishValue()
            }
        }

        private mutating func emitWord(at start: Int) throws {
            var wordEnd = start
            while wordEnd < end, Self.isWordByte(bytes[wordEnd]) { wordEnd += 1 }
            let word = UnsafeBufferPointer(rebasing: bytes[start..<wordEnd])
            if expect == .keyOrClose || expect == .key {
                justOpened = false
                flushBreak()
                output.append(0x22)
                output.append(contentsOf: word)
                output.append(0x22)
                lastCommaOutputIndex = nil
                expect = .colon
                wasRepaired = true
            } else if Self.isLiteral(word) {
                try beginValue(at: start)
                flushBreak()
                output.append(contentsOf: word)
                finishValue()
            } else {
                throw error(at: start, "无效的值（字符串需要加引号）")
            }
            index = wordEnd
        }

        private mutating func close(_ byte: UInt8, at offset: Int) throws {
            let container: Container = byte == 0x7D ? .object : .array
            guard let open = stack.last else { throw error(at: offset, "多余的右括号") }
            guard open == container else {
                throw error(at: offset, open == .object ? "括号不匹配：应为 }" : "括号不匹配：应为 ]")
            }
            switch expect {
            case .keyOrClose, .valueOrClose, .commaOrClose:
                break
            case .key, .value:
                // Trailing comma before the closing bracket.
                if let commaIndex = lastCommaOutputIndex {
                    output.remove(at: commaIndex)
                    wasRepaired = true
                } else {
                    throw error(at: offset, "此处应为值")
                }
            case .colon:
                throw error(at: offset, "缺少冒号")
            case .end:
                throw error(at: offset, "多余的右括号")
            }
            stack.removeLast()
            if justOpened {
                pendingBreak = false
            } else {
                pendingBreak = true
                flushBreak()
            }
            justOpened = false
            output.append(byte)
            finishValue()
        }

        private mutating func emitComment(at start: Int) throws {
            guard start + 1 < end, bytes[start + 1] == 0x2F || bytes[start + 1] == 0x2A else {
                throw error(at: start, "无法识别的字符")
            }
            sawComment = true
            justOpened = false
            let isLine = bytes[start + 1] == 0x2F
            var commentEnd = start + 2
            if isLine {
                while commentEnd < end, bytes[commentEnd] != 0x0A, bytes[commentEnd] != 0x0D { commentEnd += 1 }
            } else {
                var closed = false
                while commentEnd + 1 < end {
                    if bytes[commentEnd] == 0x2A, bytes[commentEnd + 1] == 0x2F {
                        commentEnd += 2
                        closed = true
                        break
                    }
                    commentEnd += 1
                }
                if !closed { throw error(at: start, "块注释未闭合") }
            }
            let hadBreak = pendingBreak
            flushBreak()
            if !hadBreak, let last = output.last, last != 0x0A, last != 0x20 {
                output.append(0x20)
            }
            output.append(contentsOf: UnsafeBufferPointer(rebasing: bytes[start..<commentEnd]))
            if isLine {
                // A line comment must end the line or it would swallow the next token.
                if pretty { pendingBreak = true } else { output.append(0x0A) }
            } else if hadBreak {
                pendingBreak = true
            } else {
                output.append(0x20)
            }
            index = commentEnd
        }

        // MARK: Scanning

        private mutating func skipWhitespace() {
            while index < end, Self.isWhitespace(bytes[index]) { index += 1 }
        }

        /// Returns the index just past the closing quote.
        private func scanString(from start: Int, quote: UInt8) throws -> Int {
            var cursor = start + 1
            while cursor < end {
                let byte = bytes[cursor]
                if byte == quote { return cursor + 1 }
                if byte == 0x5C {
                    guard cursor + 1 < end else { break }
                    let escaped = bytes[cursor + 1]
                    if escaped == 0x75 { // u
                        guard cursor + 5 < end,
                              (2...5).allSatisfy({ Self.isHex(bytes[cursor + $0]) })
                        else { throw error(at: cursor, "无效的 \\u 转义") }
                        cursor += 6
                        continue
                    }
                    let allowed: Set<UInt8> = quote == 0x22
                        ? [0x22, 0x5C, 0x2F, 0x62, 0x66, 0x6E, 0x72, 0x74]
                        : [0x22, 0x27, 0x5C, 0x2F, 0x62, 0x66, 0x6E, 0x72, 0x74]
                    guard allowed.contains(escaped) else { throw error(at: cursor, "无效的转义字符") }
                    cursor += 2
                    continue
                }
                if byte < 0x20 {
                    throw error(at: cursor, byte == 0x0A || byte == 0x0D ? "字符串未闭合（字符串内不能直接换行）" : "字符串中含未转义的控制字符")
                }
                cursor += 1
            }
            throw error(at: start, "字符串未闭合")
        }

        private func scanNumber(from start: Int) throws -> Int {
            var cursor = start
            if bytes[cursor] == 0x2D { cursor += 1 }
            guard cursor < end, Self.isDigit(bytes[cursor]) else { throw error(at: start, "无效的数字") }
            if bytes[cursor] == 0x30 {
                cursor += 1
            } else {
                while cursor < end, Self.isDigit(bytes[cursor]) { cursor += 1 }
            }
            if cursor < end, bytes[cursor] == 0x2E {
                cursor += 1
                guard cursor < end, Self.isDigit(bytes[cursor]) else { throw error(at: start, "无效的数字") }
                while cursor < end, Self.isDigit(bytes[cursor]) { cursor += 1 }
            }
            if cursor < end, bytes[cursor] == 0x65 || bytes[cursor] == 0x45 {
                cursor += 1
                if cursor < end, bytes[cursor] == 0x2B || bytes[cursor] == 0x2D { cursor += 1 }
                guard cursor < end, Self.isDigit(bytes[cursor]) else { throw error(at: start, "无效的数字") }
                while cursor < end, Self.isDigit(bytes[cursor]) { cursor += 1 }
            }
            if cursor < end, !Self.isDelimiter(bytes[cursor]) { throw error(at: start, "无效的数字") }
            return cursor
        }

        private mutating func appendSingleQuotedAsJSON(start: Int, end stringEnd: Int) {
            output.append(0x22)
            var cursor = start + 1
            let contentEnd = stringEnd - 1
            while cursor < contentEnd {
                let byte = bytes[cursor]
                if byte == 0x5C, cursor + 1 < contentEnd {
                    if bytes[cursor + 1] == 0x27 {
                        output.append(0x27)
                    } else {
                        output.append(byte)
                        output.append(bytes[cursor + 1])
                    }
                    cursor += 2
                    continue
                }
                if byte == 0x22 { output.append(0x5C) }
                output.append(byte)
                cursor += 1
            }
            output.append(0x22)
        }

        // MARK: Output

        private mutating func flushBreak() {
            guard pendingBreak else { return }
            pendingBreak = false
            guard pretty else { return }
            output.append(0x0A)
            output.append(contentsOf: baseIndent)
            let depth = stack.count
            while indentCache.count <= depth {
                indentCache.append(Array(repeating: indentUnit, count: indentCache.count).flatMap { $0 })
            }
            output.append(contentsOf: indentCache[depth])
        }

        private func error(at byteOffset: Int, _ message: String) -> JSONFormattingError {
            let offset = min(max(0, byteOffset), bytes.count)
            var line = 1
            var column = 1
            var utf16 = 0
            var cursor = 0
            while cursor < offset {
                let byte = bytes[cursor]
                if byte & 0xC0 != 0x80 {
                    utf16 += byte >= 0xF0 ? 2 : 1
                    if byte == 0x0A {
                        line += 1
                        column = 1
                    } else {
                        column += byte >= 0xF0 ? 2 : 1
                    }
                }
                cursor += 1
            }
            return .syntax(line: line, column: column, utf16Offset: utf16, message: message)
        }

        // MARK: Byte classes

        private static func isWhitespace(_ byte: UInt8) -> Bool {
            byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09
        }

        private static func isDigit(_ byte: UInt8) -> Bool { byte >= 0x30 && byte <= 0x39 }

        private static func isHex(_ byte: UInt8) -> Bool {
            isDigit(byte) || (byte >= 0x41 && byte <= 0x46) || (byte >= 0x61 && byte <= 0x66)
        }

        private static func isDelimiter(_ byte: UInt8) -> Bool {
            isWhitespace(byte) || byte == 0x2C || byte == 0x5D || byte == 0x7D || byte == 0x2F || byte == 0x3A
        }

        private static func isWordStart(_ byte: UInt8) -> Bool {
            (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || byte == 0x5F || byte == 0x24 || byte >= 0x80
        }

        private static func isWordByte(_ byte: UInt8) -> Bool {
            isWordStart(byte) || isDigit(byte) || byte == 0x2D || byte == 0x2E
        }

        private static func isLiteral(_ word: UnsafeBufferPointer<UInt8>) -> Bool {
            word.elementsEqual("true".utf8) || word.elementsEqual("false".utf8) || word.elementsEqual("null".utf8)
        }
    }

    // MARK: Key sorting

    /// Tree over a minified, comment-free strict JSON buffer; scalars stay as byte ranges.
    private indirect enum SortedNode {
        case object([(key: Range<Int>, value: SortedNode)])
        case array([SortedNode])
        case scalar(Range<Int>)

        func write(into output: inout [UInt8], bytes: [UInt8]) {
            switch self {
            case .scalar(let range):
                output.append(contentsOf: bytes[range])
            case .array(let items):
                output.append(0x5B)
                for (index, item) in items.enumerated() {
                    if index > 0 { output.append(0x2C) }
                    item.write(into: &output, bytes: bytes)
                }
                output.append(0x5D)
            case .object(let members):
                output.append(0x7B)
                for (index, member) in members.enumerated() {
                    if index > 0 { output.append(0x2C) }
                    output.append(contentsOf: bytes[member.key])
                    output.append(0x3A)
                    member.value.write(into: &output, bytes: bytes)
                }
                output.append(0x7D)
            }
        }
    }

    private struct SortedTreeBuilder {
        let bytes: [UInt8]
        var index = 0

        mutating func parseDocument() throws -> [SortedNode] {
            var nodes: [SortedNode] = []
            while index < bytes.count {
                if bytes[index] == 0x0A { index += 1; continue }
                nodes.append(try parseValue(depth: 0))
            }
            return nodes
        }

        private mutating func parseValue(depth: Int) throws -> SortedNode {
            // Recursive; keep well inside a 512 KB secondary-thread stack.
            guard depth < 512 else { throw JSONFormattingError.nestingTooDeep }
            let byte = bytes[index]
            if byte == 0x7B {
                index += 1
                var members: [(key: Range<Int>, value: SortedNode)] = []
                while bytes[index] != 0x7D {
                    if bytes[index] == 0x2C { index += 1 }
                    let key = scanString()
                    index += 1 // :
                    members.append((key, try parseValue(depth: depth + 1)))
                }
                index += 1
                let source = bytes
                let sorted = members.enumerated().sorted { lhs, rhs in
                    let order = Self.compare(source[lhs.element.key], source[rhs.element.key])
                    return order == 0 ? lhs.offset < rhs.offset : order < 0
                }.map(\.element)
                return .object(sorted)
            }
            if byte == 0x5B {
                index += 1
                var items: [SortedNode] = []
                while bytes[index] != 0x5D {
                    if bytes[index] == 0x2C { index += 1 }
                    items.append(try parseValue(depth: depth + 1))
                }
                index += 1
                return .array(items)
            }
            if byte == 0x22 { return .scalar(scanString()) }
            let start = index
            while index < bytes.count, ![0x2C, 0x5D, 0x7D, 0x0A].contains(bytes[index]) { index += 1 }
            return .scalar(start..<index)
        }

        private mutating func scanString() -> Range<Int> {
            let start = index
            index += 1
            while bytes[index] != 0x22 {
                index += bytes[index] == 0x5C ? 2 : 1
            }
            index += 1
            return start..<index
        }

        private static func compare(_ lhs: ArraySlice<UInt8>, _ rhs: ArraySlice<UInt8>) -> Int {
            for (left, right) in zip(lhs, rhs) where left != right {
                return left < right ? -1 : 1
            }
            return lhs.count == rhs.count ? 0 : (lhs.count < rhs.count ? -1 : 1)
        }
    }
}
