import Foundation

public struct SQLValidationIssue: Equatable, Sendable {
    public let message: String
    public let line: Int
    public let column: Int
    public let utf16Location: Int

    public init(message: String, line: Int, column: Int, utf16Location: Int) {
        self.message = message
        self.line = line
        self.column = column
        self.utf16Location = utf16Location
    }
}

public enum SQLKeywords {
    /// Core SQL keywords (DDL / DML / DCL / TCL / clauses / logical operators).
    public static let keywords: Set<String> = [
        "ADD", "ALL", "ALTER", "AND", "ANY", "AS", "ASC", "AUTO_INCREMENT",
        "BEGIN", "BETWEEN", "BY", "CASCADE", "CASE", "CHECK", "COLLATE",
        "COLUMN", "COMMENT", "COMMIT", "CONFLICT", "CONSTRAINT", "CREATE",
        "CROSS", "CURRENT", "DATABASE", "DEFAULT", "DEFERRED", "DELETE",
        "DESC", "DISTINCT", "DO", "DROP", "DUPLICATE", "ELSE", "ELSIF",
        "END", "ENGINE", "ESCAPE", "EXCEPT", "EXCLUDE", "EXEC", "EXECUTE",
        "EXISTS", "EXPLAIN", "FALSE", "FETCH", "FILTER", "FIRST", "FOLLOWING",
        "FOR", "FOREIGN", "FROM", "FULL", "FUNCTION", "GENERATED", "GLOBAL",
        "GRANT", "GROUP", "GROUPS", "HAVING", "IF", "IGNORE", "ILIKE", "IN",
        "INDEX", "INNER", "INSERT", "INTERSECT", "INTO", "IS", "ISNULL",
        "JOIN", "KEY", "LAST", "LATERAL", "LEFT", "LIKE", "LIMIT", "LOCAL",
        "LOCK", "MATERIALIZED", "MERGE", "NATURAL", "NEXT", "NO", "NOT",
        "NOTNULL", "NULL", "NULLS", "OF", "OFFSET", "ON", "ONLY", "OR",
        "ORDER", "OTHERS", "OUTER", "OVER", "PARTITION", "PLAN", "PRAGMA",
        "PRECEDING", "PRIMARY", "PROCEDURE", "PUBLIC", "RANGE", "RECURSIVE",
        "REFERENCES", "REGEXP", "REINDEX", "RELEASE", "RENAME", "REPLACE",
        "RESTRICT", "RETURNING", "REVOKE", "RIGHT", "RLIKE", "ROLLBACK",
        "ROW", "ROWS", "SAVEPOINT", "SCHEMA", "SELECT", "SET", "SHOW",
        "SOME", "START", "TABLE", "TEMP", "TEMPORARY", "THEN", "TO", "TOP",
        "TRANSACTION", "TRIGGER", "TRUE", "TRUNCATE", "UNBOUNDED", "UNION",
        "UNIQUE", "UNSIGNED", "UPDATE", "USE", "USING", "VACUUM", "VALUES",
        "VIEW", "WHEN", "WHERE", "WINDOW", "WITH", "WITHOUT"
    ]

