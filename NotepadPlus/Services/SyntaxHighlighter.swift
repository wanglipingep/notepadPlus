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
            add(#"(?m)^#{1,6}\s.*$"#, role: .keyword)
            add(#"`{1,3}[^`]+`{1,3}"#, role: .string)
            add(#"\*\*[^*]+\*\*|__[^_]+__"#, role: .type)
            add(#"(?m)^>\s.*$"#, role: .comment)
        case .json, .jsonc:
            add(#""(?:\\.|[^"\\])*""#, role: .string)
            // Re-apply keys after strings so keys retain their distinct color.
            add(#""(?:\\.|[^"\\])*"(?=\s*:)"#, role: .tag)
            add(#"\b(?:true|false|null)\b"#, role: .keyword)
            add(#"//.*?$|/\*[\s\S]*?\*/"#, role: .comment, options: .anchorsMatchLines)
        case .toml, .python, .shell, .yaml:
            add(#""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"#, role: .string)
            add(#"(?m)#.*$"#, role: .comment)
        case .plainText:
            add(#"(?m)#.*$"#, role: .comment)
            add(#"//.*?$|/\*[\s\S]*?\*/"#, role: .comment, options: .anchorsMatchLines)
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

        if let rules = compiledRulesByLanguage[language], !rules.isEmpty {
            for rule in rules {
                let color = rule.role.color(in: palette)
                rule.regex.enumerateMatches(in: source, options: [], range: effectiveRange) { result, _, _ in
                    guard let result, result.range.length > 0 else { return }
                    storage.addAttribute(.foregroundColor, value: color, range: result.range)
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

    /// Highlights the matching delimiter by updating only the previously
    /// highlighted pair and the new pair in `NSTextStorage`, scanning locally
    /// from the caret for large buffers so cursor movement stays instant.
    @discardableResult
    static func highlightMatchingBrackets(
        in textView: UITextView,
        selection: NSRange,
        palette: EditorPalette,
        clearing previousRanges: [NSRange] = []
    ) -> [NSRange] {
        let storage = textView.textStorage
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length > 0 else { return [] }

        let text = storage.string as NSString
        let length = text.length
        let opening: [unichar: unichar] = [123: 125, 91: 93, 40: 41]
        let closing: [unichar: unichar] = [125: 123, 93: 91, 41: 40]

        var candidate: Int?
        var candidateChar: unichar = 0
        for position in [selection.location, selection.location - 1] where position >= 0 && position < length {
            let value = text.character(at: position)
            if opening[value] != nil || closing[value] != nil {
                candidate = position
                candidateChar = value
                break
            }
        }

        var matchPair: (NSRange, NSRange)?
        if let candidate {
            let matchLocation: Int?
            if length <= 65_536 {
                matchLocation = lexicalBracketMatch(in: text, candidate: candidate, opening: opening, closing: closing)
            } else if let targetClose = opening[candidateChar] {
                matchLocation = localForwardBracketMatch(
                    in: text,
                    from: candidate,
                    open: candidateChar,
                    close: targetClose,
                    maxScan: 200_000
                )
            } else if let targetOpen = closing[candidateChar] {
                matchLocation = localBackwardBracketMatch(
                    in: text,
                    from: candidate,
                    open: targetOpen,
                    close: candidateChar,
                    maxScan: 200_000
                )
            } else {
                matchLocation = nil
            }

            if let matchLocation {
                matchPair = (
                    NSRange(location: candidate, length: 1),
                    NSRange(location: matchLocation, length: 1)
                )
            }
        }

        // Fast path: nothing to clear and no bracket adjacent to the caret.
        if previousRanges.isEmpty && matchPair == nil {
            return []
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
        if let (first, second) = matchPair {
            let highlight = palette.type.withAlphaComponent(0.24)
            let attrs: [NSAttributedString.Key: Any] = [
                .backgroundColor: highlight,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
            storage.addAttributes(attrs, range: first)
            storage.addAttributes(attrs, range: second)
            applied = [first, second]
        }
        storage.endEditing()
        if textView.contentOffset != savedOffset {
            textView.setContentOffset(savedOffset, animated: false)
        }
        editor?.endPreservingViewport(.highlight)
        return applied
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
