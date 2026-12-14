import Foundation

public enum SyntaxLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case plainText
    case swift
    case objectiveC
    case c
    case cpp
    case python
    case javascript
    case typescript
    case html
    case xml
    case css
    case json
    case toml
    case markdown
    case shell
    case sql
    case yaml

    public var id: String { rawValue }

    /// Decodes persisted language identifiers while seamlessly mapping legacy
    /// `"jsonc"` values to `.json`.
    public static func fromPersistedRawValue(_ raw: String?) -> SyntaxLanguage {
        guard let raw, !raw.isEmpty else { return .plainText }
        if raw == "jsonc" { return .json }
        return SyntaxLanguage(rawValue: raw) ?? .plainText
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if raw == "jsonc" {
            self = .json
        } else if let matched = SyntaxLanguage(rawValue: raw) {
            self = matched
        } else {
            self = .plainText
        }
    }

    public var displayName: String {
        switch self {
        case .plainText: "Normal text"
        case .swift: "Swift"
        case .objectiveC: "Objective-C"
        case .c: "C"
        case .cpp: "C++"
        case .python: "Python"
        case .javascript: "JavaScript"
        case .typescript: "TypeScript"
        case .html: "HTML"
        case .xml: "XML"
        case .css: "CSS"
        case .json: "JSON"
        case .toml: "TOML"
        case .markdown: "Markdown"
        case .shell: "Shell"
        case .sql: "SQL"
        case .yaml: "YAML"
        }
    }

    public var keywords: [String] {
        switch self {
        case .swift:
            ["actor", "any", "as", "associatedtype", "async", "await", "break", "case",
             "catch", "class", "continue", "default", "defer", "deinit", "do", "else",
             "enum", "extension", "fallthrough", "false", "fileprivate", "for", "func",
             "guard", "if", "import", "in", "init", "inout", "internal", "is", "let",
             "nil", "nonisolated", "open", "operator", "private", "protocol", "public",
             "repeat", "rethrows", "return", "self", "some", "static", "struct", "subscript",
             "super", "switch", "throw", "throws", "true", "try", "typealias", "var", "where", "while"]
        case .objectiveC, .c, .cpp:
            ["alignas", "auto", "bool", "break", "case", "catch", "char", "class", "const",
             "constexpr", "continue", "default", "delete", "do", "double", "else", "enum",
             "explicit", "extern", "false", "float", "for", "friend", "if", "inline", "int",
             "long", "namespace", "new", "nullptr", "operator", "private", "protected",
             "public", "return", "short", "signed", "sizeof", "static", "struct", "switch",
             "template", "this", "throw", "true", "try", "typedef", "union", "unsigned",
             "using", "virtual", "void", "volatile", "while"]
        case .python:
            ["and", "as", "assert", "async", "await", "break", "case", "class", "continue",
             "def", "del", "elif", "else", "except", "False", "finally", "for", "from",
             "global", "if", "import", "in", "is", "lambda", "match", "None", "nonlocal",
             "not", "or", "pass", "raise", "return", "True", "try", "while", "with", "yield"]
        case .javascript, .typescript:
            ["async", "await", "break", "case", "catch", "class", "const", "continue",
             "debugger", "default", "delete", "do", "else", "enum", "export", "extends",
             "false", "finally", "for", "from", "function", "if", "implements", "import",
             "in", "instanceof", "interface", "let", "new", "null", "of", "package",
             "private", "protected", "public", "return", "static", "super", "switch",
             "this", "throw", "true", "try", "type", "typeof", "undefined", "var", "void", "while", "yield"]
        case .sql:
            ["ADD", "ALTER", "AND", "AS", "ASC", "BEGIN", "BETWEEN", "BY", "CASE",
             "CREATE", "DATABASE", "DELETE", "DESC", "DISTINCT", "DROP", "ELSE", "END",
             "EXISTS", "FROM", "FULL", "GROUP", "HAVING", "IN", "INDEX", "INNER",
             "INSERT", "INTO", "IS", "JOIN", "LEFT", "LIKE", "LIMIT", "NOT", "NULL",
             "ON", "OR", "ORDER", "OUTER", "RIGHT", "SELECT", "SET", "TABLE", "THEN",
             "UNION", "UNIQUE", "UPDATE", "VALUES", "VIEW", "WHEN", "WHERE", "WITH"]
        default:
            []
        }
    }

    public static func detect(filename: String) -> SyntaxLanguage {
        let name = filename.lowercased()
        if name == "dockerfile" || name == "makefile" { return .shell }
        let ext = (name as NSString).pathExtension
        switch ext {
        case "swift": return .swift
        case "m", "mm", "h": return .objectiveC
        case "c": return .c
        case "cc", "cpp", "cxx", "hpp", "hxx": return .cpp
        case "py", "pyw": return .python
        case "js", "jsx", "mjs", "cjs": return .javascript
        case "ts", "tsx": return .typescript
        case "html", "htm": return .html
        case "xml", "svg", "plist": return .xml
        case "css", "scss", "sass", "less": return .css
        case "json", "jsonc", "jsonl", "ndjson", "geojson": return .json
        case "toml": return .toml
        case "md", "markdown": return .markdown
        case "sh", "bash", "zsh", "fish": return .shell
        case "sql": return .sql
        case "yaml", "yml": return .yaml
        default: return .plainText
        }
    }

    /// Fast O(1) bounded content sniffer for extensionless / plain-text buffers.
    /// Inspects at most a small UTF-8 prefix + suffix (never parsing megabytes)
    /// so auto-detection stays sub-millisecond even on huge pasted payloads.
    public static func detectFromContent(_ text: String) -> SyntaxLanguage? {
        let utf8 = text.utf8
        guard utf8.count >= 2 else { return nil }

        let maxPrefix = 4_096
        var prefix: [UInt8] = []
        prefix.reserveCapacity(min(utf8.count, maxPrefix))
        var count = 0
        for byte in utf8 {
            prefix.append(byte)
            count += 1
            if count >= maxPrefix { break }
        }

        // Skip UTF-8 BOM (EF BB BF)
        var i = 0
        if prefix.count >= 3, prefix[0] == 0xEF, prefix[1] == 0xBB, prefix[2] == 0xBF {
            i = 3
        }

        // Skip leading whitespace and C/JSONC comments (// ... or /* ... */)
        func skipWSAndJSONComments(_ idx: inout Int) {
            let n = prefix.count
            while idx < n {
                let b = prefix[idx]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                    idx += 1
                } else if b == 0x2F, idx + 1 < n, prefix[idx + 1] == 0x2F {
                    idx += 2
                    while idx < n, prefix[idx] != 0x0A { idx += 1 }
                } else if b == 0x2F, idx + 1 < n, prefix[idx + 1] == 0x2A {
                    idx += 2
                    while idx + 1 < n, !(prefix[idx] == 0x2A && prefix[idx + 1] == 0x2F) { idx += 1 }
                    idx = min(n, idx + 2)
                } else {
                    break
                }
            }
        }

        // 1) JSON / JSONC structural sniff: `{ ... }` or `[ ... ]`
        var jsonPos = i
        skipWSAndJSONComments(&jsonPos)
        if jsonPos < prefix.count {
            let opener = prefix[jsonPos]
            if opener == 0x7B || opener == 0x5B { // '{' or '['
                let expectedCloser: UInt8 = opener == 0x7B ? 0x7D : 0x5D
                // Inspect bounded trailing slice for matching closing delimiter.
                var tailCloser: UInt8?
                var tailBytes = 0
                for byte in utf8.reversed() {
                    tailBytes += 1
                    if byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D {
                        if tailBytes >= 1_024 { break }
                        continue
                    }
                    tailCloser = byte
                    break
                }
                if tailCloser == expectedCloser {
                    var inner = jsonPos + 1
                    skipWSAndJSONComments(&inner)
                    if inner < prefix.count {
                        let next = prefix[inner]
                        if opener == 0x7B {
                            // Empty `{}` or `"key" :` object property
                            if next == 0x7D { return .json }
                            if next == 0x22 { // '"'
                                var s = inner + 1
                                var escaped = false
                                while s < prefix.count {
                                    let c = prefix[s]
                                    if escaped { escaped = false }
                                    else if c == 0x5C { escaped = true }
                                    else if c == 0x22 { s += 1; break }
                                    else if c == 0x0A || c == 0x0D { break }
                                    s += 1
                                }
                                skipWSAndJSONComments(&s)
                                if s < prefix.count, prefix[s] == 0x3A { // ':'
                                    return .json
                                }
                            }
                        } else {
                            // Array: `[]`, `[{...`, `["...`, `[123`, `[true/false/null`, `[[...`
                            if next == 0x5D || next == 0x7B || next == 0x5B || next == 0x22
                                || (next >= 0x30 && next <= 0x39) || next == 0x2D
                                || next == 0x74 || next == 0x66 || next == 0x6E {
                                return .json
                            }
                        }
                    }
                }
            }
        }

        // 2) SQL statement sniff: skip whitespace and `--` / `/* */` comments
        var sqlPos = i
        while sqlPos < prefix.count {
            let b = prefix[sqlPos]
            if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                sqlPos += 1
            } else if b == 0x2D, sqlPos + 1 < prefix.count, prefix[sqlPos + 1] == 0x2D {
                sqlPos += 2
                while sqlPos < prefix.count, prefix[sqlPos] != 0x0A { sqlPos += 1 }
            } else if b == 0x2F, sqlPos + 1 < prefix.count, prefix[sqlPos + 1] == 0x2A {
                sqlPos += 2
                while sqlPos + 1 < prefix.count, !(prefix[sqlPos] == 0x2A && prefix[sqlPos + 1] == 0x2F) { sqlPos += 1 }
                sqlPos = min(prefix.count, sqlPos + 2)
            } else {
                break
            }
        }
        if sqlPos < prefix.count {
            let headSlice = prefix[sqlPos..<min(prefix.count, sqlPos + 512)]
            if let head = String(bytes: headSlice, encoding: .utf8) {
                let upper = head.uppercased()
                if (upper.hasPrefix("SELECT ") || upper.hasPrefix("SELECT\n") || upper.hasPrefix("SELECT\t"))
                    && (upper.contains(" FROM ") || upper.contains("\nFROM ") || upper.contains("\nFROM\n") || upper.contains("\tFROM ")) {
                    return .sql
                }
                for prefixToken in [
                    "CREATE TABLE ", "CREATE OR REPLACE ", "CREATE VIEW ", "CREATE INDEX ",
                    "CREATE UNIQUE INDEX ", "CREATE DATABASE ", "CREATE SCHEMA ",
                    "CREATE PROCEDURE ", "CREATE FUNCTION ", "CREATE TRIGGER ",
                    "INSERT INTO ", "DELETE FROM ", "ALTER TABLE ", "DROP TABLE ",
                    "DROP VIEW ", "DROP INDEX ", "TRUNCATE TABLE "
                ] {
                    if upper.hasPrefix(prefixToken) { return .sql }
                }
                if upper.hasPrefix("UPDATE ") && upper.contains(" SET ") { return .sql }
                if upper.hasPrefix("WITH ") && upper.contains(" AS (") && upper.contains("SELECT") { return .sql }
            }
        }

        return nil
    }
}

public enum SearchMode: String, CaseIterable, Identifiable, Sendable {
    case normal, extended, regularExpression
    public var id: String { rawValue }
}

public struct SearchOptions: Equatable, Sendable {
    public var caseSensitive: Bool
    public var wholeWord: Bool
    public var mode: SearchMode
    public var regularExpression: Bool {
        get { mode == .regularExpression }
        set {
            if newValue { mode = .regularExpression }
            else if mode == .regularExpression { mode = .normal }
        }
    }
    /// Matches Notepad++'s “. matches newline” regular-expression option.
    /// It is intentionally ignored for literal searches.
    public var dotMatchesNewline: Bool

    public init(
        caseSensitive: Bool = false,
        wholeWord: Bool = false,
        regularExpression: Bool = false,
        dotMatchesNewline: Bool = false,
        mode: SearchMode = .normal
    ) {
        self.caseSensitive = caseSensitive
        self.wholeWord = wholeWord
        self.mode = regularExpression ? .regularExpression : mode
        self.dotMatchesNewline = dotMatchesNewline
    }
}

public enum SearchDirection: Sendable {
    case forward
    case backward
}

public enum SearchError: LocalizedError, Equatable {
    case invalidRegularExpression(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRegularExpression(let reason):
            "Invalid regular expression: \(reason)"
        }
    }
}

public enum SearchEngine {
    private final class RegexCache: @unchecked Sendable {
        static let shared = RegexCache()
        private let lock = NSLock()
        private var cache: [String: NSRegularExpression] = [:]
        private var order: [String] = []
        private let limit = 64

