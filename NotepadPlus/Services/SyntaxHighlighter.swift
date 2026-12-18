import UIKit

struct EditorPalette {
    let background: UIColor
    let foreground: UIColor
    let gutterBackground: UIColor
    let gutterForeground: UIColor
    let keyword: UIColor
    let string: UIColor
    let number: UIColor
    let comment: UIColor
    let type: UIColor
    let tag: UIColor

    var bracketColors: [UIColor] {
        [type, keyword, number]
    }

    var bracketMatchBackground: UIColor {
        type.withAlphaComponent(0.32)
    }

    static func resolve(
        appearance: EditorAppearance,
        traits: UITraitCollection,
        customBackgroundHex: String? = nil,
        customForegroundHex: String? = nil
    ) -> EditorPalette {
        let isDark = appearance == .dark
            || appearance == .obsidian
            || (appearance == .system && traits.userInterfaceStyle == .dark)

        if appearance == .obsidian || appearance == .dracula || appearance == .nord || appearance == .solarized || appearance == .monokai {
            let palette: EditorPalette
            if appearance == .dracula {
                palette = EditorPalette(background: UIColor(hex: "#282A36"), foreground: UIColor(hex: "#F8F8F2"), gutterBackground: UIColor(hex: "#20212B"), gutterForeground: UIColor(hex: "#6272A4"), keyword: UIColor(hex: "#FF79C6"), string: UIColor(hex: "#F1FA8C"), number: UIColor(hex: "#BD93F9"), comment: UIColor(hex: "#6272A4"), type: UIColor(hex: "#8BE9FD"), tag: UIColor(hex: "#FF5555"))
            } else if appearance == .nord {
                palette = EditorPalette(background: UIColor(hex: "#2E3440"), foreground: UIColor(hex: "#ECEFF4"), gutterBackground: UIColor(hex: "#272C36"), gutterForeground: UIColor(hex: "#616E88"), keyword: UIColor(hex: "#81A1C1"), string: UIColor(hex: "#A3BE8C"), number: UIColor(hex: "#B48EAD"), comment: UIColor(hex: "#616E88"), type: UIColor(hex: "#88C0D0"), tag: UIColor(hex: "#BF616A"))
            } else if appearance == .solarized {
                palette = EditorPalette(background: UIColor(hex: "#002B36"), foreground: UIColor(hex: "#EEE8D5"), gutterBackground: UIColor(hex: "#073642"), gutterForeground: UIColor(hex: "#657B83"), keyword: UIColor(hex: "#859900"), string: UIColor(hex: "#2AA198"), number: UIColor(hex: "#D33682"), comment: UIColor(hex: "#657B83"), type: UIColor(hex: "#B58900"), tag: UIColor(hex: "#CB4B16"))
            } else if appearance == .monokai {
                palette = EditorPalette(background: UIColor(hex: "#272822"), foreground: UIColor(hex: "#F8F8F2"), gutterBackground: UIColor(hex: "#1F201B"), gutterForeground: UIColor(hex: "#75715E"), keyword: UIColor(hex: "#F92672"), string: UIColor(hex: "#E6DB74"), number: UIColor(hex: "#AE81FF"), comment: UIColor(hex: "#75715E"), type: UIColor(hex: "#66D9EF"), tag: UIColor(hex: "#A6E22E"))
            } else {
                palette = EditorPalette(
                background: UIColor(red: 0.105, green: 0.113, blue: 0.129, alpha: 1),
                foreground: UIColor(red: 0.86, green: 0.88, blue: 0.91, alpha: 1),
                gutterBackground: UIColor(red: 0.075, green: 0.082, blue: 0.095, alpha: 1),
                gutterForeground: UIColor(red: 0.42, green: 0.46, blue: 0.52, alpha: 1),
                keyword: UIColor(red: 0.78, green: 0.52, blue: 0.98, alpha: 1),
                string: UIColor(red: 0.66, green: 0.86, blue: 0.54, alpha: 1),
                number: UIColor(red: 0.95, green: 0.68, blue: 0.39, alpha: 1),
                comment: UIColor(red: 0.42, green: 0.56, blue: 0.43, alpha: 1),
                type: UIColor(red: 0.39, green: 0.80, blue: 0.88, alpha: 1),
                tag: UIColor(red: 0.95, green: 0.46, blue: 0.48, alpha: 1)
                )
            }
            return palette
        }

        if isDark {
            return EditorPalette(
                background: UIColor(red: 0.115, green: 0.12, blue: 0.135, alpha: 1),
                foreground: UIColor(red: 0.89, green: 0.90, blue: 0.92, alpha: 1),
                gutterBackground: UIColor(red: 0.085, green: 0.09, blue: 0.10, alpha: 1),
                gutterForeground: UIColor(red: 0.49, green: 0.52, blue: 0.57, alpha: 1),
                keyword: UIColor(red: 0.76, green: 0.51, blue: 0.96, alpha: 1),
                string: UIColor(red: 0.65, green: 0.84, blue: 0.53, alpha: 1),
                number: UIColor(red: 0.91, green: 0.64, blue: 0.40, alpha: 1),
                comment: UIColor(red: 0.42, green: 0.59, blue: 0.44, alpha: 1),
                type: UIColor(red: 0.36, green: 0.76, blue: 0.85, alpha: 1),
                tag: UIColor(red: 0.91, green: 0.43, blue: 0.46, alpha: 1)
            )
        }

        var palette = EditorPalette(
            background: .white,
            foreground: UIColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1),
            gutterBackground: UIColor(red: 0.955, green: 0.96, blue: 0.97, alpha: 1),
            gutterForeground: UIColor(red: 0.46, green: 0.49, blue: 0.54, alpha: 1),
            keyword: UIColor(red: 0.48, green: 0.13, blue: 0.71, alpha: 1),
            string: UIColor(red: 0.13, green: 0.47, blue: 0.16, alpha: 1),
            number: UIColor(red: 0.72, green: 0.30, blue: 0.08, alpha: 1),
            comment: UIColor(red: 0.27, green: 0.48, blue: 0.28, alpha: 1),
            type: UIColor(red: 0.03, green: 0.45, blue: 0.60, alpha: 1),
            tag: UIColor(red: 0.68, green: 0.12, blue: 0.17, alpha: 1)
        )
        if appearance == .custom {
            palette = EditorPalette(
                background: UIColor(hex: customBackgroundHex ?? "#20242B"),
                foreground: UIColor(hex: customForegroundHex ?? "#E6EDF3"),
                gutterBackground: UIColor(hex: customBackgroundHex ?? "#20242B").withAlphaComponent(0.78),
                gutterForeground: UIColor(hex: customForegroundHex ?? "#E6EDF3").withAlphaComponent(0.62),
                keyword: palette.keyword, string: palette.string, number: palette.number, comment: palette.comment, type: palette.type, tag: palette.tag
            )
        }
        return palette
    }
}