    /// Common SQL built-in functions and data types for distinct visual coloring.
    public static let functionsAndTypes: Set<String> = [
        // Aggregate / window / scalar functions
        "ABS", "AVG", "CAST", "CEIL", "CEILING", "CHAR_LENGTH", "COALESCE",
        "CONCAT", "CONCAT_WS", "CONVERT", "COUNT", "CUME_DIST", "CURDATE",
        "CURRENT_DATE", "CURRENT_TIME", "CURRENT_TIMESTAMP", "CURRENT_USER",
        "CURTIME", "DATE", "DATE_ADD", "DATE_FORMAT", "DATE_SUB", "DATE_TRUNC",
        "DATEDIFF", "DAY", "DENSE_RANK", "EXTRACT", "FIRST_VALUE", "FLOOR",
        "FORMAT", "GREATEST", "GROUP_CONCAT", "IFNULL", "INSTR", "JSON_ARRAY",
        "JSON_EXTRACT", "JSON_OBJECT", "JSON_VALUE", "LAG", "LAST_VALUE",
        "LCASE", "LEAD", "LEAST", "LENGTH", "LOCATE", "LOWER", "LPAD", "LTRIM",
        "MAX", "MD5", "MIN", "MOD", "MONTH", "NOW", "NTH_VALUE", "NTILE",
        "NULLIF", "NVL", "OCTET_LENGTH", "PERCENT_RANK", "POSITION", "POWER",
        "RAND", "RANDOM", "RANK", "REGEXP_MATCH", "REGEXP_REPLACE", "REPEAT",
        "REVERSE", "ROUND", "ROW_NUMBER", "RPAD", "RTRIM", "SHA1", "SHA2",
        "SIGN", "SPLIT_PART", "SQRT", "STDDEV", "STR_TO_DATE", "STRING_AGG",
        "SUBSTR", "SUBSTRING", "SUM", "SYSDATE", "TIME", "TIMESTAMPDIFF",
        "TO_CHAR", "TO_DATE", "TO_NUMBER", "TRIM", "TRUNC", "TYPEOF", "UCASE",
        "UNIX_TIMESTAMP", "UPPER", "UUID", "VARIANCE", "YEAR",
        // Common SQL column types
        "ARRAY", "BIGINT", "BINARY", "BIT", "BLOB", "BOOL", "BOOLEAN",
        "BYTEA", "CHAR", "CHARACTER", "CLOB", "DATETIME", "DEC", "DECIMAL",
        "DOUBLE", "ENUM", "FLOAT", "INT", "INT2", "INT4", "INT8", "INTEGER",
        "INTERVAL", "JSON", "JSONB", "LONGBLOB", "LONGTEXT", "MEDIUMBLOB",
        "MEDIUMINT", "MEDIUMTEXT", "MONEY", "NCHAR", "NUMERIC", "NVARCHAR",
        "REAL", "SERIAL", "BIGSERIAL", "SMALLINT", "SMALLSERIAL", "TEXT",
        "TIMESTAMP", "TIMESTAMPTZ", "TINYBLOB", "TINYINT", "TINYTEXT",
        "VARBINARY", "VARCHAR", "XML"
    ]
}

/// Linear-time, zero-regex SQL formatter, minifier, keyword case transformer,
/// and structural validator designed to stay fast on multi-megabyte SQL scripts.
public enum SQLFormatter: Sendable {
    private enum TokenKind {
        case word(upper: String)
        case string
        case quotedIdentifier
        case number
        case lineComment
        case blockComment
        case openParen
        case closeParen
        case comma
        case semicolon
        case symbol
    }

    private struct Token {
        let kind: TokenKind
        let text: String
    }