        func expression(pattern: String, options: NSRegularExpression.Options) throws -> NSRegularExpression {
            let key = "\(options.rawValue)#\(pattern)"
            lock.lock()
            if let existing = cache[key] {
                lock.unlock()
                return existing
            }
            lock.unlock()

            let compiled: NSRegularExpression
            do {
                compiled = try NSRegularExpression(pattern: pattern, options: options)
            } catch {
                throw SearchError.invalidRegularExpression(error.localizedDescription)
            }

            lock.lock()
            if cache[key] == nil {
                if order.count >= limit, let oldest = order.first {
                    order.removeFirst()
                    cache.removeValue(forKey: oldest)
                }
                cache[key] = compiled
                order.append(key)
            }
            lock.unlock()
            return compiled
        }
    }

    private static func canUseLiteralFastPath(options: SearchOptions) -> Bool {
        options.mode != .regularExpression && !options.wholeWord
    }

    private static func literalNeedle(query: String, options: SearchOptions) -> String {
        options.mode == .extended ? decodeExtended(query) : query
    }

    private static func literalCompareOptions(options: SearchOptions) -> NSString.CompareOptions {
        options.caseSensitive ? [.literal] : [.caseInsensitive]
    }

    private static func expression(query: String, options: SearchOptions) throws -> NSRegularExpression {
        let literal = options.mode == .extended ? decodeExtended(query) : query
        var pattern = options.regularExpression ? query : NSRegularExpression.escapedPattern(for: literal)
        // Notepad++ disables "whole word" in regex mode; grouping must not
        // change capture numbering or the meaning of a user's expression.
        if options.wholeWord && !options.regularExpression {
            pattern = #"(?<![\p{L}\p{N}_])(?:\#(pattern))(?![\p{L}\p{N}_])"#
        }
        var flags: NSRegularExpression.Options = []
        if !options.caseSensitive { flags.insert(.caseInsensitive) }
        if options.regularExpression {
            flags.insert(.anchorsMatchLines)
            if options.dotMatchesNewline { flags.insert(.dotMatchesLineSeparators) }
        }
        return try RegexCache.shared.expression(pattern: pattern, options: flags)
    }

    private static func boundedRange(_ range: NSRange?, length: Int) -> NSRange {
        guard let range else { return NSRange(location: 0, length: length) }
        guard range.location != NSNotFound, range.location >= 0, range.location <= length else {
            return NSRange(location: length, length: 0)
        }
        return NSRange(location: range.location, length: min(max(0, range.length), length - range.location))
    }

    private static func isInvalidExplicitRange(_ range: NSRange?, length: Int) -> Bool {
        guard let range else { return false }
        return range.location == NSNotFound || range.location < 0 || range.location > length || range.length < 0
    }

    private static func literalMatches(
        in source: NSString,
        needle: String,
        options: SearchOptions,
        range searchRange: NSRange?
    ) -> [NSRange] {
        guard !needle.isEmpty else { return [] }
        let totalLength = source.length
        guard !isInvalidExplicitRange(searchRange, length: totalLength) else { return [] }
        let bounds = boundedRange(searchRange, length: totalLength)
        guard bounds.length > 0 else { return [] }
        let compareOptions = literalCompareOptions(options: options)
        let end = NSMaxRange(bounds)
        var cursor = bounds.location
        var found: [NSRange] = []
        while cursor < end {
            let hit = source.range(
                of: needle,
                options: compareOptions,
                range: NSRange(location: cursor, length: end - cursor)
            )
            guard hit.location != NSNotFound else { break }
            found.append(hit)
            cursor = hit.length > 0 ? NSMaxRange(hit) : hit.location + 1
        }
        return found
    }

    private static func results(
        _ expression: NSRegularExpression, in text: String, range: NSRange?
    ) -> [NSTextCheckingResult] {
        let length = (text as NSString).length
        if isInvalidExplicitRange(range, length: length) {
            return []
        }
        return expression.matches(
            in: text,
            options: [.withTransparentBounds, .withoutAnchoringBounds],
            range: boundedRange(range, length: length)
        )
    }

    public static func matches(
        in text: String,
        query: String,
        options: SearchOptions,
        in searchRange: NSRange? = nil
    ) throws -> [NSRange] {
        guard !query.isEmpty else { return [] }
        if canUseLiteralFastPath(options: options) {
            let needle = literalNeedle(query: query, options: options)
            return literalMatches(in: text as NSString, needle: needle, options: options, range: searchRange)
        }
        return results(try expression(query: query, options: options), in: text, range: searchRange).map(\.range)
    }

    public static func nextMatch(
        in text: String,
        query: String,
        after location: Int,
        options: SearchOptions,
        direction: SearchDirection = .forward,
        wrap: Bool = true
    ) throws -> NSRange? {
        guard !query.isEmpty else { return nil }
        let source = text as NSString
        let length = source.length
        let clamped = min(max(location, 0), length)

        if canUseLiteralFastPath(options: options) {
            let needle = literalNeedle(query: query, options: options)
            guard !needle.isEmpty, length > 0 else { return nil }
            let compare = literalCompareOptions(options: options)
            switch direction {
            case .forward:
                if clamped < length {
                    let hit = source.range(of: needle, options: compare, range: NSRange(location: clamped, length: length - clamped))
                    if hit.location != NSNotFound { return hit }
                }
                guard wrap else { return nil }
                let wrapped = source.range(of: needle, options: compare, range: NSRange(location: 0, length: length))
                return wrapped.location != NSNotFound ? wrapped : nil
            case .backward:
                var backwardOptions = compare
                backwardOptions.insert(.backwards)
                if clamped > 0 {
                    let needleLen = (needle as NSString).length
                    var probeEnd = min(length, clamped + max(0, needleLen - 1))
                    while probeEnd > 0 {
                        let hit = source.range(of: needle, options: backwardOptions, range: NSRange(location: 0, length: probeEnd))
                        guard hit.location != NSNotFound else { break }
                        if hit.location < clamped { return hit }
                        probeEnd = hit.location
                    }
                }
                guard wrap else { return nil }
                let wrapped = source.range(of: needle, options: backwardOptions, range: NSRange(location: 0, length: length))
                return wrapped.location != NSNotFound ? wrapped : nil
            }
        }

        let regex = try expression(query: query, options: options)
        let matchingOptions: NSRegularExpression.MatchingOptions = [.withTransparentBounds, .withoutAnchoringBounds]
        switch direction {
        case .forward:
            if let hit = regex.firstMatch(
                in: text,
                options: matchingOptions,
                range: NSRange(location: clamped, length: length - clamped)
            ) {
                return hit.range
            }
            guard wrap else { return nil }
            return regex.firstMatch(in: text, options: matchingOptions, range: NSRange(location: 0, length: length))?.range
        case .backward:
            let all = results(regex, in: text, range: nil).map(\.range)
            guard !all.isEmpty else { return nil }
            return all.last(where: { $0.location < location }) ?? (wrap ? all.last : nil)
        }
    }

    public static func replaceAll(
        in text: String,
        query: String,
        replacement: String,
        options: SearchOptions,
        in searchRange: NSRange? = nil
    ) throws -> (text: String, count: Int) {
        guard !query.isEmpty else { return (text, 0) }
        let source = text as NSString

        if canUseLiteralFastPath(options: options) {
            let needle = literalNeedle(query: query, options: options)
            let ranges = literalMatches(in: source, needle: needle, options: options, range: searchRange)
            guard !ranges.isEmpty else { return (text, 0) }
            let fixed = options.mode == .extended ? decodeExtended(replacement) : replacement
            var chunks: [String] = []
            chunks.reserveCapacity(ranges.count * 2 + 1)
            var cursor = 0
            for range in ranges {
                if range.location > cursor {
                    chunks.append(source.substring(with: NSRange(location: cursor, length: range.location - cursor)))
                }
                chunks.append(fixed)
                cursor = NSMaxRange(range)
            }
            if cursor < source.length {
                chunks.append(source.substring(with: NSRange(location: cursor, length: source.length - cursor)))
            }
            return (chunks.joined(), ranges.count)
        }

        let expression = try expression(query: query, options: options)
        let all = results(expression, in: text, range: searchRange)
        guard !all.isEmpty else { return (text, 0) }
        let fixedReplacement: String? = switch options.mode {
        case .normal: replacement
        case .extended: decodeExtended(replacement)
        case .regularExpression: nil
        }
        var chunks: [String] = []
        chunks.reserveCapacity(all.count * 2 + 1)
        var cursor = 0
        for match in all {
            if match.range.location > cursor {
                chunks.append(source.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            }
            if let fixedReplacement {
                chunks.append(fixedReplacement)
            } else {
                chunks.append(replacementText(replacement, match: match, text: text, options: options))
            }
            cursor = NSMaxRange(match.range)
        }
        if cursor < source.length {
            chunks.append(source.substring(with: NSRange(location: cursor, length: source.length - cursor)))
        }
        return (chunks.joined(), all.count)
    }

    public static func replaceMatch(
        in text: String,
        range: NSRange,
        query: String,
        replacement: String,
        options: SearchOptions,
        in searchRange: NSRange? = nil
    ) throws -> (text: String, replacementRange: NSRange) {
        guard !query.isEmpty else { return (text, range) }
        let source = text as NSString
        let totalLength = source.length
        guard !isInvalidExplicitRange(searchRange, length: totalLength),
              range.location != NSNotFound,
              range.location >= 0,
              range.length >= 0,
              NSMaxRange(range) <= totalLength
        else { return (text, range) }
        let bounds = boundedRange(searchRange, length: totalLength)
        guard range.location >= bounds.location, NSMaxRange(range) <= NSMaxRange(bounds) else {
            return (text, range)
        }

        if canUseLiteralFastPath(options: options) {
            let needle = literalNeedle(query: query, options: options)
            guard !needle.isEmpty else { return (text, range) }
            let hit = source.range(of: needle, options: literalCompareOptions(options: options), range: range)
            guard hit == range else { return (text, range) }
            let value = options.mode == .extended ? decodeExtended(replacement) : replacement
            let result = source.replacingCharacters(in: range, with: value)
            return (result, NSRange(location: range.location, length: (value as NSString).length))
        }

        let expression = try expression(query: query, options: options)
        // Match against the full document with transparent bounds: lookarounds,
        // anchors, and whole-word boundaries keep real context without scanning
        // the entire document.
        guard let match = expression.firstMatch(
            in: text,
            options: [.withTransparentBounds, .withoutAnchoringBounds],
            range: range
        ), match.range == range else {
            return (text, range)
        }
        let value = replacementText(replacement, match: match, text: text, options: options)
        let result = source.replacingCharacters(in: range, with: value)
        return (
            result,
            NSRange(location: range.location, length: (value as NSString).length)
        )
    }

    /// Extended mode follows Searching::convertExtendedToString in Notepad++:
    /// unknown or incomplete escape sequences remain literal.
    public static func decodeExtended(_ text: String) -> String {
        let characters = Array(text)
        var result: [UInt16] = []
        var index = 0
        while index < characters.count {
            guard characters[index] == "\\", index + 1 < characters.count else {
                result.append(contentsOf: String(characters[index]).utf16); index += 1; continue
            }
            let next = characters[index + 1]
            let escapes: [Character: String] = ["n": "\n", "r": "\r", "t": "\t", "0": "\0", "\\": "\\"]
            if let value = escapes[next] {
                result.append(contentsOf: value.utf16); index += 2; continue
            }
            let formats: [Character: (Int, Int)] = ["b": (8, 2), "o": (3, 8), "d": (3, 10), "x": (2, 16), "u": (4, 16)]
            if let (count, radix) = formats[next], index + 2 + count <= characters.count {
                let digits = String(characters[(index + 2)..<(index + 2 + count)])
                if let value = UInt16(digits, radix: radix) {
                    result.append(value); index += 2 + count; continue
                }
            }
            result.append(contentsOf: "\\".utf16)
            result.append(contentsOf: String(next).utf16)
            index += 2
        }
        return String(decoding: result, as: UTF16.self)
    }

    public static func literalReplacement(_ text: String, options: SearchOptions) -> String {
        guard options.mode != .normal else { return text }
        var value = text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        if options.regularExpression { value = value.replacingOccurrences(of: "$", with: "\\$") }
        else { value = value.replacingOccurrences(of: "\0", with: "\\0") }
        return value
    }

    private static func replacementText(
        _ template: String, match: NSTextCheckingResult, text: String, options: SearchOptions
    ) -> String {
        if options.mode == .normal { return template }
        if options.mode == .extended { return decodeExtended(template) }
        let source = text as NSString
        func capture(_ number: Int) -> String {
            guard number >= 0, number < match.numberOfRanges else { return "" }
            let range = match.range(at: number)
            return range.location == NSNotFound ? "" : source.substring(with: range)
        }
        let chars = Array(template)
        var output = ""
        var index = 0
        while index < chars.count {
            let char = chars[index]
            if char == "\\", index + 1 < chars.count {
                let next = chars[index + 1]
                if let number = next.wholeNumberValue, next.isASCII {
                    output += capture(number)
                } else {
                    let escapes: [Character: String] = ["n": "\n", "r": "\r", "t": "\t", "a": "\u{7}", "f": "\u{c}", "e": "\u{1b}", "v": "\u{b}"]
                    output += escapes[next] ?? String(next)
                }
                index += 2; continue
            }
            if char == "$", index + 1 < chars.count {
                let next = chars[index + 1]
                if next == "$" { output += "$"; index += 2; continue }
                if next == "&" { output += capture(0); index += 2; continue }
                if next.isASCII, let number = next.wholeNumberValue {
                    output += capture(number); index += 2; continue
                }
                let named = next == "+" && index + 2 < chars.count && chars[index + 2] == "{"
                let start = index + (named ? 3 : 2)
                if (next == "{" || named), let end = chars[start...].firstIndex(of: "}") {
                    let key = String(chars[start..<end])
                    if named {
                        let range = match.range(withName: key)
                        if range.location != NSNotFound { output += source.substring(with: range) }
                    } else if let number = Int(key) {
                        output += capture(number)
                    } else {
                        output += String(chars[index...end])
                    }
                    index = end + 1; continue
                }
            }
            output.append(char); index += 1
        }
        return output
    }
}

public enum TextTransformation: String, CaseIterable, Identifiable, Sendable {
    case uppercase
    case lowercase
    case capitalize
    case trimTrailingWhitespace
    case sortLinesAscending
    case sortLinesDescending
    case removeDuplicateLines
    case base64Encode
    case base64Decode
    case urlEncode
    case urlDecode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .uppercase: "UPPERCASE"
        case .lowercase: "lowercase"
        case .capitalize: "Capitalize Words"
        case .trimTrailingWhitespace: "Trim Trailing Space"
        case .sortLinesAscending: "Sort Lines A → Z"
        case .sortLinesDescending: "Sort Lines Z → A"
        case .removeDuplicateLines: "Remove Duplicate Lines"
        case .base64Encode: "Base64 Encode"
        case .base64Decode: "Base64 Decode"
        case .urlEncode: "URL Encode"
        case .urlDecode: "URL Decode"
        }
    }

    public func apply(to text: String) -> String {
        switch self {
        case .uppercase:
            return text.uppercased()
        case .lowercase:
            return text.lowercased()
        case .capitalize:
            return text.capitalized
        case .trimTrailingWhitespace:
            return text
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { line -> Substring in
                    var end = line.endIndex
                    while end > line.startIndex {
                        let prev = line.index(before: end)
                        let ch = line[prev]
                        if ch == " " || ch == "\t" { end = prev } else { break }
                    }
                    return line[..<end]
                }
                .joined(separator: "\n")
        case .sortLinesAscending:
            return text.components(separatedBy: "\n").sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }.joined(separator: "\n")
        case .sortLinesDescending:
            return text.components(separatedBy: "\n").sorted {
                $0.localizedStandardCompare($1) == .orderedDescending
            }.joined(separator: "\n")
        case .removeDuplicateLines:
            var seen = Set<String>()
            return text.components(separatedBy: "\n").filter { seen.insert($0).inserted }.joined(separator: "\n")
        case .base64Encode:
            return Data(text.utf8).base64EncodedString()
        case .base64Decode:
            var normalized = text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            let rem = normalized.count % 4
            if rem > 0 { normalized += String(repeating: "=", count: 4 - rem) }
            guard let data = Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters]),
                  let decoded = String(data: data, encoding: .utf8) else {
                return text
            }
            return decoded
        case .urlEncode:
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
        case .urlDecode:
            let plusExpanded = text.replacingOccurrences(of: "+", with: " ")
            return plusExpanded.removingPercentEncoding ?? text
        }
    }
}

