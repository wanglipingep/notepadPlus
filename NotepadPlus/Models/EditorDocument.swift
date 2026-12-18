import Foundation
import Combine

enum DocumentEncoding: String, CaseIterable, Codable, Identifiable {
    case utf8
    case utf16
    case utf16LittleEndian
    case utf16BigEndian
    case isoLatin1

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .utf8: "UTF-8"
        case .utf16: "UTF-16"
        case .utf16LittleEndian: "UTF-16 LE"
        case .utf16BigEndian: "UTF-16 BE"
        case .isoLatin1: "ISO-8859-1"
        }
    }

    var stringEncoding: String.Encoding {
        switch self {
        case .utf8: .utf8
        case .utf16: .utf16
        case .utf16LittleEndian: .utf16LittleEndian
        case .utf16BigEndian: .utf16BigEndian
        case .isoLatin1: .isoLatin1
        }
    }
}

enum LineEnding: String, CaseIterable, Codable, Identifiable {
    case lf
    case crlf
    case cr

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .lf: "Unix (LF)"
        case .crlf: "Windows (CR LF)"
        case .cr: "Classic Mac (CR)"
        }
    }

    var sequence: String {
        switch self {
        case .lf: "\n"
        case .crlf: "\r\n"
        case .cr: "\r"
        }
    }

    static func detect(in text: String) -> LineEnding {
        var copy = text
        copy.makeContiguousUTF8()
        var detected: LineEnding = .lf
        copy.utf8.withContiguousStorageIfAvailable { bytes in
            let count = bytes.count
            var i = 0
            while i < count {
                if bytes[i] == 0x0D {
                    if i + 1 < count, bytes[i + 1] == 0x0A {
                        detected = .crlf
                        return
                    }
                    detected = .cr
                }
                i += 1
            }
        }
        return detected
    }
}

final class EditorDocument: ObservableObject, Identifiable {
    /// Low-frequency metadata observed by tabs and sidebar rows so typing and
    /// selection changes never trigger tab-strip or sidebar re-renders.
    final class ChromeState: ObservableObject {
        @Published var title: String
        @Published var isDirty: Bool
        @Published var isPinned: Bool
        @Published var language: SyntaxLanguage
        @Published var fileURL: URL?
        @Published var fileAccessError: String?
        @Published var groupID: UUID?
        @Published var isOpenInTabs: Bool
        @Published var isReadOnly: Bool
        @Published var isMonitoringTail: Bool

        init(
            title: String,
            isDirty: Bool,
            isPinned: Bool,
            language: SyntaxLanguage,
            fileURL: URL?,
            fileAccessError: String?,
            groupID: UUID?,
            isOpenInTabs: Bool,
            isReadOnly: Bool = false,
            isMonitoringTail: Bool = false
        ) {
            self.title = title
            self.isDirty = isDirty
            self.isPinned = isPinned
            self.language = language
            self.fileURL = fileURL
            self.fileAccessError = fileAccessError
            self.groupID = groupID
            self.isOpenInTabs = isOpenInTabs
            self.isReadOnly = isReadOnly
            self.isMonitoringTail = isMonitoringTail
        }
    }

    /// Caret/selection lives outside the document's own publisher: every
    /// click or arrow key would otherwise re-render the whole editor screen
    /// (find bar, bottom panel, status bar). Only views wrapped in
    /// `CaretObserver` refresh on selection changes.
    final class CaretState: ObservableObject {
        @Published var selection: NSRange

        init(selection: NSRange) {
            self.selection = selection
        }
    }

    let id: UUID
    let chrome: ChromeState
    let caret: CaretState