private extension UIColor {
    convenience init(hex: String) {
        let value = hex.replacingOccurrences(of: "#", with: "")
        var number: UInt64 = 0
        Scanner(string: value).scanHexInt64(&number)
        self.init(red: CGFloat((number >> 16) & 0xFF) / 255, green: CGFloat((number >> 8) & 0xFF) / 255, blue: CGFloat(number & 0xFF) / 255, alpha: 1)
    }
}

enum SyntaxHighlighter {
    /// JSON files up to roughly 2 MB receive full lexical colouring. With
    /// viewport-scoped temporary attributes, large documents stay responsive
    /// while scrolling and typing.
    static let jsonHighlightUTF16Limit = 2_000_000
    /// Maximum UTF-16 span highlighted in a single viewport pass so even a
    /// multi-megabyte minified single-line file never stalls the main thread.
    static let maxViewportHighlightUTF16Length = 65_536

    private enum ColorRole {
        case keyword, string, number, comment, type, tag

        func color(in palette: EditorPalette) -> UIColor {
            switch self {
            case .keyword: palette.keyword
            case .string: palette.string
            case .number: palette.number
            case .comment: palette.comment
            case .type: palette.type
            case .tag: palette.tag
            }
        }
    }

    private struct CompiledRule {
        let regex: NSRegularExpression
        let role: ColorRole
    }

    private static let compiledRulesByLanguage: [SyntaxLanguage: [CompiledRule]] = {
        var table: [SyntaxLanguage: [CompiledRule]] = [:]
        for language in SyntaxLanguage.allCases {
            table[language] = buildRules(for: language)
        }
        return table
    }()