/// Naming styles visited, in order, by repeated "camel case" conversions:
/// orgName → org_name → org-name → ORG_NAME → ORG-NAME → orgName.
public enum IdentifierCase: Int, CaseIterable, Sendable {
    case camel
    case snake
    case kebab
    case screamingSnake
    case screamingKebab

    public var next: IdentifierCase {
        IdentifierCase(rawValue: (rawValue + 1) % IdentifierCase.allCases.count)!
    }
}

public enum IdentifierCaseConverter {
    private static let tokenPattern = try! NSRegularExpression(
        pattern: "[A-Za-z0-9]+(?:[_-][A-Za-z0-9]+)*"
    )

    /// Converts the selection, or the identifier around a caret, to the next
    /// naming style. The style is read from the text itself, so pressing the
    /// shortcut repeatedly walks the whole cycle without remembered state.
    public static func cycle(
        text: String,
        selection: NSRange
    ) -> (range: NSRange, replacement: String, selection: NSRange)? {
        let source = text as NSString
        let selection = NSIntersectionRange(selection, NSRange(location: 0, length: source.length))
        if selection.length > 0 {
            let selected = source.substring(with: selection)
            let replacement = cycle(selected)
            guard replacement != selected else { return nil }
            let length = (replacement as NSString).length
            return (selection, replacement, NSRange(location: selection.location, length: length))
        }
        let caret = selection.location
        let lineRange = source.lineRange(for: NSRange(location: caret, length: 0))
        let match = tokenPattern.matches(in: text, range: lineRange).first {
            $0.range.location <= caret && caret <= NSMaxRange($0.range)
        }
        guard let range = match?.range else { return nil }
        let token = source.substring(with: range)
        let replacement = cycle(token)
        guard replacement != token else { return nil }
        let end = range.location + (replacement as NSString).length
        return (range, replacement, NSRange(location: end, length: 0))
    }

    /// Converts every identifier in `text` to the style after the one used by
    /// its first identifier, so a mixed selection ends up consistent.
    public static func cycle(_ text: String) -> String {
        let source = text as NSString
        let matches = tokenPattern.matches(in: text, range: NSRange(location: 0, length: source.length))
        let tokens = matches.map { source.substring(with: $0.range) }
        guard let reference = tokens.first(where: { words(in: $0).count > 1 }) ?? tokens.first else {
            return text
        }
        var target = style(of: reference).next
        for _ in IdentifierCase.allCases {
            let output = NSMutableString(string: text)
            for match in matches.reversed() {
                let token = source.substring(with: match.range)
                output.replaceCharacters(in: match.range, with: format(words(in: token), as: target))
            }
            if output as String != text { return output as String }
            target = target.next
        }
        return text
    }

    static func style(of token: String) -> IdentifierCase {
        let hasLower = token.contains { $0.isLowercase }
        let hasUpper = token.contains { $0.isUppercase }
        if token.contains("_") { return hasLower ? .snake : .screamingSnake }
        if token.contains("-") { return hasLower ? .kebab : .screamingKebab }
        if hasUpper && !hasLower { return .screamingSnake }
        return .camel
    }

    /// Splits on `_`, `-` and case boundaries; `XMLHttpRequest` gives
    /// xml, http, request.
    static func words(in token: String) -> [String] {
        let characters = Array(token)
        var words: [String] = []
        var current = ""
        for (index, character) in characters.enumerated() {
            if character == "_" || character == "-" {
                if !current.isEmpty { words.append(current) }
                current = ""
                continue
            }
            if character.isUppercase, let previous = current.last {
                let nextIsLower = index + 1 < characters.count && characters[index + 1].isLowercase
                if previous.isLowercase || previous.isNumber || (previous.isUppercase && nextIsLower) {
                    words.append(current)
                    current = ""
                }
            }
            current.append(character)
        }
        if !current.isEmpty { words.append(current) }
        return words.map { $0.lowercased() }
    }

    static func format(_ words: [String], as style: IdentifierCase) -> String {
        switch style {
        case .camel:
            guard let first = words.first else { return "" }
            return first + words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        case .snake: return words.joined(separator: "_")
        case .kebab: return words.joined(separator: "-")
        case .screamingSnake: return words.joined(separator: "_").uppercased()
        case .screamingKebab: return words.joined(separator: "-").uppercased()
        }
    }
}

/// Multiline object/array regions that can be collapsed in the editor.
public enum JSONFolding {
    /// Returns a map from the opening delimiter's 1-based line number to the
    /// UTF-16 range of lines after that delimiter through its matching close.
    /// The opening line is intentionally kept visible (so its +/- control and
    /// opening brace remain available); the closing line is part of the hidden
    /// range, matching Scintilla/Notepad++'s fold contraction behavior.
    public static func regions(in source: String) -> [Int: NSRange] {
        guard !source.isEmpty else { return [:] }
        var sourceCopy = source
        sourceCopy.makeContiguousUTF8()
        return sourceCopy.utf8.withContiguousStorageIfAvailable { bytes -> [Int: NSRange] in
            let count = bytes.count
            guard count > 0 else { return [:] }
            var lineStarts = [0]
            lineStarts.reserveCapacity(max(1, count / 40))
            var stack: [(byte: UInt8, line: Int)] = []
            var completed: [(openLine: Int, closeLine: Int)] = []
            var i = 0
            var utf16 = 0
            var line = 1
            var inString = false
            var escaped = false

            @inline(__always)
            func advanceUTF16(_ byte: UInt8) {
                if byte & 0xC0 != 0x80 {
                    utf16 += byte >= 0xF0 ? 2 : 1
                }
            }

            while i < count {
                let b = bytes[i]
                if inString {
                    if escaped { escaped = false }
                    else if b == 92 { escaped = true }
                    else if b == 34 { inString = false }
                    advanceUTF16(b)
                    if b == 10 {
                        line += 1
                        lineStarts.append(utf16)
                    }
                    i += 1
                    continue
                }
                if b == 34 {
                    inString = true
                    utf16 += 1
                    i += 1
                    continue
                }
                if b == 47, i + 1 < count {
                    let next = bytes[i + 1]
                    if next == 47 {
                        utf16 += 2
                        i += 2
                        while i < count, bytes[i] != 10 {
                            advanceUTF16(bytes[i])
                            i += 1
                        }
                        continue
                    }
                    if next == 42 {
                        utf16 += 2
                        i += 2
                        while i + 1 < count {
                            let cur = bytes[i]
                            if cur == 42, bytes[i + 1] == 47 {
                                utf16 += 2
                                i += 2
                                break
                            }
                            advanceUTF16(cur)
                            if cur == 10 {
                                line += 1
                                lineStarts.append(utf16)
                            }
                            i += 1
                        }
                        if i == count - 1 {
                            advanceUTF16(bytes[i])
                            i += 1
                        }
                        continue
                    }
                }
                if b == 123 || b == 91 {
                    stack.append((b, line))
                } else if (b == 125 || b == 93), let opening = stack.last,
                          (opening.byte == 123 && b == 125) || (opening.byte == 91 && b == 93) {
                    stack.removeLast()
                    if line > opening.line {
                        completed.append((openLine: opening.line, closeLine: line))
                    }
                }
                advanceUTF16(b)
                if b == 10 {
                    line += 1
                    lineStarts.append(utf16)
                }
                i += 1
            }

            var result: [Int: NSRange] = [:]
            result.reserveCapacity(completed.count)
            for pair in completed {
                guard pair.openLine < lineStarts.count else { continue }
                let start = lineStarts[pair.openLine]
                let end = pair.closeLine < lineStarts.count ? lineStarts[pair.closeLine] : utf16
                if end > start {
                    result[pair.openLine] = NSRange(location: start, length: end - start)
                }
            }
            return result
        } ?? [:]
    }
}

/// Brace-based fold regions for C-like languages. Only `{`/`}` pairs create
/// fold points — parentheses and brackets are too noisy for an outline fold.
public enum BraceFolding {
    public static func regions(in source: String) -> [Int: NSRange] {
        guard !source.isEmpty else { return [:] }
        var sourceCopy = source
        sourceCopy.makeContiguousUTF8()
        return sourceCopy.utf8.withContiguousStorageIfAvailable { bytes -> [Int: NSRange] in
            let count = bytes.count
            guard count > 0 else { return [:] }
            var lineStarts = [0]
            lineStarts.reserveCapacity(max(1, count / 40))
            var stack: [Int] = []
            var completed: [(openLine: Int, closeLine: Int)] = []
            var i = 0
            var utf16 = 0
            var line = 1
            var inString = false
            var stringDelimiter: UInt8 = 0
            var escaped = false
            var inLineComment = false
            var inBlockComment = false

            @inline(__always)
            func advanceUTF16(_ byte: UInt8) {
                if byte & 0xC0 != 0x80 {
                    utf16 += byte >= 0xF0 ? 2 : 1
                }
            }

            while i < count {
                let b = bytes[i]
                if inLineComment {
                    advanceUTF16(b)
                    if b == 10 {
                        inLineComment = false
                        line += 1
                        lineStarts.append(utf16)
                    }
                    i += 1
                    continue
                }
                if inBlockComment {
                    if b == 42, i + 1 < count, bytes[i + 1] == 47 {
                        utf16 += 2
                        i += 2
                        inBlockComment = false
                        continue
                    }
                    advanceUTF16(b)
                    if b == 10 {
                        line += 1
                        lineStarts.append(utf16)
                    }
                    i += 1
                    continue
                }
                if inString {
                    if escaped { escaped = false }
                    else if b == 92 { escaped = true }
                    else if b == stringDelimiter { inString = false }
                    advanceUTF16(b)
                    if b == 10 {
                        line += 1
                        lineStarts.append(utf16)
                    }
                    i += 1
                    continue
                }
                if b == 34 || b == 39 {
                    inString = true
                    stringDelimiter = b
                    utf16 += 1
                    i += 1
                    continue
                }
                if b == 47, i + 1 < count {
                    let next = bytes[i + 1]
                    if next == 47 {
                        inLineComment = true
                        utf16 += 2
                        i += 2
                        continue
                    }
                    if next == 42 {
                        inBlockComment = true
                        utf16 += 2
                        i += 2
                        continue
                    }
                }
                if b == 123 {
                    stack.append(line)
                } else if b == 125, let openLine = stack.popLast() {
                    if line > openLine {
                        completed.append((openLine: openLine, closeLine: line))
                    }
                }
                advanceUTF16(b)
                if b == 10 {
                    line += 1
                    lineStarts.append(utf16)
                }
                i += 1
            }

            var result: [Int: NSRange] = [:]
            result.reserveCapacity(completed.count)
            for pair in completed {
                guard pair.openLine < lineStarts.count else { continue }
                let start = lineStarts[pair.openLine]
                let end = pair.closeLine < lineStarts.count ? lineStarts[pair.closeLine] : utf16
                if end > start {
                    result[pair.openLine] = NSRange(location: start, length: end - start)
                }
            }
            return result
        } ?? [:]
    }