    @Published var title: String {
        didSet { if chrome.title != title { chrome.title = title } }
    }
    @Published var content: String {
        didSet {
            contentRevision &+= 1
            if !isApplyingEditorEdit {
                lastEditorSourceToken = 0
            }
            cachedLineIndexRevision = nil
            cachedLineIndex = nil
            guard !isApplyingExternalChange, fileAccessError == nil else { return }
            if !isDirty { isDirty = true }
        }
    }
    /// Monotonic content generation used by the UIKit editor bridge. It lets
    /// selection-only SwiftUI updates skip an O(n) whole-document comparison.
    private(set) var contentRevision: UInt = 0
    /// Non-zero when the latest content update came directly from the live
    /// UIKit editor; lets `updateUIView` skip O(n) whole-text equality checks.
    private(set) var lastEditorSourceToken: UInt = 0
    private var isApplyingEditorEdit = false
    /// True when a large inactive file deferred disk reading until first view.
    var needsDeferredDiskLoad = false
    @Published var isLoadingFromDisk = false

    @Published var fileURL: URL? {
        didSet { if chrome.fileURL != fileURL { chrome.fileURL = fileURL } }
    }
    /// Keep inaccessible files in their original tabs/groups without treating
    /// an unloaded buffer as an empty, writable document.
    @Published var fileAccessError: String? {
        didSet { if chrome.fileAccessError != fileAccessError { chrome.fileAccessError = fileAccessError } }
    }
    var securityScopedBookmark: Data?
    @Published var isDirty: Bool {
        didSet { if chrome.isDirty != isDirty { chrome.isDirty = isDirty } }
    }
    var selection: NSRange {
        get { caret.selection }
        set { if caret.selection != newValue { caret.selection = newValue } }
    }
    // Kept with the document itself so tab switches can read the latest
    // viewport even when the workspace does not publish every scroll event.
    var scrollOffset: CGPoint = .zero
    var markdownScrollPosition: MarkdownScrollPosition?
    @Published var bookmarks: Set<Int>
    @Published var groupID: UUID? {
        didSet { if chrome.groupID != groupID { chrome.groupID = groupID } }
    }
    @Published var isPinned: Bool {
        didSet { if chrome.isPinned != isPinned { chrome.isPinned = isPinned } }
    }
    /// When false the document stays in 文档导航 but is hidden from the tab strip.
    @Published var isOpenInTabs: Bool {
        didSet { if chrome.isOpenInTabs != isOpenInTabs { chrome.isOpenInTabs = isOpenInTabs } }
    }
    /// Protects the buffer from accidental edits while still allowing copy/find/fold.
    @Published var isReadOnly: Bool {
        didSet { if chrome.isReadOnly != isReadOnly { chrome.isReadOnly = isReadOnly } }
    }
    /// Live log monitoring (`tail -f`): silently reloads disk changes and scrolls to end.
    @Published var isMonitoringTail: Bool {
        didSet { if chrome.isMonitoringTail != isMonitoringTail { chrome.isMonitoringTail = isMonitoringTail } }
    }
    @Published var language: SyntaxLanguage {
        didSet { if chrome.language != language { chrome.language = language } }
    }
    @Published var encoding: DocumentEncoding {
        didSet {
            guard !isApplyingExternalChange, fileAccessError == nil else { return }
            if !isDirty { isDirty = true }
        }
    }
    @Published var lineEnding: LineEnding {
        didSet {
            guard !isApplyingExternalChange, fileAccessError == nil else { return }
            if !isDirty { isDirty = true }
        }
    }

    // Derived text metrics are keyed by `contentRevision` and share a single
    // UTF-8 line-start index so line count, status bar line/column, Go To Line
    // and bookmark snippets never scan the document more than once per edit.
    private var cachedLineIndexRevision: UInt?
    private var cachedLineIndex: LineStartIndex?
    private var cachedDetailStatisticsRevision: UInt?
    private var cachedWordCount = 0
    private var cachedCharacterCount = 0
    private var cachedByteCount = 0

    private var isApplyingExternalChange = false

    func applyEditorEdit(_ newContent: String, sourceToken: UInt) {
        isApplyingEditorEdit = true
        lastEditorSourceToken = sourceToken
        content = newContent
        isApplyingEditorEdit = false
    }

    private func ensureLineIndex() -> LineStartIndex {
        if cachedLineIndexRevision == contentRevision, let cachedLineIndex {
            return cachedLineIndex
        }
        let built = LineStartIndex(text: content)
        cachedLineIndex = built
        cachedLineIndexRevision = contentRevision
        return built
    }