    private static func buildRules(for language: SyntaxLanguage) -> [CompiledRule] {
        var rules: [CompiledRule] = []
        func add(_ pattern: String, role: ColorRole, options: NSRegularExpression.Options = []) {
            if let regex = try? NSRegularExpression(pattern: pattern, options: options) {
                rules.append(CompiledRule(regex: regex, role: role))
            }
        }

        if !language.keywords.isEmpty {
            let escaped = language.keywords.map(NSRegularExpression.escapedPattern).joined(separator: "|")
            add(#"\b(?:\#(escaped))\b"#, role: .keyword, options: language == .sql ? .caseInsensitive : [])
        }

        add(#"\b(?:0x[0-9a-fA-F]+|\d+(?:\.\d+)?)\b"#, role: .number)

        switch language {
        case .html, .xml:
            add(#"</?[A-Za-z][^>]*>"#, role: .tag)
            add(#""[^"]*"|'[^']*'"#, role: .string)
            add(#"<!--[\s\S]*?-->"#, role: .comment)
        case .css:
            add(#"[.#]?[A-Za-z_-][A-Za-z0-9_-]*(?=\s*\{)"#, role: .tag)
            add(#""[^"]*"|'[^']*'"#, role: .string)
            add(#"/\*[\s\S]*?\*/"#, role: .comment)
        case .markdown:
            // Handled by dedicated single-pass Markdown lexer in `applyTemporary`.
            break
        case .json:
            // Handled by dedicated single-pass JSON/JSONC lexer in `applyTemporary`.
            break
        case .sql:
            // Handled by dedicated single-pass SQL lexer in `applyTemporary`.
            break
        case .toml, .python, .shell, .yaml:
            add(#""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"#, role: .string)
            add(#"(?m)#.*$"#, role: .comment)
        case .plainText:
            // No lexical rules: `#` and `//` appear mid-line in logs and URLs,
            // and plain text never gets viewport re-highlighting on scroll.
            return []
        default:
            add(#""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"#, role: .string)
            add(#"//.*?$|/\*[\s\S]*?\*/"#, role: .comment, options: .anchorsMatchLines)
        }
        return rules
    }

    /// Highlights only `characterRange` (capped to one viewport band) inside a
    /// single `NSTextStorage` editing batch so large documents stay responsive
    /// on Mac Catalyst (where UIKit's `NSLayoutManager` has no temporary
    /// attribute API).
    static func applyTemporary(
        to textView: UITextView,
        language: SyntaxLanguage,
        palette: EditorPalette,
        characterRange: NSRange,
        foldedRanges: [NSRange] = []
    ) {
        let storage = textView.textStorage
        let totalLength = storage.length
        guard totalLength > 0 else { return }
        let safeRange = NSIntersectionRange(characterRange, NSRange(location: 0, length: totalLength))
        guard safeRange.length > 0 else { return }

        // Cap per-pass span so a single multi-megabyte line stays interactive.
        let effectiveRange = NSRange(
            location: safeRange.location,
            length: min(safeRange.length, maxViewportHighlightUTF16Length)
        )
        let source = storage.string

        storage.beginEditing()
        storage.addAttribute(.foregroundColor, value: palette.foreground, range: effectiveRange)

        switch language {
        case .json:
            applyJSONSinglePass(storage: storage, source: source as NSString, range: effectiveRange, palette: palette)
        case .sql:
            applySQLSinglePass(storage: storage, source: source as NSString, range: effectiveRange, palette: palette)
        case .markdown:
            applyMarkdownSinglePass(storage: storage, source: source as NSString, range: effectiveRange, palette: palette)
        default:
            if let rules = compiledRulesByLanguage[language], !rules.isEmpty {
                for rule in rules {
                    let color = rule.role.color(in: palette)
                    rule.regex.enumerateMatches(in: source, options: [], range: effectiveRange) { result, _, _ in
                        guard let result, result.range.length > 0 else { return }
                        storage.addAttribute(.foregroundColor, value: color, range: result.range)
                    }
                }
            }
        }

        // Keep collapsed fold regions hidden (clear foreground in storage).
        for folded in foldedRanges {
            let overlap = NSIntersectionRange(folded, effectiveRange)
            if overlap.length > 0 {
                storage.addAttribute(.foregroundColor, value: UIColor.clear, range: overlap)
            }
        }
        storage.endEditing()
    }

    // MARK: - Single-Pass O(viewport) Lexers (JSON / SQL / Markdown)

    /// Single-pass UTF-16 scanner for JSON & JSONC: distinct colors for keys,
    /// strings, numbers, booleans (`true`/`false`), `null`, comments, and
    /// depth-tinted structural brackets `{}` / `[]` with zero regex overhead.
    private static func applyJSONSinglePass(
        storage: NSTextStorage,
        source: NSString,
        range: NSRange,
        palette: EditorPalette
    ) {
        let count = range.length
        guard count > 0 else { return }
        let base = range.location
        var buf = [unichar](repeating: 0, count: count)
        source.getCharacters(&buf, range: range)

        let bracketPalette = palette.bracketColors
        var depth = 0
        var i = 0

        while i < count {
            let ch = buf[i]
            // Whitespace
            if ch == 32 || ch == 9 || ch == 10 || ch == 13 {
                i += 1
                continue
            }
            // JSONC comments: // or /* ... */
            if ch == 47, i + 1 < count {
                let next = buf[i + 1]
                if next == 47 {
                    let start = i
                    i += 2
                    while i < count && buf[i] != 10 { i += 1 }
                    storage.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: base + start, length: i - start))
                    continue
                }
                if next == 42 {
                    let start = i
                    i += 2
                    while i + 1 < count && !(buf[i] == 42 && buf[i + 1] == 47) { i += 1 }
                    i = min(count, i + 2)
                    storage.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: base + start, length: i - start))
                    continue
                }
            }
            // String or Object Key
            if ch == 34 { // '"'
                let start = i
                i += 1
                var escaped = false
                while i < count {
                    let c = buf[i]
                    i += 1
                    if escaped { escaped = false }
                    else if c == 92 { escaped = true }
                    else if c == 34 { break }
                    else if c == 10 { break }
                }
                let tokenLen = i - start
                // Peek past whitespace for ':' to distinguish keys from string values
                var probe = i
                while probe < count && (buf[probe] == 32 || buf[probe] == 9) { probe += 1 }
                let isKey = probe < count && buf[probe] == 58 // ':'
                let color = isKey ? palette.tag : palette.string
                storage.addAttribute(.foregroundColor, value: color, range: NSRange(location: base + start, length: tokenLen))
                continue
            }
            // Structural brackets with depth tinting
            if ch == 123 || ch == 91 { // '{' or '['
                let color = bracketPalette[depth % bracketPalette.count]
                storage.addAttribute(.foregroundColor, value: color, range: NSRange(location: base + i, length: 1))
                depth += 1
                i += 1
                continue
            }
            if ch == 125 || ch == 93 { // '}' or ']'
                depth = max(0, depth - 1)
                let color = bracketPalette[depth % bracketPalette.count]
                storage.addAttribute(.foregroundColor, value: color, range: NSRange(location: base + i, length: 1))
                i += 1
                continue
            }
            // Number: -?digits(.digits)?([eE][+-]?digits)?
            if (ch >= 48 && ch <= 57) || (ch == 45 && i + 1 < count && buf[i + 1] >= 48 && buf[i + 1] <= 57) {
                let start = i
                i += 1
                while i < count {
                    let c = buf[i]
                    if (c >= 48 && c <= 57) || c == 46 || c == 101 || c == 69 || c == 43 || c == 45 {
                        i += 1
                    } else {
                        break
                    }
                }
                storage.addAttribute(.foregroundColor, value: palette.number, range: NSRange(location: base + start, length: i - start))
                continue
            }
            // Keywords: true / false (keyword) and null (type — visually distinct!)
            if (ch >= 97 && ch <= 122) || (ch >= 65 && ch <= 90) {
                let start = i
                i += 1
                while i < count && ((buf[i] >= 97 && buf[i] <= 122) || (buf[i] >= 65 && buf[i] <= 90) || (buf[i] >= 48 && buf[i] <= 57) || buf[i] == 95) {
                    i += 1
                }
                let len = i - start
                if len == 4, buf[start] == 116, buf[start + 1] == 114, buf[start + 2] == 117, buf[start + 3] == 101 { // true
                    storage.addAttribute(.foregroundColor, value: palette.keyword, range: NSRange(location: base + start, length: 4))
                } else if len == 5, buf[start] == 102, buf[start + 1] == 97, buf[start + 2] == 108, buf[start + 3] == 115, buf[start + 4] == 101 { // false
                    storage.addAttribute(.foregroundColor, value: palette.keyword, range: NSRange(location: base + start, length: 5))
                } else if len == 4, buf[start] == 110, buf[start + 1] == 117, buf[start + 2] == 108, buf[start + 3] == 108 { // null
                    storage.addAttribute(.foregroundColor, value: palette.type, range: NSRange(location: base + start, length: 4))
                }
                continue
            }
            i += 1
        }
    }

    /// Single-pass UTF-16 scanner for SQL: comments (`--`, `#`, `/* */`),
    /// strings (`'...'` with `''` escapes), quoted identifiers (`` `...` ``, `"..."`),
    /// parameters (`:p`, `@v`, `$1`), numbers, keywords, and built-in functions/types.
    private static func applySQLSinglePass(
        storage: NSTextStorage,
        source: NSString,
        range: NSRange,
        palette: EditorPalette
    ) {
        let count = range.length
        guard count > 0 else { return }
        let base = range.location
        var buf = [unichar](repeating: 0, count: count)
        source.getCharacters(&buf, range: range)

        var i = 0
        var asciiUpperBuf = [UInt8]()
        asciiUpperBuf.reserveCapacity(32)

        while i < count {
            let ch = buf[i]
            if ch == 32 || ch == 9 || ch == 10 || ch == 13 {
                i += 1
                continue
            }
            // Line comments: -- or #
            if (ch == 45 && i + 1 < count && buf[i + 1] == 45) || ch == 35 {
                let start = i
                while i < count && buf[i] != 10 { i += 1 }
                storage.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: base + start, length: i - start))
                continue
            }
            // Block comment: /* ... */
            if ch == 47, i + 1 < count, buf[i + 1] == 42 {
                let start = i
                i += 2
                while i + 1 < count && !(buf[i] == 42 && buf[i + 1] == 47) { i += 1 }
                i = min(count, i + 2)
                storage.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: base + start, length: i - start))
                continue
            }
            // Single-quoted SQL string ('...') with '' escape
            if ch == 39 {
                let start = i
                i += 1
                while i < count {
                    let c = buf[i]
                    i += 1
                    if c == 39 {
                        if i < count && buf[i] == 39 { i += 1 }
                        else { break }
                    } else if c == 92 && i < count {
                        i += 1
                    }
                }
                storage.addAttribute(.foregroundColor, value: palette.string, range: NSRange(location: base + start, length: i - start))
                continue
            }
            // Quoted identifier (`...` or "...")
            if ch == 96 || ch == 34 {
                let quote = ch
                let start = i
                i += 1
                while i < count {
                    let c = buf[i]
                    i += 1
                    if c == quote {
                        if i < count && buf[i] == quote { i += 1 }
                        else { break }
                    } else if c == 10 {
                        break
                    }
                }
                storage.addAttribute(.foregroundColor, value: palette.tag, range: NSRange(location: base + start, length: i - start))
                continue
            }
            // Bind parameters (:name, @var, $1)
            if (ch == 58 || ch == 64 || ch == 36), i + 1 < count {
                let next = buf[i + 1]
                if (next >= 65 && next <= 90) || (next >= 97 && next <= 122) || (next >= 48 && next <= 57) || next == 95 {
                    let start = i
                    i += 2
                    while i < count {
                        let c = buf[i]
                        if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 95 { i += 1 }
                        else { break }
                    }
                    storage.addAttribute(.foregroundColor, value: palette.tag, range: NSRange(location: base + start, length: i - start))
                    continue
                }
            }
            // Numbers
            if ch >= 48 && ch <= 57 {
                let start = i
                i += 1
                while i < count {
                    let c = buf[i]
                    if (c >= 48 && c <= 57) || c == 46 || c == 120 || c == 88
                        || (c >= 65 && c <= 70) || (c >= 97 && c <= 102) {
                        i += 1
                    } else {
                        break
                    }
                }
                storage.addAttribute(.foregroundColor, value: palette.number, range: NSRange(location: base + start, length: i - start))
                continue
            }
            // ASCII identifiers / SQL keywords & functions
            if (ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || ch == 95 {
                let start = i
                asciiUpperBuf.removeAll(keepingCapacity: true)
                while i < count {
                    let c = buf[i]
                    if c >= 65 && c <= 90 {
                        asciiUpperBuf.append(UInt8(c))
                        i += 1
                    } else if c >= 97 && c <= 122 {
                        asciiUpperBuf.append(UInt8(c - 32))
                        i += 1
                    } else if (c >= 48 && c <= 57) || c == 95 {
                        asciiUpperBuf.append(UInt8(c))
                        i += 1
                    } else {
                        break
                    }
                }
                if asciiUpperBuf.count >= 2 && asciiUpperBuf.count <= 24 {
                    let upper = String(decoding: asciiUpperBuf, as: UTF8.self)
                    if SQLKeywords.keywords.contains(upper) {
                        storage.addAttribute(.foregroundColor, value: palette.keyword, range: NSRange(location: base + start, length: i - start))
                    } else if SQLKeywords.functionsAndTypes.contains(upper) {
                        storage.addAttribute(.foregroundColor, value: palette.type, range: NSRange(location: base + start, length: i - start))
                    }
                }
                continue
            }
            i += 1
        }
    }

    /// Single-pass line-oriented UTF-16 scanner for Markdown: headings, fenced
    /// code blocks, blockquotes, horizontal rules, list markers, inline code,
    /// bold, strikethrough, and links/images with zero regex passes.
    private static func applyMarkdownSinglePass(
        storage: NSTextStorage,
        source: NSString,
        range: NSRange,
        palette: EditorPalette
    ) {
        let count = range.length
        guard count > 0 else { return }
        let base = range.location
        var buf = [unichar](repeating: 0, count: count)
        source.getCharacters(&buf, range: range)

        var inFence = false
        var fenceChar: unichar = 0
        var i = 0

        while i < count {
            let lineStart = i
            while i < count && buf[i] != 10 { i += 1 }
            let lineEnd = i
            let nextLineStart = i < count ? i + 1 : count

            // Skip leading spaces
            var p = lineStart
            while p < lineEnd && (buf[p] == 32 || buf[p] == 9) { p += 1 }

            // Fenced code delimiter: ``` or ~~~
            if p + 2 < lineEnd && ((buf[p] == 96 && buf[p + 1] == 96 && buf[p + 2] == 96)
                || (buf[p] == 126 && buf[p + 1] == 126 && buf[p + 2] == 126)) {
                let ch = buf[p]
                storage.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: base + lineStart, length: lineEnd - lineStart))
                if !inFence { inFence = true; fenceChar = ch }
                else if ch == fenceChar { inFence = false }
                i = nextLineStart
                continue
            }

            if inFence {
                if lineEnd > lineStart {
                    storage.addAttribute(.foregroundColor, value: palette.string, range: NSRange(location: base + lineStart, length: lineEnd - lineStart))
                }
                i = nextLineStart
                continue
            }

            if p < lineEnd {
                let first = buf[p]
                // Headings: #..###### followed by space
                if first == 35 {
                    var q = p
                    while q < lineEnd && buf[q] == 35 && (q - p) < 6 { q += 1 }
                    if q < lineEnd && (buf[q] == 32 || buf[q] == 9) {
                        storage.addAttribute(.foregroundColor, value: palette.keyword, range: NSRange(location: base + lineStart, length: lineEnd - lineStart))
                        i = nextLineStart
                        continue
                    }
                }
                // Blockquote: >
                if first == 62 {
                    storage.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: base + lineStart, length: lineEnd - lineStart))
                    i = nextLineStart
                    continue
                }
                // Horizontal rule: --- / *** / ___
                if (first == 45 || first == 42 || first == 95) && (lineEnd - p) >= 3 {
                    var ruleCount = 0
                    var allRule = true
                    var q = p
                    while q < lineEnd {
                        let c = buf[q]
                        if c == first { ruleCount += 1 }
                        else if c != 32 && c != 9 && c != 13 { allRule = false; break }
                        q += 1
                    }
                    if allRule && ruleCount >= 3 {
                        storage.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: base + lineStart, length: lineEnd - lineStart))
                        i = nextLineStart
                        continue
                    }
                }
                // Unordered list marker (- / * / +) and task checkbox ([ ] / [x])
                var inlineStart = p
                if (first == 45 || first == 42 || first == 43) && p + 1 < lineEnd && buf[p + 1] == 32 {
                    var markerEnd = p + 1
                    if p + 5 < lineEnd && buf[p + 2] == 91 && buf[p + 4] == 93 && buf[p + 5] == 32 {
                        markerEnd = p + 5
                    }
                    storage.addAttribute(.foregroundColor, value: palette.number, range: NSRange(location: base + p, length: markerEnd - p))
                    inlineStart = markerEnd
                } else if first >= 48 && first <= 57 {
                    // Ordered list marker: 1. / 1)
                    var q = p
                    while q < lineEnd && buf[q] >= 48 && buf[q] <= 57 { q += 1 }
                    if q + 1 < lineEnd && (buf[q] == 46 || buf[q] == 41) && buf[q + 1] == 32 {
                        storage.addAttribute(.foregroundColor, value: palette.number, range: NSRange(location: base + p, length: q + 1 - p))
                        inlineStart = q + 1
                    }
                }

                // Inline scan: `code`, **bold**, __bold__, ~~strike~~, [label](url)
                var k = inlineStart
                while k < lineEnd {
                    let c = buf[k]
                    if c == 96 { // `inline code`
                        var end = k + 1
                        while end < lineEnd && buf[end] != 96 { end += 1 }
                        if end < lineEnd {
                            end += 1
                            storage.addAttribute(.foregroundColor, value: palette.string, range: NSRange(location: base + k, length: end - k))
                            k = end
                            continue
                        }
                    } else if (c == 42 || c == 95) && k + 1 < lineEnd && buf[k + 1] == c { // **bold** or __bold__
                        var end = k + 2
                        while end + 1 < lineEnd && !(buf[end] == c && buf[end + 1] == c) { end += 1 }
                        if end + 1 < lineEnd {
                            end += 2
                            storage.addAttribute(.foregroundColor, value: palette.type, range: NSRange(location: base + k, length: end - k))
                            k = end
                            continue
                        }
                    } else if c == 126 && k + 1 < lineEnd && buf[k + 1] == 126 { // ~~strike~~
                        var end = k + 2
                        while end + 1 < lineEnd && !(buf[end] == 126 && buf[end + 1] == 126) { end += 1 }
                        if end + 1 < lineEnd {
                            end += 2
                            storage.addAttribute(.foregroundColor, value: palette.comment, range: NSRange(location: base + k, length: end - k))
                            k = end
                            continue
                        }
                    } else if c == 91 || (c == 33 && k + 1 < lineEnd && buf[k + 1] == 91) { // [text](url) or ![alt](url)
                        let openBracket = c == 33 ? k + 1 : k
                        var closeBracket = openBracket + 1
                        while closeBracket < lineEnd && buf[closeBracket] != 93 { closeBracket += 1 }
                        if closeBracket + 1 < lineEnd && buf[closeBracket + 1] == 40 {
                            var closeParen = closeBracket + 2
                            while closeParen < lineEnd && buf[closeParen] != 41 { closeParen += 1 }
                            if closeParen < lineEnd {
                                storage.addAttribute(.foregroundColor, value: palette.tag, range: NSRange(location: base + k, length: closeBracket + 1 - k))
                                storage.addAttribute(.foregroundColor, value: palette.type, range: NSRange(location: base + closeBracket + 1, length: closeParen - closeBracket))
                                k = closeParen + 1
                                continue
                            }
                        }
                    }
                    k += 1
                }
            }

            i = nextLineStart
        }
    }

    /// Legacy entry point kept for compatibility; updates baseline typing
    /// attributes and highlights the visible viewport.
    static func apply(
        to textView: UITextView,
        language: SyntaxLanguage,
        font: UIFont,
        palette: EditorPalette
    ) {
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: palette.foreground
        ]
        let length = textView.textStorage.length
        guard length > 0 else { return }
        let range = NSRange(location: 0, length: min(length, maxViewportHighlightUTF16Length))
        applyTemporary(to: textView, language: language, palette: palette, characterRange: range)
    }

    struct BracketMatchResult: Equatable {
        let openLocation: Int
        let closeLocation: Int
        let caretLocation: Int
        let matchedLocation: Int
        let openingSymbol: String
        let closingSymbol: String

        var ranges: [NSRange] {
            [NSRange(location: openLocation, length: 1), NSRange(location: closeLocation, length: 1)]
        }

        var blockRange: NSRange {
            NSRange(location: openLocation, length: max(0, closeLocation - openLocation + 1))
        }
    }

    /// Finds the matching delimiter for `{}` / `[]` / `()` adjacent to `selection`
    /// using bounded chunked UTF-16 scanning (up to `maxScan` code units) so
    /// even multi-megabyte JSON and SQL buffers resolve matches in milliseconds.
    static func findMatchingBracket(
        in text: NSString,
        selection: NSRange,
        maxScan: Int = 1_000_000
    ) -> BracketMatchResult? {
        let length = text.length
        guard length > 0 else { return nil }
        let opening: [unichar: unichar] = [123: 125, 91: 93, 40: 41]
        let closing: [unichar: unichar] = [125: 123, 93: 91, 41: 40]

        var candidate: Int?
        var candidateChar: unichar = 0
        // When selecting a single opening/closing bracket directly (length == 1)
        // or placing the caret adjacent to a bracket, detect it immediately.
        let probes = selection.length == 1
            ? [selection.location]
            : [selection.location, selection.location - 1]
        for position in probes where position >= 0 && position < length {
            let value = text.character(at: position)
            if opening[value] != nil || closing[value] != nil {
                candidate = position
                candidateChar = value
                break
            }
        }
        guard let candidate else { return nil }

        let matchLocation: Int?
        if length <= 65_536 {
            matchLocation = lexicalBracketMatch(in: text, candidate: candidate, opening: opening, closing: closing)
        } else if let targetClose = opening[candidateChar] {
            matchLocation = localForwardBracketMatch(
                in: text,
                from: candidate,
                open: candidateChar,
                close: targetClose,
                maxScan: maxScan
            )
        } else if let targetOpen = closing[candidateChar] {
            matchLocation = localBackwardBracketMatch(
                in: text,
                from: candidate,
                open: targetOpen,
                close: candidateChar,
                maxScan: maxScan
            )
        } else {
            matchLocation = nil
        }

        guard let matchLocation else { return nil }
        let openLoc = min(candidate, matchLocation)
        let closeLoc = max(candidate, matchLocation)
        let openChar = text.character(at: openLoc)
        let closeChar = text.character(at: closeLoc)
        let openSym = UnicodeScalar(openChar).map(String.init) ?? "{"
        let closeSym = UnicodeScalar(closeChar).map(String.init) ?? "}"
        return BracketMatchResult(
            openLocation: openLoc,
            closeLocation: closeLoc,
            caretLocation: candidate,
            matchedLocation: matchLocation,
            openingSymbol: openSym,
            closingSymbol: closeSym
        )
    }

    /// Highlights the matching delimiter by updating only the previously
    /// highlighted pair and the new pair in `NSTextStorage`, returning both
    /// the applied ranges and full match metadata for cross-screen HUD display.
    @discardableResult
    static func highlightMatchingBrackets(
        in textView: UITextView,
        selection: NSRange,
        palette: EditorPalette,
        clearing previousRanges: [NSRange] = []
    ) -> (ranges: [NSRange], match: BracketMatchResult?) {
        let storage = textView.textStorage
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length > 0 else { return ([], nil) }

        let match = findMatchingBracket(in: storage.string as NSString, selection: selection)

        // Fast path: nothing to clear and no bracket adjacent to the caret.
        if previousRanges.isEmpty && match == nil {
            return ([], nil)
        }

        let editor = textView as? LineNumberTextView
        let savedOffset = textView.contentOffset
        editor?.beginPreservingViewport(.highlight)
        storage.beginEditing()
        for range in previousRanges {
            let safe = NSIntersectionRange(range, fullRange)
            if safe.length > 0 {
                storage.removeAttribute(.backgroundColor, range: safe)
                storage.removeAttribute(.underlineStyle, range: safe)
            }
        }
        var applied: [NSRange] = []
        if let match {
            let attrs: [NSAttributedString.Key: Any] = [
                .backgroundColor: palette.bracketMatchBackground,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
            for range in match.ranges {
                let safe = NSIntersectionRange(range, fullRange)
                if safe.length > 0 {
                    storage.addAttributes(attrs, range: safe)
                    applied.append(safe)
                }
            }
        }
        storage.endEditing()
        if let editor {
            editor.restoreExactContentOffset(savedOffset)
            DispatchQueue.main.async { [weak editor] in
                editor?.restoreExactContentOffset(savedOffset)
                editor?.endPreservingViewport(.highlight)
            }
        }
        return (applied, match)
    }

    private static func lexicalBracketMatch(
        in text: NSString,
        candidate: Int,
        opening: [unichar: unichar],
        closing: [unichar: unichar]
    ) -> Int? {
        let length = text.length
        var stack: [(character: unichar, location: Int)] = []
        var index = 0
        var inString = false
        var escaped = false
        while index < length {
            let character = text.character(at: index)
            if inString {
                if escaped { escaped = false }
                else if character == 92 { escaped = true }
                else if character == 34 { inString = false }
                index += 1
                continue
            }
            if character == 34 { inString = true; index += 1; continue }
            if character == 47, index + 1 < length {
                let next = text.character(at: index + 1)
                if next == 47 {
                    index += 2
                    while index < length, text.character(at: index) != 10 { index += 1 }
                    continue
                }
                if next == 42 {
                    index += 2
                    while index + 1 < length {
                        if text.character(at: index) == 42, text.character(at: index + 1) == 47 {
                            index += 2
                            break
                        }
                        index += 1
                    }
                    continue
                }
            }
            if opening[character] != nil {
                stack.append((character, index))
            } else if let expectedOpening = closing[character] {
                if let last = stack.last, last.character == expectedOpening {
                    let pair = (last.location, index)
                    stack.removeLast()
                    if candidate == pair.0 { return pair.1 }
                    if candidate == pair.1 { return pair.0 }
                }
            }
            index += 1
        }
        return nil
    }

    private static func localForwardBracketMatch(
        in text: NSString,
        from start: Int,
        open: unichar,
        close: unichar,
        maxScan: Int
    ) -> Int? {
        let limit = min(text.length, start + maxScan)
        var depth = 0
        var inString = false
        var escaped = false
        let chunk = 4_096
        var buffer = [unichar](repeating: 0, count: chunk)
        var offset = start
        while offset < limit {
            let count = min(chunk, limit - offset)
            text.getCharacters(&buffer, range: NSRange(location: offset, length: count))
            for i in 0..<count {
                let ch = buffer[i]
                if inString {
                    if escaped { escaped = false }
                    else if ch == 92 { escaped = true }
                    else if ch == 34 { inString = false }
                    continue
                }
                if ch == 34 { inString = true; continue }
                if ch == open {
                    depth += 1
                } else if ch == close {
                    depth -= 1
                    if depth == 0 { return offset + i }
                }
            }
            offset += count
        }
        return nil
    }

    private static func localBackwardBracketMatch(
        in text: NSString,
        from start: Int,
        open: unichar,
        close: unichar,
        maxScan: Int
    ) -> Int? {
        let lowerBound = max(0, start - maxScan)
        var depth = 0
        var inString = false
        let chunk = 4_096
        var buffer = [unichar](repeating: 0, count: chunk)
        var end = start + 1
        while end > lowerBound {
            let count = min(chunk, end - lowerBound)
            let chunkStart = end - count
            text.getCharacters(&buffer, range: NSRange(location: chunkStart, length: count))
            var i = count - 1
            while i >= 0 {
                let ch = buffer[i]
                if ch == 34 {
                    let absPos = chunkStart + i
                    var backslashes = 0
                    var probe = absPos - 1
                    while probe >= lowerBound, text.character(at: probe) == 92 {
                        backslashes += 1
                        probe -= 1
                    }
                    if backslashes % 2 == 0 { inString.toggle() }
                } else if !inString {
                    if ch == close {
                        depth += 1
                    } else if ch == open {
                        depth -= 1
                        if depth == 0 { return chunkStart + i }
                    }
                }
                i -= 1
            }
            end = chunkStart
        }
        return nil
    }
}