    public static func supports(_ language: SyntaxLanguage) -> Bool {
        switch language {
        case .swift, .objectiveC, .c, .cpp, .javascript, .typescript, .css:
            return true
        default:
            return false
        }
    }
}

/// Locates the smallest JSON member/array item around the caret so editors can
/// remove a value without forcing the user to manually select punctuation.
/// This is intentionally a lexical helper: it stays fast for large documents,
/// tolerates JSONC comments, and does not deserialize the whole file.
public enum JSONValueEditing {
    private enum TokenKind: Equatable {
        case string
        case atom
        case opening(Character)
        case closing(Character)
        case colon
        case comma
    }

    private struct Token {
        let kind: TokenKind
        let range: NSRange
    }

    private struct Pair {
        let open: Int
        let close: Int
        let kind: Character
    }

    /// Returns the range to remove for the JSON value/member at `selection`.
    /// Object members include their key and comma; array entries include the
    /// entry and comma. The root value itself is returned for a root document.
    public static func deletionRange(in source: String, selection: NSRange) -> NSRange? {
        let text = source as NSString
        guard text.length > 0 else { return nil }
        let tokens = tokenize(source)
        guard !tokens.isEmpty else { return nil }
        let safeLocation = min(max(selection.location, 0), text.length)
        let safeEnd = min(max(NSMaxRange(selection), safeLocation), text.length)

        let candidateIndex = tokens.firstIndex { token in
            let start = token.range.location
            let end = NSMaxRange(token.range)
            return (selection.length > 0 && start < safeEnd && end > safeLocation)
                || (selection.length == 0 && safeLocation >= start && safeLocation <= end)
        }
        guard let index = candidateIndex else { return nil }

        var valueIndex = index
        if case .string = tokens[valueIndex].kind,
           valueIndex + 1 < tokens.count,
           tokens[valueIndex + 1].kind == .colon {
            valueIndex += 2
        } else if tokens[valueIndex].kind == .colon, valueIndex + 1 < tokens.count {
            valueIndex += 1
        }
        guard valueIndex < tokens.count else { return nil }
        let pairs = matchingPairs(tokens)
        let valueToken = tokens[valueIndex]
        guard isValueToken(valueToken.kind) else { return nil }
        let valueRange: NSRange
        var valueEndIndex = valueIndex
        if case .opening = valueToken.kind,
           let pair = pairs.first(where: { $0.open == valueToken.range.location }) {
            valueRange = NSRange(location: pair.open, length: pair.close - pair.open)
            valueEndIndex = tokens.firstIndex { $0.range.location == pair.close - 1 } ?? valueIndex
        } else {
            valueRange = valueToken.range
        }
        let containing = pairs
            .filter { $0.open < valueRange.location && NSMaxRange(valueRange) <= $0.close }
            .sorted { ($0.close - $0.open) < ($1.close - $1.open) }
            .first

        guard let container = containing else { return valueRange }
        let containerIsObject = container.kind == "{"
        var memberStart = valueIndex
        if containerIsObject {
            guard valueIndex >= 2,
                  case .colon = tokens[valueIndex - 1].kind,
                  case .string = tokens[valueIndex - 2].kind else { return valueRange }
            memberStart = valueIndex - 2
        }

        let memberEnd = valueEndIndex
        let after = memberEnd + 1
        if after < tokens.count, tokens[after].kind == .comma {
            return NSRange(
                location: tokens[memberStart].range.location,
                length: NSMaxRange(tokens[after].range) - tokens[memberStart].range.location
            )
        }
        if memberStart > 0,
           tokens[memberStart - 1].kind == .comma,
           tokens[memberStart - 1].range.location > container.open {
            return NSRange(
                location: tokens[memberStart - 1].range.location,
                length: NSMaxRange(tokens[memberEnd].range) - tokens[memberStart - 1].range.location
            )
        }
        return NSRange(
            location: tokens[memberStart].range.location,
            length: NSMaxRange(tokens[memberEnd].range) - tokens[memberStart].range.location
        )
    }

    private static func isValueToken(_ kind: TokenKind) -> Bool {
        switch kind {
        case .string, .atom, .opening: return true
        default: return false
        }
    }

    private static func matchingPairs(_ tokens: [Token]) -> [Pair] {
        var stack: [(index: Int, kind: Character)] = []
        var pairs: [Pair] = []
        for (index, token) in tokens.enumerated() {
            switch token.kind {
            case .opening(let kind): stack.append((index, kind))
            case .closing(let kind):
                guard let last = stack.last,
                      (last.kind == "{" && kind == "}") || (last.kind == "[" && kind == "]")
                else { continue }
                stack.removeLast()
                pairs.append(Pair(
                    open: tokens[last.index].range.location,
                    close: NSMaxRange(token.range),
                    kind: last.kind
                ))
            default: break
            }
        }
        return pairs
    }

    private static func tokenize(_ source: String) -> [Token] {
        let text = source as NSString
        var result: [Token] = []
        result.reserveCapacity(min(text.length / 4, 200_000))
        var index = 0
        while index < text.length {
            let character = text.character(at: index)
            if character == 32 || character == 9 || character == 10 || character == 13 {
                index += 1; continue
            }
            if character == 47, index + 1 < text.length {
                let next = text.character(at: index + 1)
                if next == 47 {
                    index += 2
                    while index < text.length, text.character(at: index) != 10 { index += 1 }
                    continue
                }
                if next == 42 {
                    index += 2
                    while index + 1 < text.length {
                        if text.character(at: index) == 42, text.character(at: index + 1) == 47 {
                            index += 2; break
                        }
                        index += 1
                    }
                    continue
                }
            }
            let start = index
            switch character {
            case 34:
                index += 1
                var escaped = false
                while index < text.length {
                    let value = text.character(at: index)
                    index += 1
                    if escaped { escaped = false }
                    else if value == 92 { escaped = true }
                    else if value == 34 { break }
                }
                result.append(Token(kind: .string, range: NSRange(location: start, length: index - start)))
            case 123: index += 1; result.append(Token(kind: .opening("{"), range: NSRange(location: start, length: 1)))
            case 91: index += 1; result.append(Token(kind: .opening("["), range: NSRange(location: start, length: 1)))
            case 125: index += 1; result.append(Token(kind: .closing("}"), range: NSRange(location: start, length: 1)))
            case 93: index += 1; result.append(Token(kind: .closing("]"), range: NSRange(location: start, length: 1)))
            case 58: index += 1; result.append(Token(kind: .colon, range: NSRange(location: start, length: 1)))
            case 44: index += 1; result.append(Token(kind: .comma, range: NSRange(location: start, length: 1)))
            default:
                index += 1
                while index < text.length {
                    let value = text.character(at: index)
                    if value == 32 || value == 9 || value == 10 || value == 13
                        || [34, 44, 58, 91, 93, 123, 125].contains(Int(value)) { break }
                    index += 1
                }
                result.append(Token(kind: .atom, range: NSRange(location: start, length: index - start)))
            }
        }
        return result
    }
}

/// Fast single-pass UTF-8 → UTF-16 line-start index shared by search,
/// navigation, column selection and outline tools to eliminate O(M×N) rescans.
public struct LineStartIndex: Sendable, Equatable {
    public let starts: [Int]
    public let utf16Length: Int
    public let lineCount: Int

    public init(text: String) {
        var copy = text
        copy.makeContiguousUTF8()
        var builtStarts = [0]
        var totalUTF16 = 0
        var lfCount = 1
        copy.utf8.withContiguousStorageIfAvailable { bytes in
            builtStarts.reserveCapacity(max(1, bytes.count / 40))
            var prev: UInt8 = 0
            for byte in bytes {
                if byte == 0x0A {
                    if prev != 0x0D { lfCount += 1 }
                    totalUTF16 += 1
                    builtStarts.append(totalUTF16)
                } else if byte & 0xC0 != 0x80 {
                    totalUTF16 += byte >= 0xF0 ? 2 : 1
                }
                prev = byte
            }
        }
        self.starts = builtStarts
        self.utf16Length = totalUTF16
        self.lineCount = lfCount
    }

    public init(starts: [Int], utf16Length: Int, lineCount: Int? = nil) {
        self.starts = starts.isEmpty ? [0] : starts
        self.utf16Length = max(0, utf16Length)
        self.lineCount = lineCount ?? max(1, starts.count)
    }

    public func lineAndColumn(atUTF16Location location: Int) -> (line: Int, column: Int) {
        let safe = min(max(location, 0), utf16Length)
        let idx = zeroBasedLine(atUTF16Location: safe)
        return (idx + 1, safe - starts[idx] + 1)
    }

    public func lineNumber(atUTF16Offset location: Int) -> Int {
        zeroBasedLine(atUTF16Location: min(max(location, 0), utf16Length)) + 1
    }

    public func zeroBasedLine(atUTF16Location location: Int) -> Int {
        let safe = min(max(location, 0), utf16Length)
        var low = 0
        var high = starts.count
        while low < high {
            let mid = low + (high - low) / 2
            if starts[mid] <= safe { low = mid + 1 } else { high = mid }
        }
        return max(0, low - 1)
    }

    public func fullLineRange(atZeroBasedLine line: Int) -> NSRange {
        let clamped = min(max(line, 0), starts.count - 1)
        let start = starts[clamped]
        let end = clamped + 1 < starts.count ? starts[clamped + 1] : utf16Length
        return NSRange(location: start, length: max(0, end - start))
    }
}

public enum TextStatistics {
    public static func lineAndColumn(in text: String, utf16Location: Int) -> (line: Int, column: Int) {
        guard utf16Location > 0, !text.isEmpty else { return (1, 1) }
        var copy = text
        copy.makeContiguousUTF8()
        var line = 1
        var lineStart = 0
        var utf16 = 0
        copy.utf8.withContiguousStorageIfAvailable { bytes in
            for byte in bytes {
                if utf16 >= utf16Location { break }
                if byte == 0x0A {
                    utf16 += 1
                    line += 1
                    lineStart = utf16
                } else if byte & 0xC0 != 0x80 {
                    utf16 += byte >= 0xF0 ? 2 : 1
                }
            }
        }
        let safeLocation = min(utf16Location, utf16)
        return (line, max(1, safeLocation - lineStart + 1))
    }

    /// Counts "\n" characters. A CR LF pair is one Character in Swift, so an
    /// LF directly after CR is not a "\n" character; scanning UTF-8 bytes
    /// with that rule matches the Character count without grapheme breaking.
    public static func lineCount(in text: String) -> Int {
        var copy = text
        copy.makeContiguousUTF8()
        var count = 1
        copy.utf8.withContiguousStorageIfAvailable { bytes in
            var previous: UInt8 = 0
            for byte in bytes {
                if byte == 0x0A, previous != 0x0D { count += 1 }
                previous = byte
            }
        }
        return count
    }

    public static func wordCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).count
    }

    public static func characterCount(in text: String) -> Int {
        text.count
    }

    public static func byteCount(in text: String) -> Int {
        text.lengthOfBytes(using: .utf8)
    }
}

/// Selection helpers used by the UIKit editor. Keeping the range calculation
/// independent from the view makes it cheap to exercise with large documents
/// and prevents a Select All implementation from accidentally walking every
/// line (which is especially costly when column mode is enabled).
public enum TextSelectionEngine {
    public static func allRange(in text: String) -> NSRange {
        NSRange(location: 0, length: (text as NSString).length)
    }
}

/// Per-document viewport cache. The editor view converts to/from CGPoint at
/// its UIKit boundary; this value type keeps the state logic testable without
/// requiring a UIKit test target.
///
/// `anchorLocation` is the UTF-16 index of the first visible line and
/// `anchorPixelDelta` is the sub-line pixel offset. Together they are the
/// same model Scintilla uses (`topLine` plus a pixel delta): a raw content
/// offset becomes wrong when TextKit replaces an estimated content size,
/// but the line anchor still refers to the line the user was reading.
public struct EditorScrollPosition: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let anchorLocation: Int
    public let anchorPixelDelta: Double

    public init(
        x: Double = 0,
        y: Double = 0,
        anchorLocation: Int = 0,
        anchorPixelDelta: Double = 0
    ) {
        self.x = x
        self.y = y
        self.anchorLocation = anchorLocation
        self.anchorPixelDelta = anchorPixelDelta
    }
}