    var utf16Length: Int {
        ensureLineIndex().utf16Length
    }

    private func refreshDetailStatisticsIfNeeded() {
        guard cachedDetailStatisticsRevision != contentRevision else { return }
        cachedWordCount = TextStatistics.wordCount(in: content)
        cachedCharacterCount = TextStatistics.characterCount(in: content)
        cachedByteCount = TextStatistics.byteCount(in: content)
        cachedDetailStatisticsRevision = contentRevision
    }

    var lineCount: Int {
        ensureLineIndex().lineCount
    }

    var wordCount: Int {
        refreshDetailStatisticsIfNeeded()
        return cachedWordCount
    }

    var characterCount: Int {
        refreshDetailStatisticsIfNeeded()
        return cachedCharacterCount
    }

    var byteCount: Int {
        refreshDetailStatisticsIfNeeded()
        return cachedByteCount
    }

    func lineAndColumn(atUTF16Location location: Int) -> (line: Int, column: Int) {
        ensureLineIndex().lineAndColumn(atUTF16Location: location)
    }

    /// O(1) line text lookup for BookmarkPanel and navigation previews without
    /// splitting the entire document into an array of lines.
    func lineSnippet(atLine oneBasedLine: Int, maxUTF16Length: Int = 240) -> String {
        let index = ensureLineIndex()
        let zeroBased = oneBasedLine - 1
        guard zeroBased >= 0, zeroBased < index.starts.count else { return "" }
        let range = index.fullLineRange(atZeroBasedLine: zeroBased)
        guard range.length > 0 else { return "" }
        let nsText = content as NSString
        let clipped = NSRange(location: range.location, length: min(range.length, maxUTF16Length))
        return nsText.substring(with: clipped).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True once the user explicitly chooses a language in the status bar so
    /// content-based auto-detection does not override their choice.
    var hasManualLanguageSelection = false

    func autoDetectLanguageFromContentIfNeeded() {
        guard language == .plainText, !hasManualLanguageSelection else { return }
        if let detected = SyntaxLanguage.detectFromContent(content) {
            language = detected
        }
    }

    init(
        id: UUID = UUID(),
        title: String,
        content: String = "",
        fileURL: URL? = nil,
        isDirty: Bool = false,
        selection: NSRange = NSRange(location: 0, length: 0),
        bookmarks: Set<Int> = [],
        groupID: UUID? = nil,
        isPinned: Bool = false,
        isOpenInTabs: Bool = true,
        isReadOnly: Bool = false,
        isMonitoringTail: Bool = false,
        language: SyntaxLanguage? = nil,
        encoding: DocumentEncoding = .utf8,
        lineEnding: LineEnding = .lf
    ) {
        var resolvedLanguage = language ?? SyntaxLanguage.detect(filename: title)
        if resolvedLanguage == .plainText, language == nil, !content.isEmpty,
           let sniffed = SyntaxLanguage.detectFromContent(content) {
            resolvedLanguage = sniffed
        }
        self.id = id
        self.chrome = ChromeState(
            title: title,
            isDirty: isDirty,
            isPinned: isPinned,
            language: resolvedLanguage,
            fileURL: fileURL,
            fileAccessError: nil,
            groupID: groupID,
            isOpenInTabs: isOpenInTabs,
            isReadOnly: isReadOnly,
            isMonitoringTail: isMonitoringTail
        )
        self.caret = CaretState(selection: selection)
        self.title = title
        self.content = content
        self.fileURL = fileURL
        self.isDirty = isDirty
        self.bookmarks = bookmarks
        self.groupID = groupID
        self.isPinned = isPinned
        self.isOpenInTabs = isOpenInTabs
        self.isReadOnly = isReadOnly
        self.isMonitoringTail = isMonitoringTail
        self.language = resolvedLanguage
        self.encoding = encoding
        self.lineEnding = lineEnding
    }

    var textForSaving: String {
        guard lineEnding != .lf else { return content }
        return content.replacingOccurrences(of: "\n", with: lineEnding.sequence)
    }

    func updateFromDisk(_ newContent: String) {
        isApplyingExternalChange = true
        lastEditorSourceToken = 0
        needsDeferredDiskLoad = false
        isLoadingFromDisk = false
        // Always bump the revision, even when the decoded string equals the
        // in-memory buffer. External reloads must force the UIKit bridge to
        // re-read the binding; skipping that left the old TextView text on
        // screen while the model looked “up to date”.
        if content == newContent {
            contentRevision &+= 1
            objectWillChange.send()
        } else {
            content = newContent
        }
        isApplyingExternalChange = false
        isDirty = false
        autoDetectLanguageFromContentIfNeeded()
    }

    /// Apply encoding / line-ending metadata from disk without marking dirty
    /// or scheduling autosave side-effects mid-reload.
    func applyDiskMetadata(encoding: DocumentEncoding, lineEnding: LineEnding) {
        isApplyingExternalChange = true
        self.encoding = encoding
        self.lineEnding = lineEnding
        isApplyingExternalChange = false
    }

    func markSaved(at url: URL? = nil) {
        if let url {
            fileURL = url
            title = url.lastPathComponent
            language = SyntaxLanguage.detect(filename: title)
        }
        isDirty = false
    }

    var currentLine: Int {
        lineAndColumn(atUTF16Location: selection.location).line
    }

    func toggleBookmark() {
        let line = currentLine
        if bookmarks.contains(line) {
            bookmarks.remove(line)
        } else {
            bookmarks.insert(line)
        }
    }

    func goToLine(_ requestedLine: Int) {
        // Reuse the revision-keyed line-start index instead of walking every
        // preceding line. This keeps Go To Line responsive in multi-megabyte
        // documents, including when the requested line is near EOF.
        let index = ensureLineIndex()
        let target = max(1, min(requestedLine, index.starts.count))
        let range = index.fullLineRange(atZeroBasedLine: target - 1)
        let nsText = content as NSString
        var length = range.length
        while length > 0 {
            let ch = nsText.character(at: range.location + length - 1)
            if ch == 10 || ch == 13 { length -= 1 } else { break }
        }
        selection = NSRange(location: range.location, length: length)
    }

    func goToAdjacentBookmark(forward: Bool) {
        let ordered = bookmarks.sorted()
        guard !ordered.isEmpty else { return }
        let destination: Int
        if forward {
            destination = ordered.first(where: { $0 > currentLine }) ?? ordered[0]
        } else {
            destination = ordered.last(where: { $0 < currentLine }) ?? ordered[ordered.count - 1]
        }
        goToLine(destination)
    }
}

extension EditorDocument {
    struct DecodedFile {
        let text: String
        let encoding: DocumentEncoding
        let lineEnding: LineEnding
    }

    static func decode(_ data: Data) throws -> DecodedFile {
        let candidates: [(DocumentEncoding, String.Encoding)] = [
            (.utf8, .utf8),
            (.utf16, .utf16),
            (.utf16LittleEndian, .utf16LittleEndian),
            (.utf16BigEndian, .utf16BigEndian),
            (.isoLatin1, .isoLatin1)
        ]

        for (documentEncoding, stringEncoding) in candidates {
            if let raw = String(data: data, encoding: stringEncoding) {
                let ending = LineEnding.detect(in: raw)
                // Most source files already use LF. Avoid allocating one or
                // two complete replacement strings on that hot path; this is
                // noticeable when opening multi-megabyte documents.
                let normalized: String
                if ending != .lf {
                    normalized = raw
                        .replacingOccurrences(of: "\r\n", with: "\n")
                        .replacingOccurrences(of: "\r", with: "\n")
                } else {
                    normalized = raw
                }
                return DecodedFile(text: normalized, encoding: documentEncoding, lineEnding: ending)
            }
        }

        throw CocoaError(.fileReadInapplicableStringEncoding)
    }
}