    /// Formats SQL with readable clause line breaks, indentation for nested
    /// parentheses/subqueries, and optional keyword uppercasing while leaving
    /// strings, quoted identifiers, and comments untouched.
    public static func format(
        _ source: String,
        indentWidth: Int = 2,
        uppercaseKeywords: Bool = true
    ) -> String {
        let tokens = tokenize(source)
        guard !tokens.isEmpty else { return source }

        let unit = String(repeating: " ", count: max(1, min(indentWidth, 8)))
        var out = String()
        out.reserveCapacity(source.count + min(source.count / 4, 32_768))

        var parenDepth = 0
        var selectClauseActive = false
        var previousKind: TokenKind?
        var atLineStart = true
        var i = 0
        let n = tokens.count

        func appendNewline(extraIndent: Int = 0) {
            while out.last == " " || out.last == "\t" { out.removeLast() }
            if !out.isEmpty { out.append("\n") }
            let level = max(0, parenDepth + extraIndent)
            for _ in 0..<level { out.append(unit) }
            atLineStart = true
        }

        func appendSpaceIfNeeded() {
            guard !atLineStart, let last = out.last, last != " ", last != "\n", last != "(" else { return }
            out.append(" ")
        }

        func formattedWord(_ token: Token, upper: String) -> String {
            guard uppercaseKeywords else { return token.text }
            if SQLKeywords.keywords.contains(upper) || SQLKeywords.functionsAndTypes.contains(upper) {
                return upper
            }
            return token.text
        }

        // Major clause starters that begin on a fresh line.
        let lineBreakClauses: Set<String> = [
            "SELECT", "FROM", "WHERE", "HAVING", "LIMIT", "OFFSET", "VALUES",
            "SET", "UNION", "INTERSECT", "EXCEPT", "RETURNING", "INTO",
            "UPDATE", "DELETE", "INSERT", "CREATE", "ALTER", "DROP", "WITH"
        ]
        let indentedClauseWords: Set<String> = ["AND", "OR", "ON", "WHEN", "ELSE"]
        let joinLeadWords: Set<String> = ["INNER", "LEFT", "RIGHT", "FULL", "CROSS", "NATURAL", "JOIN"]

        while i < n {
            let tok = tokens[i]
            switch tok.kind {
            case .lineComment:
                if !atLineStart { out.append(" ") }
                out.append(tok.text)
                appendNewline()
                previousKind = tok.kind
                i += 1

            case .blockComment:
                appendSpaceIfNeeded()
                out.append(tok.text)
                atLineStart = false
                previousKind = tok.kind
                i += 1

            case .semicolon:
                while out.last == " " { out.removeLast() }
                out.append(";")
                selectClauseActive = false
                parenDepth = 0
                if i + 1 < n {
                    out.append("\n\n")
                    atLineStart = true
                }
                previousKind = tok.kind
                i += 1

            case .comma:
                while out.last == " " { out.removeLast() }
                out.append(",")
                if selectClauseActive && parenDepth == 0 {
                    appendNewline(extraIndent: 1)
                } else if parenDepth > 0, case .closeParen? = previousKind {
                    appendNewline()
                } else {
                    out.append(" ")
                    atLineStart = false
                }
                previousKind = tok.kind
                i += 1

            case .openParen:
                // Attach `(` directly after function names (e.g. COUNT(*)), space after keywords like IN / AS / VALUES
                if case .word(let prevUpper)? = previousKind {
                    if SQLKeywords.keywords.contains(prevUpper) && !SQLKeywords.functionsAndTypes.contains(prevUpper) {
                        appendSpaceIfNeeded()
                    }
                } else if previousKind != nil, case .openParen? = previousKind {
                    // no space after `(`
                }
                out.append("(")
                atLineStart = false
                parenDepth += 1
                // If subquery `(SELECT ...)` starts inside parens, drop onto indented line
                if i + 1 < n, case .word(let nextUpper) = tokens[i + 1].kind, nextUpper == "SELECT" || nextUpper == "WITH" {
                    appendNewline()
                }
                previousKind = tok.kind
                i += 1

            case .closeParen:
                parenDepth = max(0, parenDepth - 1)
                while out.last == " " { out.removeLast() }
                if out.last == "\n" {
                    for _ in 0..<parenDepth { out.append(unit) }
                }
                out.append(")")
                atLineStart = false
                previousKind = tok.kind
                i += 1

            case .word(let upper):
                // Multi-word clauses: GROUP BY, ORDER BY, PARTITION BY
                if (upper == "GROUP" || upper == "ORDER" || upper == "PARTITION"),
                   i + 1 < n, case .word(let nextUpper) = tokens[i + 1].kind, nextUpper == "BY" {
                    selectClauseActive = false
                    if !atLineStart { appendNewline() }
                    out.append(uppercaseKeywords ? "\(upper) BY" : "\(tok.text) \(tokens[i + 1].text)")
                    atLineStart = false
                    previousKind = .word(upper: "BY")
                    i += 2
                    continue
                }

                // Multi-word JOIN clauses: LEFT [OUTER] JOIN, INNER JOIN, etc.
                if joinLeadWords.contains(upper) {
                    var look = i
                    var sawJoin = (upper == "JOIN")
                    var parts: [String] = [formattedWord(tok, upper: upper)]
                    while !sawJoin && look + 1 < n {
                        if case .word(let nu) = tokens[look + 1].kind,
                           (nu == "OUTER" || nu == "JOIN") {
                            look += 1
                            parts.append(formattedWord(tokens[look], upper: nu))
                            if nu == "JOIN" { sawJoin = true }
                        } else {
                            break
                        }
                    }
                    if sawJoin {
                        selectClauseActive = false
                        if !atLineStart { appendNewline() }
                        out.append(parts.joined(separator: " "))
                        atLineStart = false
                        previousKind = .word(upper: "JOIN")
                        i = look + 1
                        continue
                    }
                }

                // UNION ALL
                if upper == "UNION", i + 1 < n, case .word(let nu) = tokens[i + 1].kind, nu == "ALL" {
                    selectClauseActive = false
                    if !atLineStart { appendNewline() }
                    out.append(uppercaseKeywords ? "UNION ALL" : "\(tok.text) \(tokens[i + 1].text)")
                    appendNewline()
                    previousKind = .word(upper: "ALL")
                    i += 2
                    continue
                }

                // INSERT INTO / DELETE FROM stay on one clause header
                if (upper == "INSERT" && i + 1 < n && isWord(tokens[i + 1], "INTO"))
                    || (upper == "DELETE" && i + 1 < n && isWord(tokens[i + 1], "FROM")) {
                    selectClauseActive = false
                    if !atLineStart { appendNewline() }
                    out.append(formattedWord(tok, upper: upper))
                    out.append(" ")
                    if case .word(let nu) = tokens[i + 1].kind {
                        out.append(formattedWord(tokens[i + 1], upper: nu))
                    }
                    atLineStart = false
                    previousKind = tokens[i + 1].kind
                    i += 2
                    continue
                }

                if lineBreakClauses.contains(upper) {
                    let isSubClause = (upper == "INTO" || upper == "SET") && (previousKind == nil)
                    if !atLineStart && !isSubClause {
                        appendNewline()
                    }
                    out.append(formattedWord(tok, upper: upper))
                    atLineStart = false
                    selectClauseActive = (upper == "SELECT")
                    if upper == "SELECT" {
                        // Put first column on next indented line only if not followed by DISTINCT / ALL / *
                        out.append(" ")
                    }
                    previousKind = tok.kind
                    i += 1
                    continue
                }

                if indentedClauseWords.contains(upper) {
                    if !atLineStart {
                        appendNewline(extraIndent: 1)
                    }
                    out.append(formattedWord(tok, upper: upper))
                    atLineStart = false
                    previousKind = tok.kind
                    i += 1
                    continue
                }

                if upper == "END" {
                    if !atLineStart { appendNewline() }
                    out.append(formattedWord(tok, upper: upper))
                    atLineStart = false
                    previousKind = tok.kind
                    i += 1
                    continue
                }

                // Dot-qualified identifiers (e.g. `u.id` or `schema.table`) have no spaces around `.`
                if case .symbol? = previousKind, out.last == "." {
                    out.append(formattedWord(tok, upper: upper))
                } else {
                    appendSpaceIfNeeded()
                    out.append(formattedWord(tok, upper: upper))
                }
                atLineStart = false
                previousKind = tok.kind
                i += 1

            case .string, .quotedIdentifier, .number:
                if case .symbol? = previousKind, out.last == "." {
                    out.append(tok.text)
                } else {
                    appendSpaceIfNeeded()
                    out.append(tok.text)
                }
                atLineStart = false
                previousKind = tok.kind
                i += 1

            case .symbol:
                if tok.text == "." {
                    while out.last == " " { out.removeLast() }
                    out.append(".")
                } else if tok.text == "::" {
                    while out.last == " " { out.removeLast() }
                    out.append("::")
                } else {
                    appendSpaceIfNeeded()
                    out.append(tok.text)
                }
                atLineStart = false
                previousKind = tok.kind
                i += 1
            }
        }

        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Compacts SQL into a single line by stripping comments and collapsing
    /// whitespace safely outside string literals and quoted identifiers.
    public static func minify(_ source: String) -> String {
        let tokens = tokenize(source)
        guard !tokens.isEmpty else { return "" }
        var out = String()
        out.reserveCapacity(source.count)
        var prev: TokenKind?

        for tok in tokens {
            switch tok.kind {
            case .lineComment, .blockComment:
                continue
            case .comma, .semicolon, .closeParen:
                while out.last == " " { out.removeLast() }
                out.append(tok.text)
                if case .semicolon = tok.kind { out.append(" ") }
            case .openParen:
                if case .word(let u)? = prev,
                   SQLKeywords.keywords.contains(u), !SQLKeywords.functionsAndTypes.contains(u) {
                    if out.last != " " && out.last != "(" { out.append(" ") }
                }
                out.append("(")
            case .symbol where tok.text == "." || tok.text == "::":
                while out.last == " " { out.removeLast() }
                out.append(tok.text)
            default:
                if let last = out.last, last != " ", last != "(", last != ".", !(last == ":" && out.hasSuffix("::")) {
                    out.append(" ")
                }
                out.append(tok.text)
            }
            prev = tok.kind
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Converts SQL keywords (and built-in function/type names) to uppercase or
    /// lowercase in a single UTF-8 pass without modifying strings, comments, or
    /// quoted identifiers.
    public static func transformKeywords(_ source: String, uppercase: Bool) -> String {
        var copy = source
        copy.makeContiguousUTF8()
        return copy.utf8.withContiguousStorageIfAvailable { bytes -> String in
            let n = bytes.count
            var out: [UInt8] = []
            out.reserveCapacity(n)
            var i = 0

            while i < n {
                let b = bytes[i]
                // Single-quoted string ('...') with '' escape
                if b == 0x27 {
                    out.append(b); i += 1
                    while i < n {
                        let c = bytes[i]
                        out.append(c); i += 1
                        if c == 0x27 {
                            if i < n && bytes[i] == 0x27 {
                                out.append(bytes[i]); i += 1
                            } else {
                                break
                            }
                        } else if c == 0x5C && i < n {
                            out.append(bytes[i]); i += 1
                        }
                    }
                    continue
                }
                // Quoted identifiers: `...` or "..."
                if b == 0x60 || b == 0x22 {
                    let quote = b
                    out.append(b); i += 1
                    while i < n {
                        let c = bytes[i]
                        out.append(c); i += 1
                        if c == quote {
                            if i < n && bytes[i] == quote {
                                out.append(bytes[i]); i += 1
                            } else {
                                break
                            }
                        }
                    }
                    continue
                }
                // Line comment -- or #
                if (b == 0x2D && i + 1 < n && bytes[i + 1] == 0x2D) || b == 0x23 {
                    while i < n && bytes[i] != 0x0A {
                        out.append(bytes[i]); i += 1
                    }
                    continue
                }
                // Block comment /* ... */
                if b == 0x2F && i + 1 < n && bytes[i + 1] == 0x2A {
                    out.append(b); out.append(bytes[i + 1]); i += 2
                    while i < n {
                        let c = bytes[i]
                        out.append(c); i += 1
                        if c == 0x2A && i < n && bytes[i] == 0x2F {
                            out.append(bytes[i]); i += 1
                            break
                        }
                    }
                    continue
                }
                // ASCII identifier / keyword
                if isIdentStart(b) {
                    let start = i
                    i += 1
                    while i < n && isIdentContinue(bytes[i]) { i += 1 }
                    let word = String(decoding: bytes[start..<i], as: UTF8.self)
                    let upper = word.uppercased()
                    if SQLKeywords.keywords.contains(upper) || SQLKeywords.functionsAndTypes.contains(upper) {
                        let replaced = uppercase ? upper : word.lowercased()
                        out.append(contentsOf: replaced.utf8)
                    } else {
                        out.append(contentsOf: bytes[start..<i])
                    }
                    continue
                }
                out.append(b)
                i += 1
            }
            return String(decoding: out, as: UTF8.self)
        } ?? source
    }

    /// Validates balanced quotes, block comments, and parentheses in O(N) time.
    public static func validateStructure(_ source: String) -> SQLValidationIssue? {
        var copy = source
        copy.makeContiguousUTF8()
        return copy.utf8.withContiguousStorageIfAvailable { bytes -> SQLValidationIssue? in
            let n = bytes.count
            var i = 0
            var line = 1
            var col = 1
            var utf16 = 0
            var openParens: [(line: Int, col: Int, utf16: Int)] = []

            @inline(__always) func advance(_ b: UInt8) {
                if b == 0x0A {
                    line += 1
                    col = 1
                } else if b & 0xC0 != 0x80 {
                    col += 1
                }
                if b & 0xC0 != 0x80 { utf16 += b >= 0xF0 ? 2 : 1 }
            }

            while i < n {
                let b = bytes[i]
                if b == 0x27 { // '...'
                    let sLine = line, sCol = col, sUTF16 = utf16
                    advance(b); i += 1
                    var closed = false
                    while i < n {
                        let c = bytes[i]
                        advance(c); i += 1
                        if c == 0x27 {
                            if i < n && bytes[i] == 0x27 {
                                advance(bytes[i]); i += 1
                            } else {
                                closed = true
                                break
                            }
                        } else if c == 0x5C && i < n {
                            advance(bytes[i]); i += 1
                        }
                    }
                    if !closed {
                        return SQLValidationIssue(message: "未闭合的单引号字符串", line: sLine, column: sCol, utf16Location: sUTF16)
                    }
                    continue
                }
                if b == 0x2D && i + 1 < n && bytes[i + 1] == 0x2D {
                    while i < n && bytes[i] != 0x0A { advance(bytes[i]); i += 1 }
                    continue
                }
                if b == 0x2F && i + 1 < n && bytes[i + 1] == 0x2A {
                    let cLine = line, cCol = col, cUTF16 = utf16
                    advance(bytes[i]); advance(bytes[i + 1]); i += 2
                    var closed = false
                    while i + 1 < n {
                        if bytes[i] == 0x2A && bytes[i + 1] == 0x2F {
                            advance(bytes[i]); advance(bytes[i + 1]); i += 2
                            closed = true
                            break
                        }
                        advance(bytes[i]); i += 1
                    }
                    if !closed {
                        return SQLValidationIssue(message: "未闭合的块注释 /* ... */", line: cLine, column: cCol, utf16Location: cUTF16)
                    }
                    continue
                }
                if b == 0x28 { // '('
                    openParens.append((line, col, utf16))
                } else if b == 0x29 { // ')'
                    if openParens.isEmpty {
                        return SQLValidationIssue(message: "多余的右括号 ')'", line: line, column: col, utf16Location: utf16)
                    }
                    openParens.removeLast()
                }
                advance(b); i += 1
            }

            if let unclosed = openParens.last {
                return SQLValidationIssue(message: "未闭合的左括号 '('", line: unclosed.line, column: unclosed.col, utf16Location: unclosed.utf16)
            }
            return nil
        } ?? nil
    }

    // MARK: - Tokenizer

    private static func tokenize(_ source: String) -> [Token] {
        var copy = source
        copy.makeContiguousUTF8()
        return copy.utf8.withContiguousStorageIfAvailable { bytes -> [Token] in
            let n = bytes.count
            var tokens: [Token] = []
            tokens.reserveCapacity(min(n / 4, 65_536))
            var i = 0

            while i < n {
                let b = bytes[i]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                    i += 1
                    continue
                }
                // Line comment -- or #
                if (b == 0x2D && i + 1 < n && bytes[i + 1] == 0x2D) || b == 0x23 {
                    let start = i
                    while i < n && bytes[i] != 0x0A && bytes[i] != 0x0D { i += 1 }
                    tokens.append(Token(kind: .lineComment, text: String(decoding: bytes[start..<i], as: UTF8.self)))
                    continue
                }
                // Block comment /* ... */
                if b == 0x2F && i + 1 < n && bytes[i + 1] == 0x2A {
                    let start = i
                    i += 2
                    while i + 1 < n && !(bytes[i] == 0x2A && bytes[i + 1] == 0x2F) { i += 1 }
                    i = min(n, i + 2)
                    tokens.append(Token(kind: .blockComment, text: String(decoding: bytes[start..<i], as: UTF8.self)))
                    continue
                }
                // Single-quoted string
                if b == 0x27 {
                    let start = i
                    i += 1
                    while i < n {
                        let c = bytes[i]
                        i += 1
                        if c == 0x27 {
                            if i < n && bytes[i] == 0x27 { i += 1 }
                            else { break }
                        } else if c == 0x5C && i < n {
                            i += 1
                        }
                    }
                    tokens.append(Token(kind: .string, text: String(decoding: bytes[start..<i], as: UTF8.self)))
                    continue
                }
                // Quoted identifier `...` or "..."
                if b == 0x60 || b == 0x22 {
                    let quote = b
                    let start = i
                    i += 1
                    while i < n {
                        let c = bytes[i]
                        i += 1
                        if c == quote {
                            if i < n && bytes[i] == quote { i += 1 }
                            else { break }
                        }
                    }
                    tokens.append(Token(kind: .quotedIdentifier, text: String(decoding: bytes[start..<i], as: UTF8.self)))
                    continue
                }
                if b == 0x28 { tokens.append(Token(kind: .openParen, text: "(")); i += 1; continue }
                if b == 0x29 { tokens.append(Token(kind: .closeParen, text: ")")); i += 1; continue }
                if b == 0x2C { tokens.append(Token(kind: .comma, text: ",")); i += 1; continue }
                if b == 0x3B { tokens.append(Token(kind: .semicolon, text: ";")); i += 1; continue }
                // Number
                if b >= 0x30 && b <= 0x39 {
                    let start = i
                    i += 1
                    while i < n && ((bytes[i] >= 0x30 && bytes[i] <= 0x39) || bytes[i] == 0x2E || bytes[i] == 0x78 || bytes[i] == 0x58
                        || (bytes[i] >= 0x61 && bytes[i] <= 0x66) || (bytes[i] >= 0x41 && bytes[i] <= 0x46)) {
                        i += 1
                    }
                    tokens.append(Token(kind: .number, text: String(decoding: bytes[start..<i], as: UTF8.self)))
                    continue
                }
                // Word / identifier
                if isIdentStart(b) {
                    let start = i
                    i += 1
                    while i < n && isIdentContinue(bytes[i]) { i += 1 }
                    let text = String(decoding: bytes[start..<i], as: UTF8.self)
                    tokens.append(Token(kind: .word(upper: text.uppercased()), text: text))
                    continue
                }
                // Two-character operators: <=, >=, <>, !=, ||, ::, ->, ->>
                if i + 1 < n {
                    let b2 = bytes[i + 1]
                    if (b == 0x3C && (b2 == 0x3D || b2 == 0x3E))
                        || (b == 0x3E && b2 == 0x3D)
                        || (b == 0x21 && b2 == 0x3D)
                        || (b == 0x7C && b2 == 0x7C)
                        || (b == 0x3A && b2 == 0x3A)
                        || (b == 0x2D && b2 == 0x3E) {
                        var end = i + 2
                        if b == 0x2D && b2 == 0x3E && end < n && bytes[end] == 0x3E { end += 1 }
                        tokens.append(Token(kind: .symbol, text: String(decoding: bytes[i..<end], as: UTF8.self)))
                        i = end
                        continue
                    }
                }
                // Parameter (:name, @var, $1)
                if (b == 0x3A || b == 0x40 || b == 0x24) && i + 1 < n && isIdentContinue(bytes[i + 1]) {
                    let start = i
                    i += 2
                    while i < n && isIdentContinue(bytes[i]) { i += 1 }
                    tokens.append(Token(kind: .quotedIdentifier, text: String(decoding: bytes[start..<i], as: UTF8.self)))
                    continue
                }
                tokens.append(Token(kind: .symbol, text: String(decoding: bytes[i..<(i + 1)], as: UTF8.self)))
                i += 1
            }
            return tokens
        } ?? []
    }

    @inline(__always)
    private static func isWord(_ token: Token, _ expectedUpper: String) -> Bool {
        if case .word(let u) = token.kind { return u == expectedUpper }
        return false
    }

    @inline(__always)
    private static func isIdentStart(_ b: UInt8) -> Bool {
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F || b >= 0x80
    }

    @inline(__always)
    private static func isIdentContinue(_ b: UInt8) -> Bool {
        isIdentStart(b) || (b >= 0x30 && b <= 0x39) || b == 0x24
    }
}