/// Converts between a scroll offset and the first visible line.
/// Scintilla stores the viewport as a line index, so a later layout pass can
/// put that same line back on screen instead of clamping a stale pixel offset
/// to the top or the end of the document.
public enum ViewportAnchorMath {
    public static func capture(
        contentOffsetY: Double,
        insetTop: Double,
        lineHeight: Double,
        lineCount: Int
    ) -> (line: Int, pixelDelta: Double) {
        let height = max(lineHeight, 1)
        let count = max(lineCount, 1)
        let textY = contentOffsetY - insetTop
        var line = Int(floor(textY / height))
        if textY < 0 { line = 0 }
        line = min(max(0, line), count - 1)
        let pixelDelta = contentOffsetY - insetTop - Double(line) * height
        return (line, pixelDelta)
    }

    public static func contentOffsetY(
        line: Int,
        pixelDelta: Double,
        insetTop: Double,
        lineHeight: Double
    ) -> Double {
        let countLine = max(0, line)
        return insetTop + Double(countLine) * max(lineHeight, 1) + pixelDelta
    }
}

public final class DocumentScrollPositionStore: @unchecked Sendable {
    private var offsets: [UUID: EditorScrollPosition] = [:]

    public init() {}

    public func set(_ offset: EditorScrollPosition, for documentID: UUID) {
        offsets[documentID] = offset
    }

    public func offset(for documentID: UUID) -> EditorScrollPosition? {
        offsets[documentID]
    }

    public func remove(for documentID: UUID) {
        offsets.removeValue(forKey: documentID)
    }
}

public struct RectangularSelection: Equatable, Sendable {
    public let ranges: [NSRange]
    public let startColumn: Int
    public let endColumn: Int

    public init(ranges: [NSRange], startColumn: Int, endColumn: Int) {
        self.ranges = ranges
        self.startColumn = startColumn
        self.endColumn = endColumn
    }
}

/// Converts two UTF-16 caret locations into one same-column range per line.
/// The result intentionally keeps zero-length ranges for short lines so column
/// paste can pad those lines to the requested insertion column.
public enum RectangularSelectionEngine {
    public struct ReplacementPlan: Equatable, Sendable {
        public let affectedRange: NSRange
        public let replacementText: String
        public let nextSelection: RectangularSelection?
        public let caretLocation: Int
    }

    public static func selection(in text: String, anchor: Int, head: Int) -> RectangularSelection {
        let index = LineStartIndex(text: text)
        return selection(in: text as NSString, lineStarts: index.starts, anchor: anchor, head: head)
    }

    public static func selection(
        in nsText: NSString,
        lineStarts: [Int],
        anchor: Int,
        head: Int
    ) -> RectangularSelection {
        let anchorPos = position(of: anchor, in: nsText, lineStarts: lineStarts)
        let headPos = position(of: head, in: nsText, lineStarts: lineStarts)
        return selection(
            in: nsText,
            lineStarts: lineStarts,
            startLine: min(anchorPos.line, headPos.line),
            endLine: max(anchorPos.line, headPos.line),
            startColumn: min(anchorPos.column, headPos.column),
            endColumn: max(anchorPos.column, headPos.column)
        )
    }

    /// Builds a rectangular selection using zero-based line and UTF-16 column
    /// indexes. Columns past a short line are retained as zero-length ranges so
    /// typing and pasting can pad that line to the requested visual column.
    public static func selection(
        in text: String,
        startLine: Int,
        endLine: Int,
        startColumn: Int,
        endColumn: Int
    ) -> RectangularSelection {
        let index = LineStartIndex(text: text)
        return selection(
            in: text as NSString,
            lineStarts: index.starts,
            startLine: startLine,
            endLine: endLine,
            startColumn: startColumn,
            endColumn: endColumn
        )
    }

    public static func selection(
        in nsText: NSString,
        lineStarts: [Int],
        startLine: Int,
        endLine: Int,
        startColumn: Int,
        endColumn: Int
    ) -> RectangularSelection {
        let starts = lineStarts.isEmpty ? [0] : lineStarts
        let lineCount = starts.count
        let firstLine = min(max(min(startLine, endLine), 0), lineCount - 1)
        let lastLine = min(max(max(startLine, endLine), firstLine), lineCount - 1)
        let lowerColumn = max(min(startColumn, endColumn), 0)
        let upperColumn = max(max(startColumn, endColumn), lowerColumn)

        var ranges: [NSRange] = []
        ranges.reserveCapacity(lastLine - firstLine + 1)
        for line in firstLine...lastLine {
            let lineRange = contentRange(forLine: line, in: nsText, lineStarts: starts)
            let rangeStart = min(lowerColumn, lineRange.length)
            let rangeEnd = min(upperColumn, lineRange.length)
            ranges.append(NSRange(
                location: lineRange.location + rangeStart,
                length: max(0, rangeEnd - rangeStart)
            ))
        }
        return RectangularSelection(ranges: ranges, startColumn: lowerColumn, endColumn: upperColumn)
    }

    /// Computes a single minimal slice replacement for a rectangular selection
    /// in O(affectedSpan) instead of O(lines × documentLength).
    public static func planReplacement(
        in nsText: NSString,
        lineStarts: [Int],
        selection: RectangularSelection,
        with replacement: String
    ) -> ReplacementPlan? {
        guard let first = selection.ranges.first, let last = selection.ranges.last else { return nil }
        let starts = lineStarts.isEmpty ? [0] : lineStarts
        let totalLength = nsText.length
        let affectedStart = min(max(0, first.location), totalLength)
        let affectedEnd = min(max(affectedStart, NSMaxRange(last)), totalLength)
        let affectedRange = NSRange(location: affectedStart, length: affectedEnd - affectedStart)

        let replacementLines = replacement.components(separatedBy: .newlines)
        let distributesLines = replacementLines.count == selection.ranges.count
        let replacementIsUniform = !distributesLines || Set(replacementLines).count <= 1
        let insertedUniform = distributesLines ? (replacementLines.first ?? "") : replacement
        let nextCaretColumn = selection.startColumn + (insertedUniform as NSString).length

        let firstLineIndex = zeroBasedLine(at: affectedStart, in: starts)
        var chunks: [String] = []
        chunks.reserveCapacity(selection.ranges.count * 2 + 1)
        var cursor = affectedStart
        var cumulativeDelta = 0
        var nextRanges: [NSRange] = []
        if replacementIsUniform {
            nextRanges.reserveCapacity(selection.ranges.count)
        }

        for (i, rawRange) in selection.ranges.enumerated() {
            let loc = min(max(cursor, rawRange.location), totalLength)
            if loc > cursor {
                chunks.append(nsText.substring(with: NSRange(location: cursor, length: loc - cursor)))
            }
            let safeLength = min(max(0, rawRange.length), totalLength - loc)
            let lineIdx = min(firstLineIndex + i, starts.count - 1)
            let oldLine = contentRange(forLine: lineIdx, in: nsText, lineStarts: starts)
            let newLineStart = oldLine.location + cumulativeDelta

            var value = distributesLines ? replacementLines[i] : replacement
            if !value.isEmpty {
                let existingColumn = max(0, loc - oldLine.location)
                if existingColumn < selection.startColumn {
                    value = String(repeating: " ", count: selection.startColumn - existingColumn) + value
                }
            }
            let valueUTF16Len = (value as NSString).length
            chunks.append(value)

            let lineDelta = valueUTF16Len - safeLength
            if replacementIsUniform {
                let newContentLen = max(0, oldLine.length + lineDelta)
                let col = min(nextCaretColumn, newContentLen)
                nextRanges.append(NSRange(location: newLineStart + col, length: 0))
            }
            cumulativeDelta += lineDelta
            cursor = loc + safeLength
        }
        if cursor < affectedEnd {
            chunks.append(nsText.substring(with: NSRange(location: cursor, length: affectedEnd - cursor)))
        }

        let replacementText = chunks.joined()
        let nextSelection: RectangularSelection? = replacementIsUniform
            ? RectangularSelection(ranges: nextRanges, startColumn: nextCaretColumn, endColumn: nextCaretColumn)
            : nil
        let caret = nextRanges.first?.location ?? min(affectedStart, totalLength + cumulativeDelta)
        return ReplacementPlan(
            affectedRange: affectedRange,
            replacementText: replacementText,
            nextSelection: nextSelection,
            caretLocation: caret
        )
    }

    private static func zeroBasedLine(at location: Int, in starts: [Int]) -> Int {
        var low = 0
        var high = starts.count
        while low < high {
            let mid = low + (high - low) / 2
            if starts[mid] <= location { low = mid + 1 } else { high = mid }
        }
        return max(0, low - 1)
    }

    private static func contentRange(forLine line: Int, in text: NSString, lineStarts: [Int]) -> NSRange {
        let start = lineStarts[line]
        var end = line + 1 < lineStarts.count ? lineStarts[line + 1] : text.length
        while end > start {
            let ch = text.character(at: end - 1)
            if ch == 10 || ch == 13 { end -= 1 } else { break }
        }
        return NSRange(location: start, length: max(0, end - start))
    }

    private static func position(
        of rawLocation: Int,
        in text: NSString,
        lineStarts: [Int]
    ) -> (line: Int, column: Int) {
        let starts = lineStarts.isEmpty ? [0] : lineStarts
        let location = min(max(rawLocation, 0), text.length)
        let line = zeroBasedLine(at: location, in: starts)
        let content = contentRange(forLine: line, in: text, lineStarts: starts)
        let column = min(max(0, location - content.location), content.length)
        return (line, column)
    }
}

public enum LineEditingAction: String, CaseIterable, Identifiable, Sendable {
    case duplicate
    case delete
    case moveUp
    case moveDown
    case toggleComment
    case indent
    case outdent
    case joinWithNext
    case removeEmptyLines

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .duplicate: "Duplicate Line"
        case .delete: "Delete Line"
        case .moveUp: "Move Line Up"
        case .moveDown: "Move Line Down"
        case .toggleComment: "Toggle Comment"
        case .indent: "Indent"
        case .outdent: "Outdent"
        case .joinWithNext: "Join Lines"
        case .removeEmptyLines: "Remove Empty Lines"
        }
    }
}

public struct TextEditingResult: Equatable, Sendable {
    public let text: String
    public let selection: NSRange

    public init(text: String, selection: NSRange) {
        self.text = text
        self.selection = selection
    }
}

public enum LineEditingEngine {
    public static func apply(
        _ action: LineEditingAction,
        to text: String,
        selection: NSRange,
        language: SyntaxLanguage
    ) -> TextEditingResult {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let safeSelection = NSIntersectionRange(selection, fullRange)
        let probe = safeSelection.length == 0 && safeSelection.location == nsText.length && nsText.length > 0
            ? NSRange(location: safeSelection.location - 1, length: 0)
            : safeSelection
        let linesRange = nsText.lineRange(for: probe)

        switch action {
        case .duplicate:
            let block = nsText.substring(with: linesRange)
            let separator = block.hasSuffix("\n") || linesRange.location == 0 && nsText.length == 0 ? "" : "\n"
            let insertion = separator + block
            let result = NSMutableString(string: text)
            result.insert(insertion, at: NSMaxRange(linesRange))
            return TextEditingResult(
                text: result as String,
                selection: NSRange(location: NSMaxRange(linesRange) + (separator as NSString).length, length: block.utf16.count)
            )

        case .delete:
            let result = nsText.replacingCharacters(in: linesRange, with: "")
            return TextEditingResult(
                text: result,
                selection: NSRange(location: min(linesRange.location, (result as NSString).length), length: 0)
            )

        case .moveUp:
            guard linesRange.location > 0 else {
                return TextEditingResult(text: text, selection: safeSelection)
            }
            let previousRange = nsText.lineRange(for: NSRange(location: linesRange.location - 1, length: 0))
            let previous = nsText.substring(with: previousRange)
            let current = nsText.substring(with: linesRange)
            let union = NSUnionRange(previousRange, linesRange)
            let swapped: String
            if current.hasSuffix("\n") {
                swapped = current + previous
            } else {
                swapped = current + "\n" + String(previous.dropLast())
            }
            let result = nsText.replacingCharacters(in: union, with: swapped)
            let delta = previousRange.length
            return TextEditingResult(
                text: result,
                selection: NSRange(location: max(0, safeSelection.location - delta), length: safeSelection.length)
            )

        case .moveDown:
            guard NSMaxRange(linesRange) < nsText.length else {
                return TextEditingResult(text: text, selection: safeSelection)
            }
            let nextRange = nsText.lineRange(for: NSRange(location: NSMaxRange(linesRange), length: 0))
            let current = nsText.substring(with: linesRange)
            let next = nsText.substring(with: nextRange)
            let union = NSUnionRange(linesRange, nextRange)
            let swapped: String
            if next.hasSuffix("\n") {
                swapped = next + current
            } else {
                swapped = next + "\n" + String(current.dropLast())
            }
            let result = nsText.replacingCharacters(in: union, with: swapped)
            let delta = nextRange.length + (next.hasSuffix("\n") ? 0 : 1)
            return TextEditingResult(
                text: result,
                selection: NSRange(location: safeSelection.location + delta, length: safeSelection.length)
            )

        case .toggleComment:
            let prefix = commentPrefix(for: language)
            let block = nsText.substring(with: linesRange)
            let lines = block.components(separatedBy: "\n")
            let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            let shouldUncomment = !nonEmpty.isEmpty && nonEmpty.allSatisfy {
                $0.trimmingCharacters(in: .whitespaces).hasPrefix(prefix)
            }
            let transformed = lines.map { line -> String in
                guard !line.isEmpty else { return line }
                let whitespaceCount = line.prefix(while: { $0 == " " || $0 == "\t" }).count
                let index = line.index(line.startIndex, offsetBy: whitespaceCount)
                if shouldUncomment, line[index...].hasPrefix(prefix) {
                    let afterPrefix = line.index(index, offsetBy: prefix.count)
                    var remainder = String(line[afterPrefix...])
                    if remainder.hasPrefix(" ") { remainder.removeFirst() }
                    return String(line[..<index]) + remainder
                }
                return String(line[..<index]) + prefix + " " + String(line[index...])
            }.joined(separator: "\n")
            let result = nsText.replacingCharacters(in: linesRange, with: transformed)
            return TextEditingResult(
                text: result,
                selection: NSRange(location: linesRange.location, length: (transformed as NSString).length)
            )

        case .indent:
            let block = nsText.substring(with: linesRange)
            let transformed = block.components(separatedBy: "\n")
                .map { $0.isEmpty ? $0 : "    " + $0 }
                .joined(separator: "\n")
            let result = nsText.replacingCharacters(in: linesRange, with: transformed)
            return TextEditingResult(
                text: result,
                selection: NSRange(location: linesRange.location, length: (transformed as NSString).length)
            )

        case .outdent:
            let block = nsText.substring(with: linesRange)
            let transformed = block.components(separatedBy: "\n").map { line -> String in
                if line.hasPrefix("\t") { return String(line.dropFirst()) }
                let spaces = min(line.prefix(while: { $0 == " " }).count, 4)
                return String(line.dropFirst(spaces))
            }.joined(separator: "\n")
            let result = nsText.replacingCharacters(in: linesRange, with: transformed)
            return TextEditingResult(
                text: result,
                selection: NSRange(location: linesRange.location, length: (transformed as NSString).length)
            )

        case .joinWithNext:
            let block = nsText.substring(with: linesRange)
            guard block.contains("\n") else { return TextEditingResult(text: text, selection: safeSelection) }
            let transformed = block.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let result = nsText.replacingCharacters(in: linesRange, with: transformed)
            return TextEditingResult(text: result, selection: NSRange(location: linesRange.location, length: (transformed as NSString).length))

        case .removeEmptyLines:
            let targetRange = safeSelection.length > 0 ? linesRange : fullRange
            let block = nsText.substring(with: targetRange)
            let transformed = block.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .joined(separator: "\n")
            guard transformed != block else { return TextEditingResult(text: text, selection: safeSelection) }
            let result = nsText.replacingCharacters(in: targetRange, with: transformed)
            return TextEditingResult(
                text: result,
                selection: NSRange(location: targetRange.location, length: safeSelection.length > 0 ? (transformed as NSString).length : 0)
            )
        }
    }

    /// Adds `prefix` and/or `suffix` to every line in the selection (or the
    /// entire document when selection is empty) in a single linear pass.
    public static func addAffixes(
        to text: String,
        selection: NSRange,
        prefix: String,
        suffix: String,
        skipEmptyLines: Bool = true
    ) -> TextEditingResult {
        guard !prefix.isEmpty || !suffix.isEmpty else {
            return TextEditingResult(text: text, selection: selection)
        }
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let safeSelection = NSIntersectionRange(selection, fullRange)
        let targetRange: NSRange
        if safeSelection.length > 0 {
            targetRange = nsText.lineRange(for: safeSelection)
        } else {
            targetRange = fullRange
        }
        let block = nsText.substring(with: targetRange)
        let hadTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hadTrailingNewline, lines.last == "" {
            lines.removeLast()
        }
        let updatedLines = lines.map { line -> String in
            if skipEmptyLines && line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return line
            }
            return prefix + line + suffix
        }
        var transformed = updatedLines.joined(separator: "\n")
        if hadTrailingNewline { transformed.append("\n") }
        let result = nsText.replacingCharacters(in: targetRange, with: transformed)
        return TextEditingResult(
            text: result,
            selection: NSRange(
                location: targetRange.location,
                length: safeSelection.length > 0 ? (transformed as NSString).length : 0
            )
        )
    }

    private static func commentPrefix(for language: SyntaxLanguage) -> String {
        switch language {
        case .python, .shell, .yaml, .toml: "#"
        case .sql: "--"
        case .plainText, .markdown: "#"
        default: "//"
        }
    }
}

public enum ColumnEditingEngine {
    public static func apply(
        to text: String,
        startLine: Int,
        endLine: Int,
        column: Int,
        value: String,
        overwrite: Bool = false
    ) -> TextEditingResult {
        var lines = text.components(separatedBy: "\n")
        guard !lines.isEmpty else {
            return TextEditingResult(text: text, selection: NSRange(location: 0, length: 0))
        }
        let lower = max(1, min(startLine, endLine))
        let upper = min(lines.count, max(startLine, endLine))
        let targetColumn = max(1, column) - 1
        guard lower <= upper else {
            return TextEditingResult(text: text, selection: NSRange(location: 0, length: 0))
        }

        for lineNumber in lower...upper {
            var line = lines[lineNumber - 1]
            let characterCount = line.count
            if characterCount < targetColumn {
                line += String(repeating: " ", count: targetColumn - characterCount)
            }
            let index = line.index(line.startIndex, offsetBy: min(targetColumn, line.count))
            if overwrite, index < line.endIndex {
                let replaceEnd = line.index(index, offsetBy: min(value.count, line.distance(from: index, to: line.endIndex)))
                line.replaceSubrange(index..<replaceEnd, with: value)
            } else {
                line.insert(contentsOf: value, at: index)
            }
            lines[lineNumber - 1] = line
        }

        let result = lines.joined(separator: "\n")
        let prefix = lines.prefix(lower - 1).joined(separator: "\n")
        let location = (prefix as NSString).length + (lower > 1 ? 1 : 0) + targetColumn
        return TextEditingResult(
            text: result,
            selection: NSRange(location: min(location, (result as NSString).length), length: (value as NSString).length)
        )
    }
}

/// 独立于界面会话的临时文档恢复记录。
///
/// 字段使用稳定的字符串值，避免将来增加枚举成员时导致旧版恢复文件无法解码。
/// Raw enum values keep older sessions readable when presentation choices change.
struct WorkspaceSessionDocument: Codable, Equatable {
    let id: UUID
    let title: String
    let scratchContent: String?
    let path: String?
    let securityScopedBookmark: Data?
    let language: String?
    let encoding: String?
    let lineEnding: String?
    let bookmarks: Set<Int>?
    let groupID: UUID?
    let isPinned: Bool?
    /// nil means visible in tabs (legacy sessions).
    let isOpenInTabs: Bool?

    init(
        id: UUID,
        title: String,
        scratchContent: String?,
        path: String?,
        securityScopedBookmark: Data?,
        language: String?,
        encoding: String?,
        lineEnding: String?,
        bookmarks: Set<Int>?,
        groupID: UUID?,
        isPinned: Bool?,
        isOpenInTabs: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.scratchContent = scratchContent
        self.path = path
        self.securityScopedBookmark = securityScopedBookmark
        self.language = language
        self.encoding = encoding
        self.lineEnding = lineEnding
        self.bookmarks = bookmarks
        self.groupID = groupID
        self.isPinned = isPinned
        self.isOpenInTabs = isOpenInTabs
    }
}

public struct WorkspaceSessionGroup: Codable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let color: String?
    public var parentID: UUID?

    public init(id: UUID, name: String, color: String?, parentID: UUID? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.parentID = parentID
    }
}

struct WorkspaceSessionSnapshot: Codable, Equatable {
    let documents: [WorkspaceSessionDocument]
    let activeID: UUID?
    let groups: [WorkspaceSessionGroup]?
    let selectedGroupID: UUID?
}

/// Mirrors the legacy defaults session to an atomic file and a previous version.
/// Failed decoding never becomes an empty session; original bytes are retained.
final class WorkspaceSessionArchive: @unchecked Sendable {
    let directoryURL: URL
    private let defaults: UserDefaults
    private let key: String
    private let fileManager = FileManager.default
    private let lock = NSLock()
    private var lastSavedSnapshot: WorkspaceSessionSnapshot?
    private var lastSavedData: Data?
    private var lastHistoryDate: Date?
    private lazy var historyDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    init(directoryURL: URL, defaults: UserDefaults, key: String) {
        self.directoryURL = directoryURL
        self.defaults = defaults
        self.key = key
    }

    private var primaryURL: URL { directoryURL.appendingPathComponent("session.json") }
    private var backupURL: URL { directoryURL.appendingPathComponent("session.backup.json") }

    func load() throws -> WorkspaceSessionSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        lastSavedSnapshot = nil
        lastSavedData = nil
        lastHistoryDate = nil
        let candidates = [
            try readIfPresent(primaryURL), defaults.data(forKey: key),
            try readIfPresent(backupURL), defaults.data(forKey: key + ".backup")
        ].compactMap { $0 }
        for data in candidates {
            if let session = try? decode(data) {
                // Preserve the exact pre-migration session before the first write.
                let migrationURL = directoryURL.appendingPathComponent("session.before-migration.json")
                if !fileManager.fileExists(atPath: migrationURL.path) {
                    try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
                    try data.write(to: migrationURL, options: .atomic)
                }
                return session
            }
            try preserveUnreadable(data)
        }
        if !candidates.isEmpty { throw CocoaError(.coderReadCorrupt) }
        return nil
    }

    func save(_ session: WorkspaceSessionSnapshot) throws {
        lock.lock()
        defer { lock.unlock() }
        try validate(session)
        if lastSavedSnapshot == session, fileManager.fileExists(atPath: primaryURL.path) {
            return
        }
        let data = try JSONEncoder().encode(session)
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let previousData: Data?
        let previousSnapshot: WorkspaceSessionSnapshot?
        if let cachedData = lastSavedData, let cachedSnapshot = lastSavedSnapshot {
            previousData = cachedData
            previousSnapshot = cachedSnapshot
        } else {
            let diskData = try readIfPresent(primaryURL) ?? defaults.data(forKey: key)
            previousData = diskData
            previousSnapshot = diskData.flatMap { try? decode($0) }
        }

        if let previousData, previousData != data {
            if let previousSnapshot {
                try previousData.write(to: backupURL, options: .atomic)
                defaults.set(previousData, forKey: key + ".backup")
                try recordHistory(previousData, previous: previousSnapshot, next: session)
            } else {
                try preserveUnreadable(previousData)
            }
        }
        try data.write(to: primaryURL, options: .atomic)
        defaults.set(data, forKey: key)
        lastSavedSnapshot = session
        lastSavedData = data
    }

    var historyDirectoryURL: URL { directoryURL.appendingPathComponent("history", isDirectory: true) }
    static let historyLimit = 60
    static let historyInterval: TimeInterval = 10 * 60

    /// The single backup is overwritten by the next save, so a removed
    /// document or group would be unrecoverable seconds later. Keep a dated
    /// copy before every removal, plus a periodic one.
    private func recordHistory(
        _ data: Data,
        previous: WorkspaceSessionSnapshot,
        next: WorkspaceSessionSnapshot,
        now: Date = Date()
    ) throws {
        let removesDocuments = !Set(previous.documents.map(\.id)).isSubset(of: next.documents.map(\.id))
        let removesGroups = !Set((previous.groups ?? []).map(\.id)).isSubset(of: (next.groups ?? []).map(\.id))
        let isDue: Bool
        if let lastHistoryDate {
            isDue = now.timeIntervalSince(lastHistoryDate) >= Self.historyInterval
        } else {
            let existing = historyFiles()
            let latest = existing.last.flatMap {
                try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            }
            lastHistoryDate = latest
            isDue = latest.map { now.timeIntervalSince($0) >= Self.historyInterval } ?? true
        }
        guard removesDocuments || removesGroups || isDue else { return }
        try fileManager.createDirectory(at: historyDirectoryURL, withIntermediateDirectories: true)
        let name = "session-\(historyDateFormatter.string(from: now))\(removesDocuments || removesGroups ? "-before-removal" : "").json"
        try data.write(to: historyDirectoryURL.appendingPathComponent(name), options: .atomic)
        lastHistoryDate = now
        for stale in historyFiles().dropLast(Self.historyLimit) {
            try? fileManager.removeItem(at: stale)
        }
    }

    func historyFiles() -> [URL] {
        let files = (try? fileManager.contentsOfDirectory(
            at: historyDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("session-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func readIfPresent(_ url: URL) throws -> Data? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    private func validate(_ session: WorkspaceSessionSnapshot) throws {
        guard Set(session.documents.map(\.id)).count == session.documents.count,
              Set((session.groups ?? []).map(\.id)).count == (session.groups ?? []).count,
              session.documents.allSatisfy({ $0.path != nil || $0.scratchContent != nil })
        else { throw CocoaError(.coderReadCorrupt) }
    }

    private func decode(_ data: Data) throws -> WorkspaceSessionSnapshot {
        let session = try JSONDecoder().decode(WorkspaceSessionSnapshot.self, from: data)
        try validate(session)
        return session
    }

    private func preserveUnreadable(_ data: Data) throws {
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try data.write(
            to: directoryURL.appendingPathComponent("session.unreadable-\(UUID().uuidString).json"),
            options: .atomic
        )
    }
}

public struct ScratchRecoveryRecord: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let id: UUID
    public var title: String
    public var content: String
    public var language: String
    public var encoding: String
    public var lineEnding: String
    public var bookmarks: Set<Int>
    public var groupID: UUID?
    public var groupName: String?
    public var groupColor: String?
    public var groupAncestors: [WorkspaceSessionGroup]?
    public var isPinned: Bool
    public var updatedAt: Date

    public init(
        schemaVersion: Int = 1,
        id: UUID,
        title: String,
        content: String,
        language: String,
        encoding: String,
        lineEnding: String,
        bookmarks: Set<Int> = [],
        groupID: UUID? = nil,
        groupName: String? = nil,
        groupColor: String? = nil,
        groupAncestors: [WorkspaceSessionGroup]? = nil,
        isPinned: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.content = content
        self.language = language
        self.encoding = encoding
        self.lineEnding = lineEnding
        self.bookmarks = bookmarks
        self.groupID = groupID
        self.groupName = groupName
        self.groupColor = groupColor
        self.groupAncestors = groupAncestors
        self.isPinned = isPinned
        self.updatedAt = updatedAt
    }
}

/// 将每个临时文档单独原子写入磁盘，并保留上一个可读版本。
public final class ScratchRecoveryStore: @unchecked Sendable {
    public let directoryURL: URL

    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(directoryURL: URL, fileManager: FileManager = .default) {
        self.directoryURL = directoryURL
        self.fileManager = fileManager
        encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    public func save(_ record: ScratchRecoveryRecord) throws {
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let primaryURL = url(for: record.id)
        let backupURL = backupURL(for: record.id)
        let data = try encoder.encode(record)

        if fileManager.fileExists(atPath: primaryURL.path) {
            try? fileManager.removeItem(at: backupURL)
            try fileManager.copyItem(at: primaryURL, to: backupURL)
        }
        try data.write(to: primaryURL, options: [.atomic])
    }

    public func remove(id: UUID) {
        try? fileManager.removeItem(at: url(for: id))
        try? fileManager.removeItem(at: backupURL(for: id))
    }

    public func loadAll() -> [ScratchRecoveryRecord] {
        guard let files = try? fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let identifiers = Set(files.compactMap { file -> UUID? in
            let name = file.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: ".recovery", with: "")
                .replacingOccurrences(of: ".backup", with: "")
            return UUID(uuidString: name)
        })

        return identifiers.compactMap(load(id:)).sorted { $0.updatedAt < $1.updatedAt }
    }

    private func load(id: UUID) -> ScratchRecoveryRecord? {
        for candidate in [url(for: id), backupURL(for: id)] {
            guard let data = try? Data(contentsOf: candidate),
                  let record = try? decoder.decode(ScratchRecoveryRecord.self, from: data)
            else { continue }
            return record
        }
        return nil
    }

    private func url(for id: UUID) -> URL {
        directoryURL.appendingPathComponent("\(id.uuidString).recovery.json")
    }

    private func backupURL(for id: UUID) -> URL {
        directoryURL.appendingPathComponent("\(id.uuidString).backup.json")
    }
}

public struct ReleaseNoteSection: Equatable, Sendable {
    public let title: String
    public let items: [String]

    public init(title: String, items: [String]) {
        self.title = title
        self.items = items
    }
}

public struct ReleaseNoteVersion: Identifiable, Equatable, Sendable {
    public var id: String { "\(version)-\(date)" }
    public let version: String
    public let date: String
    public let sections: [ReleaseNoteSection]

    public init(version: String, date: String, sections: [ReleaseNoteSection]) {
        self.version = version
        self.date = date
        self.sections = sections
    }
}

/// 把随应用发布的 CHANGELOG Markdown 转换成稳定的结构化数据，
/// 由原生界面负责排版，避免系统 Markdown 富文本丢失段落层级。
public enum ReleaseNotesParser {
    public static func parse(_ markdown: String) -> [ReleaseNoteVersion] {
        struct SectionBuilder {
            var title: String
            var items: [String]
        }
        struct VersionBuilder {
            var version: String
            var date: String
            var sections: [SectionBuilder]
        }

        var releases: [ReleaseNoteVersion] = []
        var current: VersionBuilder?

        func finishCurrent() {
            guard let current else { return }
            let sections = current.sections
                .filter { !$0.items.isEmpty }
                .map { ReleaseNoteSection(title: $0.title, items: $0.items) }
            guard !sections.isEmpty else { return }
            releases.append(ReleaseNoteVersion(
                version: current.version,
                date: current.date,
                sections: sections
            ))
        }

        for rawLine in markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if let header = versionHeader(line) {
                finishCurrent()
                current = VersionBuilder(version: header.version, date: header.date, sections: [])
            } else if line.hasPrefix("### "), current != nil {
                current?.sections.append(SectionBuilder(
                    title: String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces),
                    items: []
                ))
            } else if line.hasPrefix("- "), var version = current {
                if version.sections.isEmpty {
                    version.sections.append(SectionBuilder(title: "其他改进", items: []))
                }
                let item = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !item.isEmpty {
                    version.sections[version.sections.count - 1].items.append(item)
                }
                current = version
            }
        }
        finishCurrent()
        return releases
    }

    private static func versionHeader(_ line: String) -> (version: String, date: String)? {
        guard line.hasPrefix("## "), !line.hasPrefix("### ") else { return nil }
        let header = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        let pairs: [(Character, Character)] = [("（", "）"), ("(", ")")]

        for (opening, closing) in pairs {
            guard header.last == closing,
                  let openingIndex = header.lastIndex(of: opening)
            else { continue }
            let version = String(header[..<openingIndex]).trimmingCharacters(in: .whitespaces)
            let dateStart = header.index(after: openingIndex)
            let dateEnd = header.index(before: header.endIndex)
            let date = String(header[dateStart..<dateEnd]).trimmingCharacters(in: .whitespaces)
            guard version.first?.isNumber == true, !date.isEmpty else { return nil }
            return (version, date)
        }
        return nil
    }
}

// MARK: - Large-file policy (Notepad++ Performance page)

/// Mirrors Notepad++'s large-file shedding: above a size threshold, turn off
/// wrap / lexical colouring / brace matching so the editor stays interactive.
public enum LargeFilePolicy: Sendable {
    /// Same order of magnitude as Notepad++ `NPP_STYLING_FILESIZE_LIMIT_DEFAULT`.
    public static let hugeByteThreshold = 200 * 1024 * 1024
    /// Soft threshold where TextKit work is deferred (colouring, folds, braces).
    public static let largeUTF16Threshold = 300_000
    /// Virtual Select All kicks in well below the large-file tier.
    public static let virtualSelectAllUTF16Threshold = 4_096
    public static let jsonHighlightUTF16Limit = 2_000_000
    /// Programmatic edits touching at least this much text bypass
    /// `UITextView.replace(_:withText:)`, whose smart-punctuation pass is
    /// proportional to the surrounding text and freezes the UI on large buffers.
    public static let largeReplacementUTF16Threshold = 200_000

    public enum Tier: String, Sendable {
        case normal
        case large
        case huge
    }

    public static func tier(byteCount: Int, utf16Length: Int) -> Tier {
        if byteCount >= hugeByteThreshold || utf16Length >= hugeByteThreshold / 2 {
            return .huge
        }
        if utf16Length >= largeUTF16Threshold {
            return .large
        }
        return .normal
    }

    public static func disablesWordWrap(_ tier: Tier) -> Bool {
        tier == .huge
    }

    public static func disablesSyntaxHighlight(_ tier: Tier, language: SyntaxLanguage) -> Bool {
        switch tier {
        case .normal:
            return false
        case .large:
            // JSON, Markdown and SQL use O(viewport) single-pass lexers
            // capped at 64 KB per pass, so large files stay interactive.
            if language == .json || language == .markdown || language == .sql {
                return false
            }
            return true
        case .huge:
            return true
        }
    }

    public static func disablesBracketMatch(_ tier: Tier) -> Bool {
        tier == .huge
    }

    public static func disablesJSONFolding(_ tier: Tier) -> Bool {
        tier == .huge
    }

    public static func allowsJSONHighlight(utf16Length: Int) -> Bool {
        utf16Length <= jsonHighlightUTF16Limit
    }
}

// MARK: - Function List

public struct FunctionListSymbol: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let detail: String
    public let line: Int
    public let utf16Location: Int

    public init(name: String, detail: String, line: Int, utf16Location: Int) {
        self.name = name
        self.detail = detail
        self.line = line
        self.utf16Location = utf16Location
        self.id = "\(line):\(utf16Location):\(name)"
    }
}

public enum FunctionListEngine: Sendable {
    private static let compiledPatterns: [SyntaxLanguage: [NSRegularExpression]] = {
        var result: [SyntaxLanguage: [NSRegularExpression]] = [:]
        for language in SyntaxLanguage.allCases {
            let list = patterns(for: language).compactMap {
                try? NSRegularExpression(pattern: $0, options: [.anchorsMatchLines])
            }
            if !list.isEmpty { result[language] = list }
        }
        return result
    }()

    public static func symbols(in text: String, language: SyntaxLanguage) -> [FunctionListSymbol] {
        guard !text.isEmpty else { return [] }
        switch language {
        case .markdown:
            return markdownHeadings(in: text)
        case .json:
            return jsonTopLevelSymbols(in: text)
        case .sql:
            return sqlSymbols(in: text)
        default:
            break
        }
        guard let regexes = compiledPatterns[language], !regexes.isEmpty else { return [] }

        let nsText = text as NSString
        let full = NSRange(location: 0, length: nsText.length)
        let lineIndex = LineStartIndex(text: text)
        var found: [FunctionListSymbol] = []
        var seen = Set<String>()

        for regex in regexes {
            regex.enumerateMatches(in: text, options: [], range: full) { match, _, _ in
                guard let match, match.numberOfRanges >= 2 else { return }
                let nameRange = match.range(at: 1)
                guard nameRange.location != NSNotFound, nameRange.length > 0 else { return }
                let name = nsText.substring(with: nameRange)
                let key = "\(match.range.location):\(name)"
                guard seen.insert(key).inserted else { return }
                let line = lineIndex.lineNumber(atUTF16Offset: match.range.location)
                let detail = nsText.substring(with: match.range)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                found.append(
                    FunctionListSymbol(
                        name: name,
                        detail: String(detail.prefix(120)),
                        line: line,
                        utf16Location: match.range.location
                    )
                )
            }
        }

        return found.sorted {
            if $0.line != $1.line { return $0.line < $1.line }
            return $0.utf16Location < $1.utf16Location
        }
    }

    private static func patterns(for language: SyntaxLanguage) -> [String] {
        switch language {
        case .swift:
            return [
                #"^\s*(?:(?:public|private|internal|open|fileprivate|static|class|mutating|nonmutating|override|final|async)\s+)*func\s+([A-Za-z_][\w]*)\s*(?:<[^>]*>)?\s*\("#,
                #"^\s*(?:(?:public|private|internal|open|fileprivate)\s+)?(?:final\s+)?(?:class|struct|enum|actor|protocol)\s+([A-Za-z_][\w]*)"#
            ]
        case .python:
            return [
                #"^\s*(?:async\s+)?def\s+([A-Za-z_][\w]*)\s*\("#,
                #"^\s*class\s+([A-Za-z_][\w]*)\s*(?:[:(])"#
            ]
        case .javascript, .typescript:
            return [
                #"^\s*(?:export\s+)?(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)\s*\("#,
                #"^\s*(?:export\s+)?(?:default\s+)?(?:abstract\s+)?(?:class)\s+([A-Za-z_$][\w$]*)"#,
                #"^\s*(?:export\s+)?(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>"#
            ]
        case .c, .cpp, .objectiveC:
            return [
                #"^\s*(?:[-+]?\s*\([^)]+\)\s*)?([A-Za-z_][\w]*)\s*\([^;]*\)\s*(?:const)?\s*\{?\s*$"#,
                #"^\s*(?:class|struct|enum|@interface|@implementation)\s+([A-Za-z_][\w]*)"#
            ]
        case .shell:
            return [#"^\s*(?:function\s+)?([A-Za-z_][\w]*)\s*\(\s*\)\s*\{"#]
        case .sql:
            return [#"^\s*CREATE\s+(?:OR\s+REPLACE\s+)?(?:FUNCTION|PROCEDURE)\s+([A-Za-z_][\w]*)"#]
        default:
            return []
        }
    }

    /// Single-pass Markdown heading outline that skips fenced code blocks.
    private static func markdownHeadings(in text: String, maxSymbols: Int = 600) -> [FunctionListSymbol] {
        var result: [FunctionListSymbol] = []
        result.reserveCapacity(64)
        var inFence = false
        var fenceChar: UInt8 = 0
        var lineNumber = 1
        var lineStartUTF16 = 0

        text.withUTF8Copy { bytes in
            let n = bytes.count
            var i = 0
            while i < n && result.count < maxSymbols {
                let start = i
                var utf16Len = 0
                while i < n && bytes[i] != 0x0A {
                    let b = bytes[i]
                    if b & 0xC0 != 0x80 { utf16Len += b >= 0xF0 ? 2 : 1 }
                    i += 1
                }
                let lineEnd = (i > start && bytes[i - 1] == 0x0D) ? i - 1 : i
                // Skip leading spaces
                var p = start
                while p < lineEnd && (bytes[p] == 0x20 || bytes[p] == 0x09) { p += 1 }
                if p + 2 < lineEnd && ((bytes[p] == 0x60 && bytes[p + 1] == 0x60 && bytes[p + 2] == 0x60)
                    || (bytes[p] == 0x7E && bytes[p + 1] == 0x7E && bytes[p + 2] == 0x7E)) {
                    let ch = bytes[p]
                    if !inFence { inFence = true; fenceChar = ch }
                    else if ch == fenceChar { inFence = false }
                } else if !inFence, p < lineEnd, bytes[p] == 0x23 {
                    var level = 0
                    var q = p
                    while q < lineEnd && bytes[q] == 0x23 && level < 6 {
                        level += 1
                        q += 1
                    }
                    if level > 0 && q < lineEnd && (bytes[q] == 0x20 || bytes[q] == 0x09) {
                        while q < lineEnd && (bytes[q] == 0x20 || bytes[q] == 0x09) { q += 1 }
                        var titleEnd = lineEnd
                        while titleEnd > q && (bytes[titleEnd - 1] == 0x20 || bytes[titleEnd - 1] == 0x23) {
                            titleEnd -= 1
                        }
                        if titleEnd > q, let title = String(bytes: bytes[q..<titleEnd], encoding: .utf8) {
                            let prefix = String(repeating: "#", count: level)
                            result.append(FunctionListSymbol(
                                name: title,
                                detail: "\(prefix) \(title)",
                                line: lineNumber,
                                utf16Location: lineStartUTF16
                            ))
                        }
                    }
                }
                lineStartUTF16 += utf16Len
                if i < n && bytes[i] == 0x0A {
                    lineStartUTF16 += 1
                    i += 1
                }
                lineNumber += 1
            }
        }
        return result
    }

    /// Single-pass UTF-8 scanner extracting top-level JSON object keys (capped
    /// at `maxSymbols` so multi-megabyte payloads outline in milliseconds).
    private static func jsonTopLevelSymbols(in text: String, maxSymbols: Int = 500) -> [FunctionListSymbol] {
        var result: [FunctionListSymbol] = []
        result.reserveCapacity(64)
        text.withUTF8Copy { bytes in
            let n = bytes.count
            var i = 0
            var depth = 0
            var line = 1
            var utf16 = 0
            var expectingKeyAtDepth1 = false

            @inline(__always) func advance(_ b: UInt8) {
                if b == 0x0A { line += 1 }
                if b & 0xC0 != 0x80 { utf16 += b >= 0xF0 ? 2 : 1 }
            }

            while i < n && result.count < maxSymbols {
                let b = bytes[i]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                    advance(b); i += 1; continue
                }
                // JSONC comments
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
                    let strStartUTF16 = utf16
                    let strLine = line
                    advance(b); i += 1
                    var escaped = false
                    while i < n {
                        let c = bytes[i]
                        advance(c); i += 1
                        if escaped { escaped = false }
                        else if c == 0x5C { escaped = true }
                        else if c == 0x22 { break }
                    }
                    if depth == 1 && expectingKeyAtDepth1 {
                        let keyEndByte = max(strStartByte, i - 1)
                        // Confirm next non-whitespace byte is ':'
                        var probe = i
                        while probe < n && (bytes[probe] == 0x20 || bytes[probe] == 0x09 || bytes[probe] == 0x0A || bytes[probe] == 0x0D) {
                            probe += 1
                        }
                        if probe < n && bytes[probe] == 0x3A {
                            if let key = String(bytes: bytes[strStartByte..<keyEndByte], encoding: .utf8) {
                                result.append(FunctionListSymbol(
                                    name: key,
                                    detail: "\"\(key)\":",
                                    line: strLine,
                                    utf16Location: strStartUTF16
                                ))
                            }
                            expectingKeyAtDepth1 = false
                        }
                    }
                    continue
                }
                if b == 0x7B { // '{'
                    depth += 1
                    if depth == 1 { expectingKeyAtDepth1 = true }
                } else if b == 0x5B { // '['
                    depth += 1
                } else if b == 0x7D || b == 0x5D { // '}' or ']'
                    depth = max(0, depth - 1)
                    if depth == 0 { expectingKeyAtDepth1 = false }
                } else if b == 0x2C && depth == 1 { // ','
                    expectingKeyAtDepth1 = true
                }
                advance(b); i += 1
            }
        }
        return result
    }

    /// Single-pass SQL DDL outline extracting tables, views, indexes, triggers,
    /// functions, procedures and ALTER TABLE statements (zero regex backtracking).
    private static func sqlSymbols(in text: String, maxSymbols: Int = 600) -> [FunctionListSymbol] {
        var result: [FunctionListSymbol] = []
        result.reserveCapacity(64)
        var lineNumber = 1
        var lineStartUTF16 = 0
        var inBlockComment = false

        text.withUTF8Copy { bytes in
            let n = bytes.count
            var i = 0
            while i < n && result.count < maxSymbols {
                let start = i
                var utf16Len = 0
                while i < n && bytes[i] != 0x0A {
                    let b = bytes[i]
                    if b & 0xC0 != 0x80 { utf16Len += b >= 0xF0 ? 2 : 1 }
                    i += 1
                }
                let lineEnd = (i > start && bytes[i - 1] == 0x0D) ? i - 1 : i

                if let lineStr = String(bytes: bytes[start..<lineEnd], encoding: .utf8) {
                    var trimmed = lineStr.trimmingCharacters(in: .whitespaces)
                    if inBlockComment {
                        if let closeRange = trimmed.range(of: "*/") {
                            inBlockComment = false
                            trimmed = String(trimmed[closeRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                        } else {
                            trimmed = ""
                        }
                    }
                    if trimmed.hasPrefix("/*") {
                        if let closeRange = trimmed.range(of: "*/") {
                            trimmed = String(trimmed[closeRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                        } else {
                            inBlockComment = true
                            trimmed = ""
                        }
                    }
                    if !trimmed.isEmpty && !trimmed.hasPrefix("--") && !trimmed.hasPrefix("#") {
                        let words = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "(" || $0 == ";" })
                        if words.count >= 3 {
                            let w0 = words[0].uppercased()
                            if w0 == "CREATE" || w0 == "ALTER" {
                                var idx = 1
                                // Skip OR REPLACE / TEMPORARY / TEMP / UNIQUE / MATERIALIZED / DEFINER=...
                                while idx < words.count {
                                    let wu = words[idx].uppercased()
                                    if wu == "OR" || wu == "REPLACE" || wu == "TEMPORARY" || wu == "TEMP"
                                        || wu == "UNIQUE" || wu == "MATERIALIZED" || wu == "GLOBAL"
                                        || wu == "LOCAL" || wu.hasPrefix("DEFINER=") {
                                        idx += 1
                                    } else {
                                        break
                                    }
                                }
                                if idx < words.count {
                                    let kind = words[idx].uppercased()
                                    if ["TABLE", "VIEW", "INDEX", "FUNCTION", "PROCEDURE", "TRIGGER", "DATABASE", "SCHEMA"].contains(kind) {
                                        var nameIdx = idx + 1
                                        // Skip IF NOT EXISTS / IF EXISTS / CONCURRENTLY
                                        while nameIdx < words.count {
                                            let wu = words[nameIdx].uppercased()
                                            if wu == "IF" || wu == "NOT" || wu == "EXISTS" || wu == "CONCURRENTLY" {
                                                nameIdx += 1
                                            } else {
                                                break
                                            }
                                        }
                                        if nameIdx < words.count {
                                            let rawName = String(words[nameIdx])
                                            let cleanName = rawName.trimmingCharacters(in: CharacterSet(charactersIn: "`\"[]"))
                                            if !cleanName.isEmpty {
                                                result.append(FunctionListSymbol(
                                                    name: cleanName,
                                                    detail: "\(w0) \(kind) \(cleanName)",
                                                    line: lineNumber,
                                                    utf16Location: lineStartUTF16
                                                ))
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                lineStartUTF16 += utf16Len
                if i < n && bytes[i] == 0x0A {
                    lineStartUTF16 += 1
                    i += 1
                }
                lineNumber += 1
            }
        }
        return result
    }
}

private extension String {
    func withUTF8Copy<R>(_ body: (UnsafeBufferPointer<UInt8>) -> R) -> R {
        var copy = self
        copy.makeContiguousUTF8()
        return copy.utf8.withContiguousStorageIfAvailable(body) ?? Array(utf8).withUnsafeBufferPointer(body)
    }
}

// MARK: - Bookmark & Matching-Line Batch Operations

public enum BookmarkLineOperations: Sendable {
    /// Extracts all 1-based bookmarked lines in document order in O(N) time.
    public static func extractBookmarkedLines(from text: String, bookmarks: Set<Int>) -> (text: String, lineCount: Int) {
        guard !bookmarks.isEmpty else { return ("", 0) }
        let lines = text.components(separatedBy: "\n")
        var extracted: [String] = []
        extracted.reserveCapacity(min(bookmarks.count, lines.count))
        for (idx, line) in lines.enumerated() where bookmarks.contains(idx + 1) {
            extracted.append(line)
        }
        return (extracted.joined(separator: "\n"), extracted.count)
    }

    /// Removes all bookmarked lines (or keeps only bookmarked lines when `keepOnlyBookmarked == true`).
    public static func filterLines(
        in text: String,
        bookmarks: Set<Int>,
        keepOnlyBookmarked: Bool
    ) -> (text: String, removedCount: Int) {
        let lines = text.components(separatedBy: "\n")
        var kept: [String] = []
        kept.reserveCapacity(lines.count)
        var removed = 0
        for (idx, line) in lines.enumerated() {
            let isMarked = bookmarks.contains(idx + 1)
            let shouldKeep = keepOnlyBookmarked ? isMarked : !isMarked
            if shouldKeep {
                kept.append(line)
            } else {
                removed += 1
            }
        }
        return (kept.joined(separator: "\n"), removed)
    }

    /// Inverts 1-based bookmarks across `1...lineCount`.
    public static func invertBookmarks(lineCount: Int, bookmarks: Set<Int>) -> Set<Int> {
        guard lineCount > 0 else { return [] }
        var inverted = Set<Int>()
        inverted.reserveCapacity(max(0, lineCount - bookmarks.count))
        for line in 1...lineCount where !bookmarks.contains(line) {
            inverted.insert(line)
        }
        return inverted
    }

    /// Maps search match UTF-16 ranges to deduplicated 1-based line numbers using `LineStartIndex`.
    public static func lineNumbers(for matchRanges: [NSRange], in text: String) -> Set<Int> {
        guard !matchRanges.isEmpty else { return [] }
        let index = LineStartIndex(text: text)
        var lines = Set<Int>()
        lines.reserveCapacity(min(matchRanges.count, index.lineCount))
        for range in matchRanges {
            lines.insert(index.lineNumber(atUTF16Offset: range.location))
        }
        return lines
    }

    /// Extracts every unique line containing at least one search match, in document order.
    public static func extractMatchingLines(from text: String, matchRanges: [NSRange]) -> (text: String, lineCount: Int) {
        guard !matchRanges.isEmpty else { return ("", 0) }
        let index = LineStartIndex(text: text)
        var orderedLines: [Int] = []
        orderedLines.reserveCapacity(min(matchRanges.count, index.lineCount))
        var seen = Set<Int>()
        for range in matchRanges {
            let line = index.lineNumber(atUTF16Offset: range.location)
            if seen.insert(line).inserted {
                orderedLines.append(line)
            }
        }
        orderedLines.sort()
        let nsText = text as NSString
        var output: [String] = []
        output.reserveCapacity(orderedLines.count)
        for line in orderedLines {
            let r = index.fullLineRange(atZeroBasedLine: line - 1)
            var slice = nsText.substring(with: r)
            if slice.hasSuffix("\n") { slice.removeLast() }
            if slice.hasSuffix("\r") { slice.removeLast() }
            output.append(slice)
        }
        return (output.joined(separator: "\n"), output.count)
    }
}
