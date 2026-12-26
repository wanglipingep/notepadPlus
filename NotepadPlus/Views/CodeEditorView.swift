import SwiftUI
import UIKit

private enum EditorPerformance {
    /// Syntax colouring, bracket matching and JSON folding are deliberately
    /// deferred for very large documents. TextKit can display and select the
    /// raw text immediately, which is the same responsiveness users expect
    /// from Notepad++ when opening a large file.
    static let deferredProcessingUTF16Length = LargeFilePolicy.largeUTF16Threshold
    /// Scintilla's Select All only stores two offsets and repaints the visible
    /// lines. Asking UITextView to select a longer range forces TextKit to
    /// build selection geometry for every glyph, which is the hitch users
    /// still feel on ordinary documents well below the large-file threshold.
    static let virtualSelectAllUTF16Length = LargeFilePolicy.virtualSelectAllUTF16Threshold
}

/// Hosts the active `LineNumberTextView` and caches recently visited tabs in an
/// LRU pool so switching back to a large document is instant and preserves its
/// TextKit glyph cache, line-number cache, fold state and native undo stack.
final class EditorHostView: UIView {
    private(set) var activeTextView: LineNumberTextView?
    let verticalScrollbar = EditorVerticalScrollbar()

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(verticalScrollbar)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        addSubview(verticalScrollbar)
    }

    func attach(_ textView: LineNumberTextView) {
        if activeTextView === textView, textView.superview === self {
            verticalScrollbar.attach(to: textView)
            bringSubviewToFront(verticalScrollbar)
            return
        }
        if let current = activeTextView, current !== textView, current.superview === self {
            current.onViewportMetricsChanged = nil
            current.removeFromSuperview()
        }
        textView.showsVerticalScrollIndicator = false
        textView.frame = bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if textView.superview !== self {
            insertSubview(textView, belowSubview: verticalScrollbar)
        }
        activeTextView = textView
        verticalScrollbar.attach(to: textView)
        bringSubviewToFront(verticalScrollbar)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let activeTextView, activeTextView.frame != bounds {
            activeTextView.frame = bounds
        }
        let barWidth: CGFloat = EditorVerticalScrollbar.trackWidth
        let barFrame = CGRect(
            x: max(0, bounds.width - barWidth),
            y: 0,
            width: barWidth,
            height: bounds.height
        )
        if verticalScrollbar.frame != barFrame {
            verticalScrollbar.frame = barFrame
        }
        bringSubviewToFront(verticalScrollbar)
        verticalScrollbar.syncFromTextView()
    }
}

/// Native-feeling, deterministic vertical scrollbar hosted as a sibling of
/// `LineNumberTextView`. Mac Catalyst's internal `_UIScrollViewScrollIndicator`
/// frequently drops thumb-drag tracking when `UITextView` uses
/// `allowsNonContiguousLayout` on multi-megabyte documents; this view keeps
/// 1:1 tracking from line 1 to EOF in a single drag with zero dropped grabs.
final class EditorVerticalScrollbar: UIView {
    static let trackWidth: CGFloat = 14
    private weak var textView: LineNumberTextView?
    private let trackLayer = CALayer()
    private let thumbLayer = CALayer()
    private var isHovered = false
    private var isDragging = false
    private var dragGrabOffsetY: CGFloat = 0
    private var dragLockedMaxOffsetY: CGFloat = 0
    private var isDarkAppearance = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isExclusiveTouch = true

        trackLayer.opacity = 0
        layer.addSublayer(trackLayer)
        layer.addSublayer(thumbLayer)

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
        addGestureRecognizer(hover)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(to textView: LineNumberTextView) {
        self.textView = textView
        textView.showsVerticalScrollIndicator = false
        textView.onViewportMetricsChanged = { [weak self] in
            self?.syncFromTextView()
        }
        updatePalette(isDark: textView.traitCollection.userInterfaceStyle == .dark
            || textView.editorPalette.background.isDarkColor)
        syncFromTextView()
    }

    func updatePalette(isDark: Bool) {
        isDarkAppearance = isDark
        applyColors(animated: false)
    }

    private func applyColors(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        let active = isHovered || isDragging
        if isDarkAppearance {
            trackLayer.backgroundColor = UIColor.white.withAlphaComponent(0.06).cgColor
            let alpha: CGFloat = isDragging ? 0.68 : (isHovered ? 0.52 : 0.34)
            thumbLayer.backgroundColor = UIColor.white.withAlphaComponent(alpha).cgColor
        } else {
            trackLayer.backgroundColor = UIColor.black.withAlphaComponent(0.05).cgColor
            let alpha: CGFloat = isDragging ? 0.60 : (isHovered ? 0.45 : 0.28)
            thumbLayer.backgroundColor = UIColor.black.withAlphaComponent(alpha).cgColor
        }
        trackLayer.opacity = active ? 1 : 0
        CATransaction.commit()
    }

    func syncFromTextView() {
        guard let textView, !isDragging else { return }
        let viewHeight = bounds.height
        guard viewHeight > 24 else {
            thumbLayer.isHidden = true
            return
        }
        let contentHeight = max(textView.contentSize.height, textView.estimatedStableContentHeight)
        let inset = textView.adjustedContentInset
        let minY = -inset.top
        let maxY = max(minY, contentHeight - textView.bounds.height + inset.bottom)
        let scrollable = maxY - minY
        guard scrollable > 1 else {
            thumbLayer.isHidden = true
            trackLayer.opacity = 0
            return
        }
        thumbLayer.isHidden = false
        let fraction = min(1, max(0, (textView.contentOffset.y - minY) / scrollable))
        layoutThumb(fraction: fraction, viewHeight: viewHeight, contentHeight: contentHeight)
    }

    private func layoutThumb(fraction: CGFloat, viewHeight: CGFloat, contentHeight: CGFloat) {
        let paddingV: CGFloat = 3
        let trackHeight = max(1, viewHeight - paddingV * 2)
        let ratio = min(1, max(0.02, viewHeight / max(contentHeight, 1)))
        let thumbHeight = min(trackHeight, max(36, trackHeight * ratio))
        let travel = max(0, trackHeight - thumbHeight)
        let thumbY = paddingV + travel * fraction
        let thumbW: CGFloat = (isHovered || isDragging) ? 9 : 7
        let thumbX = bounds.width - thumbW - 2.5

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.frame = bounds
        thumbLayer.frame = CGRect(x: thumbX, y: thumbY, width: thumbW, height: thumbHeight)
        thumbLayer.cornerRadius = thumbW / 2
        CATransaction.commit()
    }

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            if !isHovered {
                isHovered = true
                applyColors(animated: true)
                syncFromTextView()
            }
        default:
            if isHovered {
                isHovered = false
                applyColors(animated: true)
                syncFromTextView()
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let textView, !thumbLayer.isHidden else { return }
        let y = touch.location(in: self).y
        textView.clearAllViewportHolds()
        textView.isUserDraggingScrollbar = true
        let contentHeight = max(textView.contentSize.height, textView.estimatedStableContentHeight)
        let inset = textView.adjustedContentInset
        dragLockedMaxOffsetY = max(-inset.top, contentHeight - textView.bounds.height + inset.bottom)
        isDragging = true
        applyColors(animated: true)

        let thumbFrame = thumbLayer.frame
        let expandedThumb = thumbFrame.insetBy(dx: -4, dy: -6)
        if expandedThumb.contains(CGPoint(x: thumbFrame.midX, y: y)) {
            dragGrabOffsetY = y - thumbFrame.minY
        } else {
            // Jump straight to clicked spot and keep dragging seamlessly.
            dragGrabOffsetY = thumbFrame.height / 2
            applyDrag(atY: y)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isDragging, let touch = touches.first else { return }
        applyDrag(atY: touch.location(in: self).y)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishDrag()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishDrag()
    }

    private func applyDrag(atY y: CGFloat) {
        guard let textView else { return }
        let viewHeight = bounds.height
        let paddingV: CGFloat = 3
        let trackHeight = max(1, viewHeight - paddingV * 2)
        let thumbHeight = max(36, thumbLayer.frame.height)
        let travel = max(1, trackHeight - thumbHeight)
        let top = min(max(y - dragGrabOffsetY, paddingV), paddingV + travel)
        let fraction = min(1, max(0, (top - paddingV) / travel))

        let inset = textView.adjustedContentInset
        let minY = -inset.top
        let contentHeight = max(textView.contentSize.height, textView.estimatedStableContentHeight)
        let maxY = max(dragLockedMaxOffsetY, max(minY, contentHeight - textView.bounds.height + inset.bottom))
        let targetY = minY + (maxY - minY) * fraction

        if textView.contentSize.height < contentHeight {
            textView.contentSize = CGSize(width: textView.contentSize.width, height: contentHeight)
        }
        layoutThumb(fraction: fraction, viewHeight: viewHeight, contentHeight: contentHeight)
        textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: targetY), animated: false)
    }

    private func finishDrag() {
        guard isDragging else { return }
        isDragging = false
        if let textView {
            textView.isUserDraggingScrollbar = false
            textView.refreshVisibleOverlays()
            textView.contentOffsetDidChange?(textView.contentOffset)
        }
        applyColors(animated: true)
        syncFromTextView()
    }
}

private extension UIColor {
    var isDarkColor: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if getRed(&r, green: &g, blue: &b, alpha: &a) {
            return (0.299 * r + 0.587 * g + 0.114 * b) < 0.5
        }
        return true
    }
}

private final class EditorTextViewPool {
    static let shared = EditorTextViewPool()

    private struct Entry {
        let documentID: UUID
        let textView: LineNumberTextView
        var contentRevision: UInt
        var contentOffset: CGPoint
        var utf16Length: Int
    }

    private var entries: [Entry] = []
    private let maxViews = 6
    private let maxPooledUTF16 = 30_000_000

    func checkout(for documentID: UUID) -> (textView: LineNumberTextView, contentRevision: UInt, contentOffset: CGPoint)? {
        guard let index = entries.firstIndex(where: { $0.documentID == documentID && $0.textView.superview == nil }) else {
            return nil
        }
        let entry = entries.remove(at: index)
        return (entry.textView, entry.contentRevision, entry.contentOffset)
    }

    func park(_ textView: LineNumberTextView, for documentID: UUID, contentRevision: UInt, contentOffset: CGPoint) {
        let length = textView.textStorage.length
        entries.removeAll { $0.textView === textView || $0.documentID == documentID }
        guard length <= maxPooledUTF16 else { return }
        entries.append(Entry(
            documentID: documentID,
            textView: textView,
            contentRevision: contentRevision,
            contentOffset: contentOffset,
            utf16Length: length
        ))
        trim()
    }

    func evict(documentID: UUID) {
        entries.removeAll { $0.documentID == documentID }
    }

    private func trim() {
        var total = entries.reduce(0) { $0 + $1.utf16Length }
        while entries.count > maxViews || total > maxPooledUTF16 {
            let removed = entries.removeFirst()
            total -= removed.utf16Length
        }
    }
}

struct CodeEditorView: UIViewRepresentable {
    @Binding var text: String
    let contentRevision: UInt
    var contentSourceToken: UInt = 0
    var onEditorTextCommit: ((String, UInt) -> Void)? = nil
    @Binding var selection: NSRange

    let documentID: UUID
    let scrollOffset: CGPoint
    let onScrollOffsetChange: (CGPoint) -> Void
    let language: SyntaxLanguage
    @ObservedObject var preferences: EditorPreferences
    let onTextChange: () -> Void
    let onJSONFormattingError: (String) -> Void
    var markdownScrollPosition: MarkdownScrollPosition? = nil
    var onMarkdownScroll: ((MarkdownScrollPosition) -> Void)? = nil
    /// Used by the editor context menu checkmark for Markdown preview.
    var isMarkdownPreviewPresented: Bool = false
    /// Prevents accidental edits while still allowing select/copy/search/fold.
    var isReadOnly: Bool = false
    /// Non-error feedback (formatted / already formatted / in progress).
    var onJSONNotice: (String) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    static func dismantleUIView(_ hostView: EditorHostView, coordinator: Coordinator) {
        // Tab switches or split toggles can dismantle the host before SwiftUI
        // delivers another update pass. Capture the final viewport and park
        // the underlying text view while the coordinator still knows its doc.
        coordinator.saveCurrentScrollOffset()
        coordinator.parkCurrentTextView()
    }

    func makeUIView(context: Context) -> EditorHostView {
        let hostView = EditorHostView()
        hostView.backgroundColor = .clear
        let textView = mountTextView(in: hostView, coordinator: context.coordinator)
        if let pending = SearchRevealStore.shared.consume(for: documentID) {
            DispatchQueue.main.async { [weak textView] in
                guard let textView else { return }
                let safe = NSIntersectionRange(
                    pending,
                    NSRange(location: 0, length: textView.textStorage.length)
                )
                textView.selectedRange = safe
                textView.scrollRangeToVisible(safe)
            }
        }
        return hostView
    }

    private func makeConfiguredTextView() -> LineNumberTextView {
        let textView = LineNumberTextView()
        textView.backgroundColor = .clear
        textView.autocapitalizationType = .none
        textView.autocorrectionType = .no
        textView.spellCheckingType = .no
        textView.smartDashesType = .no
        textView.smartQuotesType = .no
        textView.smartInsertDeleteType = .no
        textView.keyboardDismissMode = .interactive
        textView.allowsEditingTextAttributes = false
        return textView
    }

    @discardableResult
    private func mountTextView(in hostView: EditorHostView, coordinator: Coordinator) -> LineNumberTextView {
        let pooled = EditorTextViewPool.shared.checkout(for: documentID)
        let textView = pooled?.textView ?? makeConfiguredTextView()
        let isCacheHit = pooled != nil && pooled?.contentRevision == contentRevision

        #if targetEnvironment(macCatalyst)
        textView.closeCommandIsEnabled = preferences.shortcut(for: .closeDocument) == ShortcutAction.closeDocument.defaultBinding
        textView.onCloseDocumentCommand = {
            NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.closeActiveDocument)
        }
        textView.onFindCommand = {
            NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.find)
        }
        textView.onReplaceCommand = {
            NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.replace)
        }
        #endif

        let cachedOffset = isCacheHit ? pooled?.contentOffset : nil
        textView.delegate = coordinator
        hostView.attach(textView)

        // Configure TextKit's non-contiguous layout before inserting text.
        // On an LRU cache hit, `configure` only writes properties that actually
        // changed so TextKit's glyph cache and scroll offset stay intact.
        configure(textView)
        coordinator.markConfigurationApplied(for: textView)

        if !isCacheHit {
            textView.beginPreservingViewport(.restore)
            textView.clearVirtualSelection(notify: false)
            textView.clearMultiSelections()
            textView.clearColumnSelection()
            textView.text = text
            textView.invalidateLineNumberCache()
            if textView.jsonFoldingEnabled {
                textView.updateJSONFoldRegions()
            }
            textView.selectedRange = clamped(selection, forLength: textView.textStorage.length)
            coordinator.markContentApplied(contentRevision)
            coordinator.beginScrollRestoration()
            coordinator.attach(to: textView, documentID: documentID)
            coordinator.scheduleInitialHighlight(textView)
            let targetOffset = scrollOffset
            let targetDocID = documentID
            DispatchQueue.main.async { [weak textView, weak coordinator] in
                guard let textView, let coordinator, coordinator.documentID == targetDocID else { return }
                coordinator.restoreScrollOffset(targetOffset, in: textView)
            }
        } else {
            if let cachedOffset {
                textView.beginPreservingViewport(.restore)
                textView.restoreExactContentOffset(cachedOffset)
            }
            coordinator.markContentApplied(contentRevision)
            coordinator.attach(to: textView, documentID: documentID)
            let safeSel = clamped(selection, forLength: textView.textStorage.length)
            if textView.virtualSelectionRange != selection, textView.selectedRange != safeSel {
                textView.selectedRange = safeSel
            }
            coordinator.refreshHighlighting(textView, force: false)
            textView.refreshVisibleOverlays()
            if let cachedOffset {
                DispatchQueue.main.async { [weak textView] in
                    guard let textView else { return }
                    textView.restoreExactContentOffset(cachedOffset)
                    textView.endPreservingViewport(.restore)
                }
            }
        }
        return textView
    }

    func updateUIView(_ hostView: EditorHostView, context: Context) {
        let documentChanged = context.coordinator.documentID != documentID
        if documentChanged {
            context.coordinator.saveCurrentScrollOffset()
            context.coordinator.parkCurrentTextView()
            context.coordinator.parent = self
            mountTextView(in: hostView, coordinator: context.coordinator)
            return
        }

        context.coordinator.parent = self
        guard let textView = hostView.activeTextView else {
            mountTextView(in: hostView, coordinator: context.coordinator)
            return
        }

        #if targetEnvironment(macCatalyst)
        textView.closeCommandIsEnabled = preferences.shortcut(for: .closeDocument) == ShortcutAction.closeDocument.defaultBinding
        #endif

        let foldStyle = Self.foldStyle(for: language, utf16Length: textView.textStorage.length)
        if textView.codeFoldStyle != foldStyle {
            textView.codeFoldStyle = foldStyle
        }

        let receivedExternalText = context.coordinator.needsContentSync(
            for: contentRevision,
            sourceToken: contentSourceToken,
            documentChanged: false
        )
        if receivedExternalText {
            let previous = textView.selectedRange
            textView.beginPreservingViewport(.externalReload)
            textView.clearVirtualSelection(notify: false)
            textView.clearMultiSelections()
            textView.clearColumnSelection()
            textView.text = text
            textView.invalidateLineNumberCache()
            textView.updateJSONFoldRegions()
            textView.selectedRange = clamped(previous, forLength: textView.textStorage.length)
            context.coordinator.markContentApplied(contentRevision)
            textView.reapplyViewportAnchor()
            DispatchQueue.main.async { [weak textView] in
                textView?.reapplyViewportAnchor()
                textView?.endPreservingViewport(.externalReload)
            }
        }

        let hasVirtualSelection = textView.virtualSelectionRange == selection
        if textView.selectedRange != selection, !hasVirtualSelection, textView.markedTextRange == nil,
           !context.coordinator.hasPendingSelectionPublish,
           !context.coordinator.isApplyingSearchSelection {
            let targetSelection = clamped(selection, forLength: textView.textStorage.length)
            textView.selectedRange = targetSelection
            if targetSelection != context.coordinator.currentSearchHighlightRange {
                DispatchQueue.main.async { [weak textView] in
                    guard let textView, textView.selectedRange == targetSelection else { return }
                    textView.scrollRangeToVisible(targetSelection)
                }
            }
        }

        if context.coordinator.configurationNeedsUpdate(for: textView) {
            configure(textView)
            context.coordinator.markConfigurationApplied(for: textView)
        }
        context.coordinator.refreshHighlighting(textView, force: receivedExternalText)

        if isMarkdownPreviewPresented && !context.coordinator.wasMarkdownPreviewPresented {
            context.coordinator.wasMarkdownPreviewPresented = true
            DispatchQueue.main.async { [weak textView] in
                guard let textView else { return }
                onMarkdownScroll?(textView.markdownViewportPosition())
            }
        } else if !isMarkdownPreviewPresented {
            context.coordinator.wasMarkdownPreviewPresented = false
        }
    }

    private func configure(_ textView: LineNumberTextView) {
        // Allow TextKit to lay out only the visible portions of large
        // documents. This materially reduces the cost of a full-document
        // selection (Command+A) and of subsequent caret updates.
        textView.layoutManager.allowsNonContiguousLayout = true
        let palette = EditorPalette.resolve(
            appearance: preferences.appearance,
            traits: textView.traitCollection,
            customBackgroundHex: preferences.customBackgroundHex,
            customForegroundHex: preferences.customForegroundHex
        )
        textView.editorPalette = palette
        (textView.superview as? EditorHostView)?.verticalScrollbar.updatePalette(isDark: palette.background.isDarkColor)
        if textView.backgroundColor != palette.background {
            textView.backgroundColor = palette.background
        }
        // Reassigning `textColor` or `font` on a populated UITextView rewrites
        // attributes across the entire NSTextStorage and invalidates layout.
        // Guard against redundant writes so LRU cache hits stay instant.
        if textView.textColor != palette.foreground {
            textView.textColor = palette.foreground
        }
        textView.tintColor = UIColor(red: 0.36, green: 0.72, blue: 0.28, alpha: 1)
        let resolvedFont = UIFont(
            name: preferences.fontName,
            size: CGFloat(preferences.fontSize)
        ) ?? UIFont.monospacedSystemFont(
            ofSize: CGFloat(preferences.fontSize),
            weight: .regular
        )
        if textView.font != resolvedFont {
            textView.font = resolvedFont
        }
        textView.typingAttributes = [
            .font: resolvedFont,
            .foregroundColor: palette.foreground
        ]
        if textView.showLineNumbers != preferences.showLineNumbers {
            textView.showLineNumbers = preferences.showLineNumbers
        }
        if textView.showWhitespace != preferences.showWhitespace {
            textView.showWhitespace = preferences.showWhitespace
        }
        if textView.isEditable != !isReadOnly {
            textView.isEditable = !isReadOnly
        }
        let utf16Length = textView.textStorage.length > 0 ? textView.textStorage.length : text.utf16.count
        let tier = LargeFilePolicy.tier(byteCount: 0, utf16Length: utf16Length)
        let targetFoldStyle = Self.foldStyle(for: language, utf16Length: utf16Length, tier: tier)
        if textView.codeFoldStyle != targetFoldStyle {
            textView.codeFoldStyle = targetFoldStyle
        }
        let targetInset = UIEdgeInsets(
            top: 12,
            left: preferences.showLineNumbers ? textView.gutterWidth + 10 : 10,
            bottom: 24,
            right: 18
        )
        if textView.textContainerInset != targetInset {
            textView.textContainerInset = targetInset
        }

        // Mirror Notepad++ large-file shedding: huge buffers force unwrap so
        // TextKit does not pay for wrap layout on every edit.
        let wordWrap = preferences.wordWrap && !LargeFilePolicy.disablesWordWrap(tier)
        if wordWrap {
            let targetSize = CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
            if !textView.textContainer.widthTracksTextView {
                textView.textContainer.widthTracksTextView = true
            }
            if textView.textContainer.size != targetSize {
                textView.textContainer.size = targetSize
            }
            textView.alwaysBounceHorizontal = false
            textView.showsHorizontalScrollIndicator = false
        } else {
            let targetSize = CGSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
            if textView.textContainer.widthTracksTextView {
                textView.textContainer.widthTracksTextView = false
            }
            if textView.textContainer.size != targetSize {
                textView.textContainer.size = targetSize
            }
            textView.alwaysBounceHorizontal = true
            textView.showsHorizontalScrollIndicator = true
        }
        textView.keepsUnboundedContainerWidth = !wordWrap
    }

    private static func foldStyle(
        for language: SyntaxLanguage,
        utf16Length: Int,
        tier: LargeFilePolicy.Tier? = nil
    ) -> LineNumberTextView.CodeFoldStyle {
        let resolved = tier ?? LargeFilePolicy.tier(byteCount: 0, utf16Length: utf16Length)
        if LargeFilePolicy.disablesJSONFolding(resolved) { return .none }
        if language == .json { return .json }
        if BraceFolding.supports(language) { return .braces }
        return .none
    }

    private func clamped(_ range: NSRange, forLength length: Int) -> NSRange {
        let location = min(max(range.location, 0), length)
        let selectionLength = min(max(range.length, 0), length - location)
        return NSRange(location: location, length: selectionLength)
    }

    final class Coordinator: NSObject, UITextViewDelegate, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var parent: CodeEditorView
        private weak var textView: UITextView?
        private var commandObserver: NSObjectProtocol?
        private var documentActivationObserver: NSObjectProtocol?
        // Content revisions are cheaper and safer than comparing the entire
        // String on every SwiftUI selection update. The old text comparison
        // made Command-A on a large non-JSON file perform another O(n) pass
        // immediately after selecting it.
        private var lastHighlightedContentRevision: UInt?
        private var lastHighlightedRange: NSRange?
        private var lastLanguage: SyntaxLanguage?
        private var lastFontSize: Double?
        private var lastFontName: String?
        private var lastAppearance: EditorAppearance?
        private var lastCustomBackground: String?
        private var lastCustomForeground: String?
        private var appliedParagraphLineSpacing: Double?
        private var appliedParagraphAlignment: EditorTextAlignment?
        private weak var wheelZoomGesture: UIPanGestureRecognizer?
        private weak var pinchGesture: UIPinchGestureRecognizer?
        private weak var columnDragGesture: UIPanGestureRecognizer?
        private var columnAnchor = 0
        private var lastColumnDragLocation: Int?
        private var isUpdatingColumnSelection = false
        private var isUpdatingMultiSelection = false
        private var columnSelectionConversion: DispatchWorkItem?
        private var highlightWorkItem: DispatchWorkItem?
        private var viewportHighlightWorkItem: DispatchWorkItem?
        private var viewportHighlightHoldGeneration: UInt = 0
        private var scrollPollTimer: ForegroundTimer?
        fileprivate var documentID: UUID?
        fileprivate var wasMarkdownPreviewPresented = false
        private var isRestoringScrollOffset = false
        private var scrollRestorationToken = 0
        private var isSelectingAll = false
        private var configuredAppearance: EditorAppearance?
        private var configuredFontName: String?
        private var configuredFontSize: Double?
        private var configuredShowLineNumbers: Bool?
        private var configuredShowWhitespace: Bool?
        private var configuredWordWrap: Bool?
        private var configuredEffectiveWordWrap: Bool?
        private var configuredLineSpacing: Double?
        private var configuredTextAlignment: EditorTextAlignment?
        private var configuredCustomBackground: String?
        private var configuredCustomForeground: String?
        private var configuredUserInterfaceStyle: UIUserInterfaceStyle?
        private var configuredIsReadOnly: Bool?
        private var appliedContentRevision: UInt?
        private var internalContentChangePending = false
        private var lastCommittedLocalToken: UInt = 0
        private static var globalLocalEditToken: UInt = 0
        private var bracketHighlightRanges: [NSRange] = []
        private var lastPublishedBracketInfo: EditorBracketMatchInfo?
        private var searchHighlightRanges: [NSRange] = []
        private var appliedSearchHighlightRanges: [NSRange] = []
        private var lastSearchHighlightedRange: NSRange?
        private(set) var currentSearchHighlightRange: NSRange?
        private var appliedSmartHighlightRanges: [NSRange] = []
        private var smartHighlightTerm: String?
        private var smartHighlightWordOnly = false
        private var smartHighlightSourceRange: NSRange?
        private var lastSmartHighlightedRange: NSRange?
        private var smartHighlightWorkItem: DispatchWorkItem?
        private var searchSelectionObserver: NSObjectProtocol?
        private var searchHighlightsObserver: NSObjectProtocol?
        private var searchReplacementObserver: NSObjectProtocol?
        private var externalReloadObserver: NSObjectProtocol?
        private var tailReloadObserver: NSObjectProtocol?
        private(set) var isApplyingSearchSelection = false
        private var forceSearchReveal = false
        private var textEditGeneration: UInt = 0
        private var jsonFormatTask: Task<Void, Never>?
        private static var lastHandledRequestID: UUID?

        private static func nextLocalEditToken() -> UInt {
            globalLocalEditToken &+= 1
            if globalLocalEditToken == 0 { globalLocalEditToken = 1 }
            return globalLocalEditToken
        }

        init(parent: CodeEditorView) {
            self.parent = parent
        }

        private func effectiveWordWrap(for textView: UITextView) -> Bool {
            let len = textView.textStorage.length > 0 ? textView.textStorage.length : parent.text.utf16.count
            let tier = LargeFilePolicy.tier(byteCount: 0, utf16Length: len)
            return parent.preferences.wordWrap && !LargeFilePolicy.disablesWordWrap(tier)
        }

        func configurationNeedsUpdate(for textView: UITextView) -> Bool {
            configuredAppearance != parent.preferences.appearance
                || configuredFontName != parent.preferences.fontName
                || configuredFontSize != parent.preferences.fontSize
                || configuredShowLineNumbers != parent.preferences.showLineNumbers
                || configuredShowWhitespace != parent.preferences.showWhitespace
                || configuredWordWrap != parent.preferences.wordWrap
                || configuredEffectiveWordWrap != effectiveWordWrap(for: textView)
                || configuredLineSpacing != parent.preferences.lineSpacing
                || configuredTextAlignment != parent.preferences.textAlignment
                || configuredCustomBackground != parent.preferences.customBackgroundHex
                || configuredCustomForeground != parent.preferences.customForegroundHex
                || configuredUserInterfaceStyle != textView.traitCollection.userInterfaceStyle
                || configuredIsReadOnly != parent.isReadOnly
        }

        func markConfigurationApplied(for textView: UITextView) {
            configuredAppearance = parent.preferences.appearance
            configuredFontName = parent.preferences.fontName
            configuredFontSize = parent.preferences.fontSize
            configuredShowLineNumbers = parent.preferences.showLineNumbers
            configuredShowWhitespace = parent.preferences.showWhitespace
            configuredWordWrap = parent.preferences.wordWrap
            configuredEffectiveWordWrap = effectiveWordWrap(for: textView)
            configuredLineSpacing = parent.preferences.lineSpacing
            configuredTextAlignment = parent.preferences.textAlignment
            configuredCustomBackground = parent.preferences.customBackgroundHex
            configuredCustomForeground = parent.preferences.customForegroundHex
            configuredUserInterfaceStyle = textView.traitCollection.userInterfaceStyle
            configuredIsReadOnly = parent.isReadOnly
        }

        func markContentApplied(_ revision: UInt) {
            appliedContentRevision = revision
        }

        func needsContentSync(for revision: UInt, sourceToken: UInt, documentChanged: Bool) -> Bool {
            let revisionChanged = appliedContentRevision != revision
            guard revisionChanged else { return false }
            if documentChanged {
                internalContentChangePending = false
                return true
            }
            // Fast O(1) token check: avoids bridging and comparing the entire
            // multi-megabyte buffer on every keystroke.
            if sourceToken != 0, sourceToken == lastCommittedLocalToken {
                internalContentChangePending = false
                appliedContentRevision = revision
                return false
            }
            if internalContentChangePending {
                if let textView, textView.text == parent.text {
                    internalContentChangePending = false
                    appliedContentRevision = revision
                    return false
                }
                internalContentChangePending = false
                return true
            }
            return true
        }

        func parkCurrentTextView() {
            highlightWorkItem?.cancel()
            highlightWorkItem = nil
            viewportHighlightWorkItem?.cancel()
            viewportHighlightWorkItem = nil
            smartHighlightWorkItem?.cancel()
            smartHighlightWorkItem = nil
            viewportHighlightHoldGeneration &+= 1
            columnSelectionConversion?.cancel()
            columnSelectionConversion = nil
            pendingSelectionPublish?.cancel()
            pendingSelectionPublish = nil
            scrollPollTimer?.invalidate()
            scrollPollTimer = nil
            removeObservers()
            guard let editor = textView as? LineNumberTextView else { return }
            let offsetBeforePark = editor.contentOffset
            editor.clearAllViewportHolds()
            editor.setSearchHighlights([], current: nil)
            detachGestures(from: editor)
            editor.delegate = nil
            editor.onVirtualSelectionChanged = nil
            editor.contentOffsetDidChange = nil
            editor.columnTextDidChange = nil
            editor.onJSONFoldingChanged = nil
            if !appliedSearchHighlightRanges.isEmpty || !appliedSmartHighlightRanges.isEmpty || !bracketHighlightRanges.isEmpty {
                let storage = editor.textStorage
                let fullRange = NSRange(location: 0, length: storage.length)
                if fullRange.length > 0 {
                    storage.beginEditing()
                    for previous in appliedSearchHighlightRanges {
                        let safe = NSIntersectionRange(previous, fullRange)
                        if safe.length > 0 {
                            storage.removeAttribute(.backgroundColor, range: safe)
                            storage.removeAttribute(.underlineStyle, range: safe)
                            storage.removeAttribute(.underlineColor, range: safe)
                        }
                    }
                    for previous in appliedSmartHighlightRanges {
                        let safe = NSIntersectionRange(previous, fullRange)
                        if safe.length > 0 {
                            storage.removeAttribute(.backgroundColor, range: safe)
                        }
                    }
                    for previous in bracketHighlightRanges {
                        let safe = NSIntersectionRange(previous, fullRange)
                        if safe.length > 0 {
                            storage.removeAttribute(.backgroundColor, range: safe)
                            storage.removeAttribute(.underlineStyle, range: safe)
                        }
                    }
                    storage.endEditing()
                }
            }
            if let documentID {
                EditorTextViewPool.shared.park(
                    editor,
                    for: documentID,
                    contentRevision: appliedContentRevision ?? parent.contentRevision,
                    contentOffset: offsetBeforePark
                )
            }
            textView = nil
            lastHighlightedRange = nil
            lastSearchHighlightedRange = nil
            lastSmartHighlightedRange = nil
            smartHighlightTerm = nil
            smartHighlightSourceRange = nil
            lastHighlightedContentRevision = nil
            appliedSearchHighlightRanges.removeAll()
            appliedSmartHighlightRanges.removeAll()
            bracketHighlightRanges.removeAll()
            if lastPublishedBracketInfo != nil, let documentID {
                lastPublishedBracketInfo = nil
                NotificationCenter.default.post(
                    name: .editorBracketMatchChanged,
                    object: EditorBracketMatchUpdate(documentID: documentID, info: nil)
                )
            }
        }

        private func removeObservers() {
            if let markdownScrollObserver { NotificationCenter.default.removeObserver(markdownScrollObserver); self.markdownScrollObserver = nil }
            if let commandObserver { NotificationCenter.default.removeObserver(commandObserver); self.commandObserver = nil }
            if let documentActivationObserver { NotificationCenter.default.removeObserver(documentActivationObserver); self.documentActivationObserver = nil }
            if let searchSelectionObserver { NotificationCenter.default.removeObserver(searchSelectionObserver); self.searchSelectionObserver = nil }
            if let searchHighlightsObserver { NotificationCenter.default.removeObserver(searchHighlightsObserver); self.searchHighlightsObserver = nil }
            if let searchReplacementObserver { NotificationCenter.default.removeObserver(searchReplacementObserver); self.searchReplacementObserver = nil }
            if let externalReloadObserver { NotificationCenter.default.removeObserver(externalReloadObserver); self.externalReloadObserver = nil }
            if let tailReloadObserver { NotificationCenter.default.removeObserver(tailReloadObserver); self.tailReloadObserver = nil }
        }

        private func detachGestures(from textView: UITextView) {
            textView.panGestureRecognizer.removeTarget(self, action: #selector(handleEditorPan(_:)))
            if let wheelZoomGesture {
                textView.removeGestureRecognizer(wheelZoomGesture)
                self.wheelZoomGesture = nil
            }
            if let pinchGesture {
                textView.removeGestureRecognizer(pinchGesture)
                self.pinchGesture = nil
            }
            if let columnDragGesture {
                textView.removeGestureRecognizer(columnDragGesture)
                self.columnDragGesture = nil
            }
        }

        deinit {
            removeObservers()
            columnSelectionConversion?.cancel()
            highlightWorkItem?.cancel()
            viewportHighlightWorkItem?.cancel()
            smartHighlightWorkItem?.cancel()
            pendingSelectionPublish?.cancel()
            if let timer = scrollPollTimer {
                Task { @MainActor in timer.invalidate() }
            }
        }

        func attach(to textView: LineNumberTextView, documentID: UUID) {
            if let existing = self.textView, existing !== textView {
                detachGestures(from: existing)
            } else {
                detachGestures(from: textView)
            }
            removeObservers()
            self.textView = textView
            self.documentID = documentID
            self.lastReportedScrollOffset = nil
            self.lastColumnDragLocation = nil
            self.appliedParagraphLineSpacing = nil
            self.appliedParagraphAlignment = nil
            markdownScrollObserver = NotificationCenter.default.addObserver(
                forName: .markdownPreviewDidScroll, object: nil, queue: .main
            ) { [weak self] notification in
                guard let self, let request = notification.object as? MarkdownScrollRequest,
                      request.documentID == self.documentID, self.parent.onMarkdownScroll != nil else { return }
                self.applyMarkdownScroll(request.position)
            }
            textView.onVirtualSelectionChanged = { [weak self] selection in
                guard let self else { return }
                if let selection {
                    self.parent.selection = selection
                } else if let textView = self.textView {
                    self.parent.selection = textView.selectedRange
                }
            }
            textView.contentOffsetDidChange = { [weak self] offset in
                self?.textViewDidScroll(to: offset)
            }
            scrollPollTimer?.invalidate()
            scrollPollTimer = ForegroundTimer(interval: 0.25) { [weak self] in
                self?.pollScrollOffset()
            }
            textView.columnTextDidChange = { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.textViewDidChange(textView)
            }
            textView.onJSONFoldingChanged = { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.refreshHighlighting(textView, force: true)
            }
            textView.panGestureRecognizer.addTarget(self, action: #selector(handleEditorPan(_:)))
            commandObserver = NotificationCenter.default.addObserver(
                forName: .editorNativeAction,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let action = notification.object as? EditorNativeAction else { return }
                self?.perform(action, request: EditorNativeActionRequest(userInfo: notification.userInfo))
            }
            documentActivationObserver = NotificationCenter.default.addObserver(
                forName: .workspaceWillActivateDocument,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let self,
                      let outgoingID = notification.object as? UUID,
                      outgoingID == self.documentID
                else { return }
                self.saveCurrentScrollOffset()
            }

            searchSelectionObserver = NotificationCenter.default.addObserver(
                forName: .editorSearchRevealSelection,
                object: nil,
                queue: .main
            ) { [weak self, weak textView] notification in
                guard let self, let textView,
                      let request = notification.object as? SearchSelectionRequest,
                      request.documentID == self.documentID
                else { return }
                let fullRange = NSRange(location: 0, length: textView.textStorage.length)
                let safe = NSIntersectionRange(request.selection, fullRange)
                SearchRevealStore.shared.set(safe, for: request.documentID)
                _ = SearchRevealStore.shared.consume(for: request.documentID)
                self.currentSearchHighlightRange = safe
                self.isApplyingSearchSelection = true
                self.forceSearchReveal = true
                DispatchQueue.main.async {
                    if let editor = textView as? LineNumberTextView {
                        editor.revealRangeCentered(safe, selectingRange: true)
                    } else {
                        textView.selectedRange = safe
                        textView.scrollRangeToVisible(safe)
                    }
                    self.forceSearchReveal = false
                    self.isApplyingSearchSelection = false
                    self.applySearchHighlights(to: textView)
                }
            }
            searchHighlightsObserver = NotificationCenter.default.addObserver(
                forName: .editorSearchHighlightsChanged,
                object: nil,
                queue: .main
            ) { [weak self, weak textView] notification in
                guard let self, let textView,
                      let request = notification.object as? SearchHighlightRequest,
                      request.documentID == self.documentID
                else { return }
                self.searchHighlightRanges = request.ranges
                self.currentSearchHighlightRange = request.currentRange
                self.applySearchHighlights(to: textView)
            }
            externalReloadObserver = NotificationCenter.default.addObserver(
                forName: .editorExternalContentReloaded,
                object: nil,
                queue: .main
            ) { [weak self, weak textView] notification in
                guard let self, let textView,
                      let documentID = notification.object as? UUID,
                      documentID == self.documentID
                else { return }
                self.internalContentChangePending = false
                self.lastCommittedLocalToken = 0
                self.appliedContentRevision = nil
                let text = self.parent.text
                let editor = textView as? LineNumberTextView
                editor?.beginPreservingViewport(.externalReload)
                editor?.clearVirtualSelection(notify: false)
                editor?.clearMultiSelections()
                textView.text = text
                editor?.invalidateLineNumberCache()
                editor?.updateJSONFoldRegions()
                self.markContentApplied(self.parent.contentRevision)
                self.refreshHighlighting(textView, force: true)
                editor?.reapplyViewportAnchor()
                DispatchQueue.main.async { [weak editor] in
                    editor?.reapplyViewportAnchor()
                    editor?.endPreservingViewport(.externalReload)
                }
            }
            tailReloadObserver = NotificationCenter.default.addObserver(
                forName: .editorTailReloaded,
                object: nil,
                queue: .main
            ) { [weak self, weak textView] notification in
                guard let self, let textView,
                      let documentID = notification.object as? UUID,
                      documentID == self.documentID
                else { return }
                self.internalContentChangePending = false
                self.lastCommittedLocalToken = 0
                self.appliedContentRevision = nil
                let text = self.parent.text
                let editor = textView as? LineNumberTextView
                editor?.clearVirtualSelection(notify: false)
                editor?.clearMultiSelections()
                textView.text = text
                editor?.invalidateLineNumberCache()
                editor?.updateJSONFoldRegions()
                self.markContentApplied(self.parent.contentRevision)
                self.refreshHighlighting(textView, force: true)
                let endLocation = textView.textStorage.length
                textView.selectedRange = NSRange(location: endLocation, length: 0)
                DispatchQueue.main.async { [weak textView] in
                    guard let textView else { return }
                    let maxY = max(0, textView.contentSize.height - textView.bounds.height + textView.adjustedContentInset.bottom)
                    textView.setContentOffset(CGPoint(x: 0, y: maxY), animated: false)
                }
            }
            searchReplacementObserver = NotificationCenter.default.addObserver(
                forName: .editorSearchReplaceText,
                object: nil,
                queue: .main
            ) { [weak self, weak textView] notification in
                guard let self, let textView,
                      let request = notification.object as? SearchReplacementRequest,
                      request.documentID == self.documentID,
                      textView.textStorage.length == (request.originalText as NSString).length,
                      textView.text == request.originalText else { return }
                textView.applySearchReplacement(request.text, selection: request.selection)
            }

            let wheelZoom = UIPanGestureRecognizer(target: self, action: #selector(handleWheelZoom(_:)))
            wheelZoom.allowedScrollTypesMask = .continuous
            wheelZoom.cancelsTouchesInView = false
            wheelZoom.delegate = self
            textView.addGestureRecognizer(wheelZoom)
            wheelZoomGesture = wheelZoom

            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            pinch.cancelsTouchesInView = false
            textView.addGestureRecognizer(pinch)
            pinchGesture = pinch

            let columnDrag = UIPanGestureRecognizer(target: self, action: #selector(handleColumnDrag(_:)))
            columnDrag.minimumNumberOfTouches = 1
            columnDrag.maximumNumberOfTouches = 1
            columnDrag.cancelsTouchesInView = true
            columnDrag.delaysTouchesBegan = false
            columnDrag.delegate = self
            textView.addGestureRecognizer(columnDrag)
            columnDragGesture = columnDrag
        }

        private func isPointInScrollIndicator(_ point: CGPoint, in textView: UITextView) -> Bool {
            let localX = point.x - textView.contentOffset.x
            let localY = point.y - textView.contentOffset.y
            let inVertical = textView.bounds.width > 44 && localX >= textView.bounds.width - 22
            let inHorizontal = textView.showsHorizontalScrollIndicator
                && textView.bounds.height > 44
                && localY >= textView.bounds.height - 22
            return inVertical || inHorizontal
        }

        private func isScrollIndicatorGesture(_ recognizer: UIGestureRecognizer, in textView: UITextView) -> Bool {
            if let view = recognizer.view, view !== textView {
                let viewType = String(describing: type(of: view))
                if viewType.contains("ScrollIndicator") || viewType.contains("Scroller") { return true }
            }
            let recType = String(describing: type(of: recognizer))
            return recType.contains("ScrollIndicator") || recType.contains("Knob") || recType.contains("Scroller")
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let textView else { return true }
            if gestureRecognizer === columnDragGesture || gestureRecognizer === wheelZoomGesture {
                // Never intercept clicks/drags on the native scrollbar track/thumb.
                if isPointInScrollIndicator(touch.location(in: textView), in: textView) {
                    return false
                }
                if let view = touch.view, view !== textView {
                    let viewType = String(describing: type(of: view))
                    if viewType.contains("ScrollIndicator") || viewType.contains("Scroller") {
                        return false
                    }
                }
            }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent) -> Bool {
            if gestureRecognizer === columnDragGesture, event.type == .touches {
                return parent.preferences.columnMode || event.modifierFlags.contains(.alternate)
            }
            if gestureRecognizer === wheelZoomGesture, event.type == .scroll {
                return event.modifierFlags.contains(.control)
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if let textView,
               (gestureRecognizer === columnDragGesture || gestureRecognizer === wheelZoomGesture),
               isPointInScrollIndicator(gestureRecognizer.location(in: textView), in: textView) {
                return false
            }
            if gestureRecognizer === wheelZoomGesture {
                return gestureRecognizer.modifierFlags.contains(.control)
            }
            if gestureRecognizer === columnDragGesture {
                return gestureRecognizer.modifierFlags.contains(.alternate) || parent.preferences.columnMode
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer !== columnDragGesture && otherGestureRecognizer !== columnDragGesture
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard gestureRecognizer === columnDragGesture,
                  let textView,
                  parent.preferences.columnMode || gestureRecognizer.modifierFlags.contains(.alternate),
                  !isScrollIndicatorGesture(otherGestureRecognizer, in: textView)
            else { return false }
            return otherGestureRecognizer.view === textView
        }

        @objc private func handleWheelZoom(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let delta = recognizer.translation(in: view).y
            guard abs(delta) >= 8 else { return }
            parent.preferences.fontSize = min(40, max(9, parent.preferences.fontSize + (delta < 0 ? 1 : -1)))
            recognizer.setTranslation(.zero, in: view)
        }

        @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard recognizer.state == .changed, abs(recognizer.scale - 1) > 0.08 else { return }
            parent.preferences.fontSize = min(40, max(9, parent.preferences.fontSize + (recognizer.scale > 1 ? 1 : -1)))
            recognizer.scale = 1
        }

        @objc private func handleEditorPan(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .changed || recognizer.state == .ended,
                  let textView else { return }
            textViewDidScroll(to: textView.contentOffset)
        }

        @objc private func handleColumnDrag(_ recognizer: UIPanGestureRecognizer) {
            guard let textView = recognizer.view as? LineNumberTextView else { return }
            var point = recognizer.location(in: textView)
            point.x = max(point.x, textView.textContainerInset.left + 1)
            guard let position = textView.closestPosition(to: point) else { return }
            let location = textView.offset(from: textView.beginningOfDocument, to: position)

            if recognizer.state == .began {
                textView.becomeFirstResponder()
                columnAnchor = location
                lastColumnDragLocation = nil
            }

            guard recognizer.state == .began || recognizer.state == .changed || recognizer.state == .ended else {
                return
            }
            if recognizer.state == .changed, lastColumnDragLocation == location { return }
            lastColumnDragLocation = location

            let rectangle = textView.buildRectangularSelection(anchor: columnAnchor, head: location)
            isUpdatingColumnSelection = true
            textView.setColumnSelection(rectangle)
            if let first = rectangle.ranges.first {
                textView.selectedRange = first
                publishSelectionThrottled(first)
            }
            isUpdatingColumnSelection = false
        }

        private func perform(_ action: EditorNativeAction, request: EditorNativeActionRequest) {
            guard let textView else { return }
            let isFocused = textView.isFirstResponder
            if request.isExplicitTarget {
                // JSON toolbox buttons name their document; focus does not matter.
                guard request.documentID == documentID else { return }
            } else if !isFocused {
                // Menu bar, toolbar and command palette can leave no editor
                // focused; the active document's editor still has to respond.
                guard action.worksWithoutEditorFocus,
                      LineNumberTextView.focusedEditor == nil,
                      request.documentID == documentID else { return }
            }
            // Split view can show the same document twice: handle once.
            if let requestID = request.requestID {
                guard Self.lastHandledRequestID != requestID else { return }
                Self.lastHandledRequestID = requestID
            }
            if !isFocused, action.worksWithoutEditorFocus {
                textView.becomeFirstResponder()
            }
            if parent.isReadOnly, action.mutatesBuffer {
                parent.onJSONNotice("当前文档为只读状态，请先解锁后再编辑")
                return
            }
            switch action {
            case .undo: textView.undoManager?.undo()
            case .redo: textView.undoManager?.redo()
            case .cut: textView.cut(nil)
            case .copy: textView.copy(nil)
            case .paste: textView.paste(nil)
            case .selectAll:
                // Assigning the range directly avoids UIKit's menu/action
                // traversal and skips the expensive rectangular-selection
                // conversion for large documents.
                isSelectingAll = true
                if let lineNumberTextView = textView as? LineNumberTextView {
                    lineNumberTextView.selectAllFast()
                    parent.selection = lineNumberTextView.selectionForBinding
                } else {
                    textView.selectedRange = TextSelectionEngine.allRange(in: textView.text)
                    parent.selection = textView.selectedRange
                }
                DispatchQueue.main.async { [weak self] in
                    self?.isSelectingAll = false
                }
            case .clearColumnSelection:
                (textView as? LineNumberTextView)?.clearColumnSelection()
            case .selectNextOccurrence:
                if let lineNumberTextView = textView as? LineNumberTextView {
                    isUpdatingMultiSelection = true
                    lineNumberTextView.selectNextOccurrence()
                    parent.selection = lineNumberTextView.selectedRange
                    isUpdatingMultiSelection = false
                }
            case .clearMultiSelections:
                (textView as? LineNumberTextView)?.clearMultiSelections()
            case .cycleIdentifierCase:
                cycleIdentifierCase(in: textView, selection: textView.selectedRange)
            case .deleteJSONValue:
                if let lineNumberTextView = textView as? LineNumberTextView,
                   lineNumberTextView.deleteJSONValue(at: textView.selectedRange) != nil {
                    textViewDidChange(textView)
                }
            case .foldCurrentJSON:
                if let lineNumberTextView = textView as? LineNumberTextView,
                   let line = lineNumberTextView.jsonFoldLine(containing: textView.selectedRange) {
                    lineNumberTextView.toggleJSONFold(at: line)
                }
            case .foldAllJSON:
                (textView as? LineNumberTextView)?.setAllJSONFolds(collapsed: true)
            case .unfoldAllJSON:
                (textView as? LineNumberTextView)?.setAllJSONFolds(collapsed: false)
            case .formatJSON:
                formatJSON(in: textView, range: textView.selectedRange)
            case .minifyJSON:
                formatJSON(in: textView, range: textView.selectedRange, mode: .minified)
            case .sortJSONKeys:
                formatJSON(in: textView, range: textView.selectedRange, mode: .sortedKeys)
            case .escapeJSON:
                transformJSONEscape(in: textView, range: textView.selectedRange, escape: true)
            case .unescapeJSON:
                transformJSONEscape(in: textView, range: textView.selectedRange, escape: false)
            case .copyCurrentJSONPath:
                copyCurrentJSONPath(in: textView)
            case .jumpToMatchingBracket:
                jumpToMatchingBracket(in: textView)
            case .selectBracketBlock:
                selectBracketBlock(in: textView)
            case .formatSQL:
                transformSQL(in: textView, range: textView.selectedRange, mode: .format)
            case .minifySQL:
                transformSQL(in: textView, range: textView.selectedRange, mode: .minify)
            case .uppercaseSQLKeywords:
                transformSQL(in: textView, range: textView.selectedRange, mode: .uppercaseKeywords)
            case .lowercaseSQLKeywords:
                transformSQL(in: textView, range: textView.selectedRange, mode: .lowercaseKeywords)
            case .validateSQL:
                validateSQL(in: textView)
            }
        }

        func textViewDidChange(_ textView: UITextView) {
            textEditGeneration &+= 1
            (textView as? LineNumberTextView)?.invalidateLineNumberCache()
            (textView as? LineNumberTextView)?.updateJSONFoldRegions()
            let token = Self.nextLocalEditToken()
            lastCommittedLocalToken = token
            internalContentChangePending = true
            if let commit = parent.onEditorTextCommit {
                commit(textView.text, token)
            } else {
                parent.text = textView.text
            }
            parent.selection = textView.selectedRange
            parent.onTextChange()
            guard textView.markedTextRange == nil else { return }
            scheduleHighlight(for: textView)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            columnSelectionConversion?.cancel()
            if let columnTextView = textView as? LineNumberTextView,
               columnTextView.virtualSelectionRange != nil,
               columnTextView.selectedRange != columnTextView.virtualSelectionRange,
               !isSelectingAll,
               columnTextView.isSelectingAllFast == false {
                // A click, cursor movement, or keyboard navigation exits the
                // virtual whole-document selection. Keep subsequent edits
                // on the native range and publish that range normally.
                // Command-A itself must not take this path: the native caret
                // stays zero-length on purpose while the binding holds the
                // whole document.
                columnTextView.clearVirtualSelection()
            }
            if isApplyingSearchSelection {
                parent.selection = textView.selectedRange
                return
            }
            if isSelectingAll || (textView as? LineNumberTextView)?.isSelectingAllFast == true {
                // Command-A only needs to update the bound range. Do not run
                // bracket matching or rectangular-selection conversion for a
                // selection that spans a large document. The virtual range is
                // the one Scintilla would store; the native caret stays put so
                // TextKit does not lay out the whole buffer.
                parent.selection = (textView as? LineNumberTextView)?.selectionForBinding ?? textView.selectedRange
                return
            }
            if let multiTextView = textView as? LineNumberTextView,
               multiTextView.hasMultiSelections,
               !isUpdatingMultiSelection {
                let current = textView.selectedRange
                let stillInside = multiTextView.multiSelections.contains { NSEqualRanges($0, current) }
                if !stillInside {
                    multiTextView.clearMultiSelections()
                }
            }
            refreshBracketHighlight(textView)
            scheduleSmartHighlight(for: textView)
            if !isUpdatingColumnSelection, let columnTextView = textView as? LineNumberTextView {
                columnTextView.clearColumnSelection()
                let linearSelection = textView.selectedRange
                // RectangularSelectionEngine intentionally builds one range
                // per line.  Running it for a whole multi-megabyte document
                // turns Command-A/drag selection into an O(n) allocation
                // storm, so defer column conversion for large buffers.  The
                // explicit Alt-drag path remains available for users who
                // need a rectangular selection there.
                let allowsImplicitColumnConversion = textView.textStorage.length < EditorPerformance.deferredProcessingUTF16Length
                if parent.preferences.columnMode, linearSelection.length > 0, allowsImplicitColumnConversion {
                    let rectangle = columnTextView.buildRectangularSelection(
                        anchor: linearSelection.location,
                        head: NSMaxRange(linearSelection)
                    )
                    if rectangle.ranges.count > 1 {
                        let workItem = DispatchWorkItem { [weak self, weak columnTextView] in
                            guard let self, let columnTextView,
                                  columnTextView.selectedRange == linearSelection
                            else { return }
                            self.isUpdatingColumnSelection = true
                            if let first = rectangle.ranges.first {
                                columnTextView.selectedRange = first
                                self.parent.selection = first
                            }
                            columnTextView.setColumnSelection(rectangle)
                            self.isUpdatingColumnSelection = false
                        }
                        columnSelectionConversion = workItem
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: workItem)
                    }
                }
            }
            publishSelectionThrottled(textView.selectedRange)
        }

        // Every published selection re-renders each SwiftUI view observing the
        // document (status bar, editor panes, tool panels). A drag-selection
        // that auto-scrolls changes the range every frame, so coalesce rapid
        // changes; the latest range is always delivered.
        private static let selectionPublishInterval: CFTimeInterval = 0.05
        private var lastSelectionPublish: CFTimeInterval = 0
        private var pendingSelectionPublish: DispatchWorkItem?
        var hasPendingSelectionPublish: Bool { pendingSelectionPublish != nil }

        private func publishSelectionThrottled(_ range: NSRange) {
            pendingSelectionPublish?.cancel()
            pendingSelectionPublish = nil
            let elapsed = CACurrentMediaTime() - lastSelectionPublish
            guard elapsed < Self.selectionPublishInterval else {
                commitSelection(range)
                return
            }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingSelectionPublish = nil
                guard let textView = self.textView else { return }
                self.commitSelection(textView.selectedRange)
            }
            pendingSelectionPublish = work
            DispatchQueue.main.asyncAfter(
                deadline: .now() + (Self.selectionPublishInterval - elapsed),
                execute: work
            )
        }

        private func commitSelection(_ range: NSRange) {
            lastSelectionPublish = CACurrentMediaTime()
            if parent.selection != range {
                parent.selection = range
            }
        }

        private func refreshBracketHighlight(_ textView: UITextView) {
            let tier = LargeFilePolicy.tier(byteCount: 0, utf16Length: textView.textStorage.length)
            if LargeFilePolicy.disablesBracketMatch(tier) {
                bracketHighlightRanges.removeAll()
                publishBracketMatchInfo(nil)
                return
            }
            let palette = EditorPalette.resolve(
                appearance: parent.preferences.appearance,
                traits: textView.traitCollection,
                customBackgroundHex: parent.preferences.customBackgroundHex,
                customForegroundHex: parent.preferences.customForegroundHex
            )
            let result = SyntaxHighlighter.highlightMatchingBrackets(
                in: textView,
                selection: textView.selectedRange,
                palette: palette,
                clearing: bracketHighlightRanges
            )
            bracketHighlightRanges = result.ranges
            if let match = result.match, let editor = textView as? LineNumberTextView {
                let openLine = editor.logicalLineNumber(atUTF16Offset: match.openLocation)
                let closeLine = editor.logicalLineNumber(atUTF16Offset: match.closeLocation)
                let matchedLine = match.matchedLocation == match.closeLocation ? closeLine : openLine
                let spanLines = max(0, closeLine - openLine)
                let visible = editor.visibleHighlightCharacterRange(bufferScreens: 0.0)
                let isOffscreen = match.matchedLocation < visible.location
                    || match.matchedLocation >= NSMaxRange(visible)
                let info = EditorBracketMatchInfo(
                    openingSymbol: match.openingSymbol,
                    closingSymbol: match.closingSymbol,
                    matchedLocation: match.matchedLocation,
                    matchedLine: matchedLine,
                    spanLines: spanLines,
                    isOffscreen: isOffscreen
                )
                publishBracketMatchInfo(info)
            } else {
                publishBracketMatchInfo(nil)
            }
        }

        private func publishBracketMatchInfo(_ info: EditorBracketMatchInfo?) {
            guard info != lastPublishedBracketInfo, let documentID else { return }
            lastPublishedBracketInfo = info
            NotificationCenter.default.post(
                name: .editorBracketMatchChanged,
                object: EditorBracketMatchUpdate(documentID: documentID, info: info)
            )
        }

        private func jumpToMatchingBracket(in textView: UITextView) {
            guard let match = SyntaxHighlighter.findMatchingBracket(
                in: textView.textStorage.string as NSString,
                selection: textView.selectedRange
            ) else {
                parent.onJSONNotice("请将光标放在 { }、[ ] 或 ( ) 括号处")
                return
            }
            let target = NSRange(location: match.matchedLocation, length: 1)
            textView.selectedRange = target
            parent.selection = target
            if let editor = textView as? LineNumberTextView {
                editor.revealRangeIgnoringViewportHold(target)
                let line = editor.logicalLineNumber(atUTF16Offset: match.matchedLocation)
                parent.onJSONNotice("已跳转到匹配括号 \(match.openingSymbol)\(match.closingSymbol)（第 \(line) 行）")
            } else {
                textView.scrollRangeToVisible(target)
            }
            refreshBracketHighlight(textView)
        }

        private func selectBracketBlock(in textView: UITextView) {
            guard let match = SyntaxHighlighter.findMatchingBracket(
                in: textView.textStorage.string as NSString,
                selection: textView.selectedRange
            ) else {
                parent.onJSONNotice("请将光标放在 { }、[ ] 或 ( ) 括号处")
                return
            }
            let block = match.blockRange
            textView.selectedRange = block
            parent.selection = block
            if let editor = textView as? LineNumberTextView {
                editor.revealRangeIgnoringViewportHold(NSRange(location: block.location, length: 0))
            }
            parent.onJSONNotice("已选中 \(match.openingSymbol)…\(match.closingSymbol) 括号块（\(block.length) 字符）")
        }

        private func copyCurrentJSONPath(in textView: UITextView) {
            let source = textView.textStorage.string
            let offset = textView.selectedRange.location
            let compute: @Sendable () -> String? = {
                JSONFormatter.jsonPath(in: source, atUTF16Offset: offset)
            }
            if (source as NSString).length < LargeFilePolicy.largeUTF16Threshold {
                if let path = compute() {
                    UIPasteboard.general.string = path
                    parent.onJSONNotice("已复制 JSONPath：\(path)")
                } else {
                    parent.onJSONNotice("未能识别当前光标所在的 JSONPath")
                }
                return
            }
            parent.onJSONNotice("正在定位当前 JSONPath…")
            Task.detached(priority: .userInitiated) { [weak self] in
                let path = compute()
                await MainActor.run {
                    guard let self else { return }
                    if let path {
                        UIPasteboard.general.string = path
                        self.parent.onJSONNotice("已复制 JSONPath：\(path)")
                    } else {
                        self.parent.onJSONNotice("未能识别当前光标所在的 JSONPath")
                    }
                }
            }
        }

        /// Both the scroll delegate and the contentOffset observer report each
        /// frame; handle a given offset once.
        private var lastReportedScrollOffset: CGPoint?

        private func textViewDidScroll(to offset: CGPoint) {
            guard !isRestoringScrollOffset else { return }
            if (textView as? LineNumberTextView)?.preservesViewport == true { return }
            guard offset != lastReportedScrollOffset else { return }
            lastReportedScrollOffset = offset
            let anchor = (textView as? LineNumberTextView)?.viewportAnchor
            if let lineNumberTextView = textView as? LineNumberTextView {
                lineNumberTextView.rememberContentOffset(offset)
            }
            if let documentID {
                ScrollPositionStore.shared.set(
                    offset,
                    anchorLocation: anchor?.location ?? 0,
                    anchorPixelDelta: anchor?.pixelDelta ?? 0,
                    for: documentID
                )
            }
            parent.onScrollOffsetChange(offset)
            if let editor = textView as? LineNumberTextView {
                scheduleViewportHighlights(for: editor)
            }
            if !isApplyingMarkdownScroll, let textView = textView as? LineNumberTextView, parent.onMarkdownScroll != nil {
                parent.onMarkdownScroll?(textView.markdownViewportPosition())
            }
        }

        private var markdownScrollObserver: NSObjectProtocol?
        private var isApplyingMarkdownScroll = false

        private func applyMarkdownScroll(_ position: MarkdownScrollPosition) {
            guard let textView = textView as? LineNumberTextView else { return }
            markdownScrollGeneration &+= 1
            let token = markdownScrollGeneration
            isApplyingMarkdownScroll = true
            textView.scrollToMarkdownPosition(position)
            parent.onScrollOffsetChange(textView.contentOffset)
            // Keep the suppress flag long enough to cover scrollbar drag
            // events + the 80ms scroll poll, or the editor will echo back and
            // fight the preview while the user is still dragging.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self, self.markdownScrollGeneration == token else { return }
                self.isApplyingMarkdownScroll = false
            }
        }

        private var markdownScrollGeneration: UInt = 0

        private func pollScrollOffset() {
            guard !isRestoringScrollOffset, let textView else { return }
            if (textView as? LineNumberTextView)?.preservesViewport == true { return }
            let liveOffset = liveScrollOffset(for: textView)
            let cachedOffset = (textView as? LineNumberTextView)?.lastKnownContentOffset ?? .zero
            guard liveOffset != cachedOffset else { return }
            textViewDidScroll(to: liveOffset)
        }

        func saveCurrentScrollOffset() {
            guard let textView else { return }
            // Read UIKit's live value at the exact activation boundary. The
            // cached callback value can lag behind wheel scrolling on Mac
            // Catalyst, which caused a tab to restore an older line.
            let liveOffset = liveScrollOffset(for: textView)
            let cachedOffset = (textView as? LineNumberTextView)?.lastKnownContentOffset ?? .zero
            // During a Catalyst tab transition UIKit can briefly report a
            // zero offset for the outgoing view. Preserve the last callback
            // only for that transient all-zero value; otherwise trust the
            // live offset so scrolling upward is saved exactly as requested.
            let offset = liveOffset == .zero && cachedOffset != .zero ? cachedOffset : liveOffset
            let anchor = (textView as? LineNumberTextView)?.viewportAnchor
            if let lineNumberTextView = textView as? LineNumberTextView {
                lineNumberTextView.rememberContentOffset(offset)
            }
            if let documentID {
                ScrollPositionStore.shared.set(
                    offset,
                    anchorLocation: anchor?.location ?? 0,
                    anchorPixelDelta: anchor?.pixelDelta ?? 0,
                    for: documentID
                )
            }
            parent.onScrollOffsetChange(offset)
        }

        private func liveScrollOffset(for textView: UITextView) -> CGPoint {
            // The text view owns the document's logical viewport. Ancestor
            // SwiftUI scroll containers use a different coordinate system;
            // mixing their offsets caused an upward scroll to be replaced by
            // a stale, larger parent offset during tab switches.
            textView.contentOffset
        }

        // UIScrollView delegate callbacks are the reliable scroll signal on
        // Mac Catalyst; overriding contentOffset alone does not fire for all
        // user-driven scrolling paths.
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            textViewDidScroll(to: scrollView.contentOffset)
        }

        func beginScrollRestoration() {
            scrollRestorationToken &+= 1
            isRestoringScrollOffset = true
            lastReportedScrollOffset = nil
        }

        func restoreScrollOffset(_ offset: CGPoint, in textView: UITextView) {
            scrollRestorationToken &+= 1
            let token = scrollRestorationToken
            isRestoringScrollOffset = true
            // The workspace value is the document's source of truth. Keep a
            // callback-independent cache as a fallback, but never let an old
            // (often zero) cache overwrite a newer offset supplied by the
            // workspace. This is what previously caused repeated tab switches
            // to restore the document at line 1.
            let stored = documentID.flatMap { ScrollPositionStore.shared.position(for: $0) }
            let requestedOffset: CGPoint
            if offset != .zero {
                // The workspace receives the live scroll callbacks and is
                // authoritative once it has a non-zero viewport. A stale
                // global cache must not win over this value.
                requestedOffset = offset
            } else if let stored {
                // Keep the cache only as a fallback during the brief interval
                // before SwiftUI publishes the document's first offset.
                requestedOffset = CGPoint(x: stored.x, y: stored.y)
            } else {
                requestedOffset = .zero
            }
            let anchorLocation = stored?.anchorLocation ?? 0
            let anchorPixelDelta = CGFloat(stored?.anchorPixelDelta ?? 0)
            if let documentID {
                ScrollPositionStore.shared.set(
                    requestedOffset,
                    anchorLocation: anchorLocation,
                    anchorPixelDelta: anchorPixelDelta,
                    for: documentID
                )
            }

            // Text assignment and syntax highlighting can change the content
            // size after the first layout pass. Reapply the saved *line*, not
            // only the raw point: TextKit's first content size is an estimate
            // and clamping the point to that estimate pins the document at
            // the top or the end.
            func apply() {
                guard token == scrollRestorationToken else { return }
                textView.layoutIfNeeded()
                if let editor = textView as? LineNumberTextView {
                    editor.restoreViewport(
                        anchorLocation: anchorLocation,
                        anchorPixelDelta: anchorPixelDelta,
                        fallback: requestedOffset
                    )
                } else {
                    textView.setContentOffset(requestedOffset, animated: false)
                }
            }

            apply()
            DispatchQueue.main.async { [weak self, weak textView] in
                guard let self, let textView, token == self.scrollRestorationToken else { return }
                apply()
                DispatchQueue.main.async { [weak self, weak textView] in
                    guard let self, let textView, token == self.scrollRestorationToken else { return }
                    apply()
                    self.isRestoringScrollOffset = false
                    if let editor = textView as? LineNumberTextView {
                        editor.endPreservingViewport(.restore)
                        // Keep a short post-restore guard: the first mouse
                        // click after a tab switch still hits EOF until
                        // TextKit lays out the visible band.
                        editor.armPostRestoreInteractionGuard()
                    }
                    if let position = self.parent.markdownScrollPosition {
                        self.applyMarkdownScroll(position)
                    } else if let editor = textView as? LineNumberTextView {
                        self.parent.onMarkdownScroll?(editor.markdownViewportPosition())
                    }
                }
            }
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText text: String
        ) -> Bool {
            if let columnTextView = textView as? LineNumberTextView,
               columnTextView.hasColumnSelection {
                columnTextView.replaceColumnSelections(with: text)
                return false
            }
            if let multiTextView = textView as? LineNumberTextView,
               multiTextView.hasMultiSelections {
                multiTextView.replaceMultiSelections(with: text)
                return false
            }
            guard text == "\t" else { return true }
            let spaces = String(repeating: " ", count: max(parent.preferences.tabWidth, 1))
            if let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
               let end = textView.position(from: start, offset: range.length),
               let textRange = textView.textRange(from: start, to: end) {
                textView.replace(textRange, withText: spaces)
                textView.selectedRange = NSRange(location: range.location + spaces.utf16.count, length: 0)
                textViewDidChange(textView)
            }
            return false
        }

        func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            let hasSelection = range.length > 0
            let transformActions: [UIAction] = [
                transformationAction(
                    .uppercase,
                    title: "转换为大写",
                    imageName: "textformat.size.larger",
                    range: range,
                    textView: textView,
                    isEnabled: hasSelection
                ),
                transformationAction(
                    .lowercase,
                    title: "转换为小写",
                    imageName: "textformat.size.smaller",
                    range: range,
                    textView: textView,
                    isEnabled: hasSelection
                ),
                transformationAction(
                    .capitalize,
                    title: "单词首字母大写",
                    imageName: "textformat",
                    range: range,
                    textView: textView,
                    isEnabled: hasSelection
                ),
                UIAction(
                    title: "驼峰转换（\(parent.preferences.shortcut(for: .cycleIdentifierCase).display)）",
                    subtitle: "orgName → org_name → org-name → ORG_NAME → ORG-NAME",
                    image: UIImage(systemName: "arrow.triangle.2.circlepath")
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.cycleIdentifierCase(in: textView, selection: range)
                }
            ]

            let transformMenu = UIMenu(
                title: "大小写转换",
                image: UIImage(systemName: "textformat"),
                children: transformActions
            )
            let encodingActions: [UIMenuElement] = [
                transformationAction(
                    .base64Encode,
                    title: "Base64 编码",
                    imageName: "lock.doc",
                    range: range,
                    textView: textView,
                    isEnabled: true
                ),
                transformationAction(
                    .base64Decode,
                    title: "Base64 解码",
                    imageName: "lock.open",
                    range: range,
                    textView: textView,
                    isEnabled: true
                ),
                transformationAction(
                    .urlEncode,
                    title: "URL 编码",
                    imageName: "link",
                    range: range,
                    textView: textView,
                    isEnabled: true
                ),
                transformationAction(
                    .urlDecode,
                    title: "URL 解码",
                    imageName: "link.badge.plus",
                    range: range,
                    textView: textView,
                    isEnabled: true
                )
            ]
            let encodingMenu = UIMenu(
                title: "编码转换",
                image: UIImage(systemName: "arrow.left.arrow.right.square"),
                children: encodingActions
            )
            let columnAction = UIAction(
                title: parent.preferences.columnMode ? "关闭列模式" : "开启列模式",
                image: UIImage(systemName: parent.preferences.columnMode
                    ? "rectangle.split.3x1.fill"
                    : "rectangle.split.3x1"),
                state: parent.preferences.columnMode ? .on : .off
            ) { [weak self, weak textView] _ in
                guard let self else { return }
                self.parent.preferences.columnMode.toggle()
                if !self.parent.preferences.columnMode {
                    (textView as? LineNumberTextView)?.clearColumnSelection()
                }
            }
            let commonTools = UIMenu(
                title: "常用编辑工具",
                options: .displayInline,
                children: [transformMenu, encodingMenu, columnAction]
            )
            let lineActions: [UIMenuElement] = [
                UIAction(title: "合并行", image: UIImage(systemName: "arrow.right.and.line.vertical.and.arrow.left")) { _ in
                    NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.editLine(.joinWithNext))
                },
                UIAction(title: "删除空行", image: UIImage(systemName: "line.3.horizontal.decrease")) { _ in
                    NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.editLine(.removeEmptyLines))
                },
                UIAction(title: "行首/行尾批量添加…", image: UIImage(systemName: "text.insert")) { _ in
                    NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.showLineAffixSheet)
                }
            ]
            let jsonPanelActions: [UIMenuElement] = [
                UIAction(title: "JSONPath 查询", image: UIImage(systemName: "point.3.connected.trianglepath.dotted")) { _ in
                    NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.showJSONPath)
                },
                UIAction(title: "JSON 错误定位", image: UIImage(systemName: "exclamationmark.triangle")) { _ in
                    NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.validateJSON)
                }
            ]
            let markdownStyleActions: [UIMenuElement] = MarkdownPreviewStyle.allCases.map { style in
                UIAction(
                    title: style.title,
                    image: UIImage(systemName: style.symbolName),
                    state: parent.preferences.markdownPreviewStyle == style ? .on : .off
                ) { [weak self] _ in
                    guard let self else { return }
                    self.parent.preferences.markdownPreviewStyle = style
                    if !self.parent.isMarkdownPreviewPresented {
                        NotificationCenter.default.post(
                            name: .desktopCommand,
                            object: DesktopCommand.toggleMarkdownPreview
                        )
                    }
                }
            }
            let markdownMenu = UIMenu(
                title: "Markdown 预览",
                image: UIImage(systemName: "text.document"),
                children: [
                    UIAction(
                        title: parent.isMarkdownPreviewPresented ? "隐藏预览" : "显示预览",
                        image: UIImage(systemName: parent.isMarkdownPreviewPresented
                            ? "rectangle.righthalf.inset.filled"
                            : "eye"),
                        state: parent.isMarkdownPreviewPresented ? .on : .off
                    ) { _ in
                        NotificationCenter.default.post(
                            name: .desktopCommand,
                            object: DesktopCommand.toggleMarkdownPreview
                        )
                    },
                    UIMenu(
                        title: "预览风格",
                        image: UIImage(systemName: "paintpalette"),
                        options: .singleSelection,
                        children: markdownStyleActions
                    )
                ]
            )
            var children: [UIMenuElement] = [
                commonTools,
                markdownMenu,
                UIMenu(title: "行操作", image: UIImage(systemName: "text.line.first.and.arrowtriangle.forward"), options: .displayInline, children: lineActions),
                UIMenu(title: "JSON", image: UIImage(systemName: "curlybraces"), options: .displayInline, children: jsonPanelActions)
            ]
            // `editMenuForTextIn` supplies the insertion point for a
            // right-click with no selection (length == 0).  Do not replace
            // that point with a stale `selectedRange`: on Catalyst that made
            // “折叠当前括号” resolve to the document's root object and hide
            // everything through EOF.  Fall back only when UIKit reports an
            // out-of-bounds range.
            let textLength = (textView.text as NSString).length
            let menuRangeIsValid = range.location >= 0
                && range.location <= textLength
                && range.length >= 0
                && NSMaxRange(range) <= textLength
            let jsonRange = menuRangeIsValid ? range : textView.selectedRange
            if parent.language == .json {
                let currentFoldLine = (textView as? LineNumberTextView)?.jsonFoldLine(containing: jsonRange)
                let currentFoldIsCollapsed = currentFoldLine.map {
                    (textView as? LineNumberTextView)?.isJSONFoldCollapsed(at: $0) == true
                } ?? false
                let hasBracketAtCaret = SyntaxHighlighter.findMatchingBracket(
                    in: textView.textStorage.string as NSString,
                    selection: jsonRange,
                    maxScan: 65_536
                ) != nil
                let jsonActions: [UIMenuElement] = [
                    UIAction(
                        title: "打开 JSON 工具箱",
                        image: UIImage(systemName: "wrench.and.screwdriver")
                    ) { _ in
                        NotificationCenter.default.post(name: .desktopCommand, object: DesktopCommand.showJSONTools)
                    },
                    UIAction(
                        title: "复制当前 JSONPath",
                        image: UIImage(systemName: "point.3.connected.trianglepath.dotted")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.copyCurrentJSONPath(in: textView)
                    },
                    UIAction(
                        title: "跳转到匹配括号",
                        image: UIImage(systemName: "arrow.left.arrow.right"),
                        attributes: hasBracketAtCaret ? [] : [.disabled]
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.jumpToMatchingBracket(in: textView)
                    },
                    UIAction(
                        title: "选中当前括号块",
                        image: UIImage(systemName: "selection.pin.in.out"),
                        attributes: hasBracketAtCaret ? [] : [.disabled]
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.selectBracketBlock(in: textView)
                    },
                    UIAction(
                        title: "删除当前 JSON 值",
                        image: UIImage(systemName: "trash"),
                        attributes: (textLength <= EditorPerformance.deferredProcessingUTF16Length
                                     && JSONValueEditing.deletionRange(in: textView.text, selection: jsonRange) == nil)
                            ? [.disabled] : [.destructive]
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView,
                              let lineNumberTextView = textView as? LineNumberTextView,
                              lineNumberTextView.deleteJSONValue(at: jsonRange) != nil else { return }
                        self.textViewDidChange(textView)
                    },
                    UIAction(
                        title: currentFoldIsCollapsed ? "展开当前括号" : "折叠当前括号",
                        image: UIImage(systemName: currentFoldIsCollapsed ? "plus" : "minus"),
                        attributes: currentFoldLine == nil ? [.disabled] : []
                    ) { [weak textView] _ in
                        guard let textView,
                              let lineNumberTextView = textView as? LineNumberTextView,
                              let currentFoldLine else { return }
                        lineNumberTextView.toggleJSONFold(at: currentFoldLine)
                    },
                    UIAction(
                        title: "折叠全部 JSON",
                        image: UIImage(systemName: "chevron.down.2")
                    ) { [weak textView] _ in
                        (textView as? LineNumberTextView)?.setAllJSONFolds(collapsed: true)
                    },
                    UIAction(
                        title: "展开全部 JSON",
                        image: UIImage(systemName: "chevron.up.2")
                    ) { [weak textView] _ in
                        (textView as? LineNumberTextView)?.setAllJSONFolds(collapsed: false)
                    },
                    UIAction(
                        title: jsonRange.length > 0 ? "格式化选中 JSON" : "格式化 JSON",
                        image: UIImage(systemName: "curlybraces")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.formatJSON(in: textView, range: jsonRange)
                    },
                    UIAction(
                        title: jsonRange.length > 0 ? "压缩选中 JSON" : "压缩 JSON",
                        image: UIImage(systemName: "arrow.down.right.and.arrow.up.left")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.formatJSON(in: textView, range: jsonRange, mode: .minified)
                    },
                    UIAction(
                        title: jsonRange.length > 0 ? "按键名排序选中 JSON" : "按键名排序 JSON",
                        image: UIImage(systemName: "arrow.up.arrow.down")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.formatJSON(in: textView, range: jsonRange, mode: .sortedKeys)
                    }
                ]
                children.append(UIMenu(title: "JSON 工具", image: UIImage(systemName: "curlybraces"), children: jsonActions))
            } else if parent.language == .sql {
                let sqlActions: [UIMenuElement] = [
                    UIAction(
                        title: jsonRange.length > 0 ? "格式化选中 SQL" : "格式化 SQL",
                        image: UIImage(systemName: "cylinder.split.1x2")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.transformSQL(in: textView, range: jsonRange, mode: .format)
                    },
                    UIAction(
                        title: jsonRange.length > 0 ? "压缩选中 SQL 为单行" : "压缩 SQL 为单行",
                        image: UIImage(systemName: "arrow.down.right.and.arrow.up.left")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.transformSQL(in: textView, range: jsonRange, mode: .minify)
                    },
                    UIAction(
                        title: "SQL 关键字大写",
                        image: UIImage(systemName: "textformat.size.larger")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.transformSQL(in: textView, range: jsonRange, mode: .uppercaseKeywords)
                    },
                    UIAction(
                        title: "SQL 关键字小写",
                        image: UIImage(systemName: "textformat.size.smaller")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.transformSQL(in: textView, range: jsonRange, mode: .lowercaseKeywords)
                    },
                    UIAction(
                        title: "校验 SQL 引号与括号",
                        image: UIImage(systemName: "checkmark.shield")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.validateSQL(in: textView)
                    },
                    UIAction(
                        title: "跳转到匹配括号",
                        image: UIImage(systemName: "arrow.left.arrow.right")
                    ) { [weak self, weak textView] _ in
                        guard let self, let textView else { return }
                        self.jumpToMatchingBracket(in: textView)
                    }
                ]
                children.append(UIMenu(title: "SQL 工具", image: UIImage(systemName: "cylinder.split.1x2"), children: sqlActions))
            } else {
                children.append(UIAction(
                    title: jsonRange.length > 0 ? "格式化选中 JSON" : "格式化 JSON",
                    image: UIImage(systemName: "curlybraces")
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.formatJSON(in: textView, range: jsonRange)
                })
                children.append(UIAction(
                    title: jsonRange.length > 0 ? "压缩选中 JSON" : "压缩 JSON",
                    image: UIImage(systemName: "arrow.down.right.and.arrow.up.left")
                ) { [weak self, weak textView] _ in
                    guard let self, let textView else { return }
                    self.formatJSON(in: textView, range: jsonRange, mode: .minified)
                })
            }
            return UIMenu(children: children + suggestedActions)
        }

        private enum JSONFormatMode {
            case pretty, minified, sortedKeys

            var doneMessage: String {
                switch self {
                case .pretty: "已格式化 JSON"
                case .minified: "已压缩 JSON"
                case .sortedKeys: "已按键名排序 JSON"
                }
            }

            var unchangedMessage: String {
                switch self {
                case .pretty: "JSON 已是格式化状态，内容未改动"
                case .minified: "JSON 已是压缩状态，内容未改动"
                case .sortedKeys: "JSON 键名已有序，内容未改动"
                }
            }

            var undoActionName: String {
                switch self {
                case .pretty: "格式化 JSON"
                case .minified: "压缩 JSON"
                case .sortedKeys: "按键名排序 JSON"
                }
            }

            var progressMessage: String {
                switch self {
                case .pretty: "正在格式化 JSON…"
                case .minified: "正在压缩 JSON…"
                case .sortedKeys: "正在按键名排序 JSON…"
                }
            }
        }

        private func formatJSON(
            in textView: UITextView,
            range: NSRange,
            mode: JSONFormatMode = .pretty
        ) {
            guard jsonFormatTask == nil else {
                parent.onJSONNotice("上一次 JSON 处理仍在进行，请稍候…")
                return
            }
            // Command-A on longer buffers keeps a virtual whole-document
            // selection while the native caret stays zero-length.
            let selection = (textView as? LineNumberTextView)?.virtualSelectionRange ?? range
            let isJSONDocument = parent.language == .json
            let indent = String(repeating: " ", count: min(max(parent.preferences.tabWidth, 1), 8))
            let style: JSONFormatStyle = switch mode {
            case .pretty: .pretty(indent: indent)
            case .minified: .minified
            case .sortedKeys: .prettySortedKeys(indent: indent)
            }
            let text: String = textView.text
            let plan: @Sendable () -> Result<JSONFormatEdit?, Error> = {
                Result {
                    try JSONFormatter.planEdit(
                        in: text,
                        selection: selection,
                        isJSONDocument: isJSONDocument,
                        style: style
                    )
                }
            }

            guard (text as NSString).length >= LargeFilePolicy.largeUTF16Threshold else {
                applyJSONFormat(plan(), mode: mode, to: textView)
                return
            }
            // Large input: format off the main thread, then apply only if the
            // buffer is still exactly what was formatted.
            parent.onJSONNotice(mode.progressMessage)
            let generation = textEditGeneration
            let revision = parent.contentRevision
            let documentID = documentID
            jsonFormatTask = Task.detached(priority: .userInitiated) { [weak self, weak textView] in
                let outcome = plan()
                await MainActor.run {
                    guard let self else { return }
                    self.jsonFormatTask = nil
                    guard let textView else { return }
                    guard self.textEditGeneration == generation,
                          self.parent.contentRevision == revision,
                          self.documentID == documentID
                    else {
                        self.parent.onJSONFormattingError("处理期间文档已被修改，已取消，内容未改动。")
                        return
                    }
                    self.applyJSONFormat(outcome, mode: mode, to: textView)
                }
            }
        }

        private func applyJSONFormat(
            _ outcome: Result<JSONFormatEdit?, Error>,
            mode: JSONFormatMode,
            to textView: UITextView
        ) {
            switch outcome {
            case .success(nil):
                parent.onJSONNotice(mode.unchangedMessage)
            case .success(let edit?):
                guard
                    NSMaxRange(edit.range) <= (textView.text as NSString).length,
                    let start = textView.position(from: textView.beginningOfDocument, offset: edit.range.location),
                    let end = textView.position(from: start, offset: edit.range.length),
                    let textRange = textView.textRange(from: start, to: end)
                else {
                    parent.onJSONFormattingError("文档范围已变化，已取消，内容未改动。")
                    return
                }
                // Column / multi-selection would otherwise hijack the
                // replacement in shouldChangeTextIn and write it per range.
                if let lineNumberTextView = textView as? LineNumberTextView {
                    lineNumberTextView.clearVirtualSelection(notify: false)
                    lineNumberTextView.clearColumnSelection()
                    lineNumberTextView.clearMultiSelections()
                }
                let replacementLength = (edit.replacement as NSString).length
                if let lineNumberTextView = textView as? LineNumberTextView,
                   edit.range.length + replacementLength >= LargeFilePolicy.largeReplacementUTF16Threshold,
                   lineNumberTextView.replaceLargeRange(
                       edit.range,
                       with: edit.replacement,
                       selectsResult: edit.selectsResult,
                       actionName: mode.undoActionName
                   ) {
                    // Handled without UITextView.replace; see replaceLargeRange.
                } else {
                    textView.replace(textRange, withText: edit.replacement)
                    textView.selectedRange = NSRange(
                        location: edit.range.location,
                        length: edit.selectsResult ? replacementLength : 0
                    )
                }
                textViewDidChange(textView)
                if !edit.selectsResult {
                    textView.scrollRangeToVisible(NSRange(location: edit.range.location, length: 0))
                }
                parent.onJSONNotice(edit.wasRepaired
                    ? "\(mode.doneMessage)，并自动修复了尾逗号/单引号/未加引号的键名"
                    : mode.doneMessage)
            case .failure(let error):
                if case let .syntax(_, _, offset, _)? = error as? JSONFormattingError {
                    let caret = NSRange(location: min(offset, (textView.text as NSString).length), length: 0)
                    textView.selectedRange = caret
                    parent.selection = caret
                    textView.scrollRangeToVisible(caret)
                }
                parent.onJSONFormattingError(error.localizedDescription)
            }
        }

        private enum SQLTransformMode {
            case format, minify, uppercaseKeywords, lowercaseKeywords

            var undoActionName: String {
                switch self {
                case .format: "格式化 SQL"
                case .minify: "压缩 SQL"
                case .uppercaseKeywords: "SQL 关键字大写"
                case .lowercaseKeywords: "SQL 关键字小写"
                }
            }

            var doneMessage: String {
                switch self {
                case .format: "已格式化 SQL"
                case .minify: "已压缩 SQL"
                case .uppercaseKeywords: "已将 SQL 关键字转为大写"
                case .lowercaseKeywords: "已将 SQL 关键字转为小写"
                }
            }

            var unchangedMessage: String {
                switch self {
                case .format: "SQL 已是格式化状态，内容未改动"
                case .minify: "SQL 已是压缩状态，内容未改动"
                case .uppercaseKeywords, .lowercaseKeywords: "SQL 关键字未发生变化"
                }
            }

            var progressMessage: String {
                switch self {
                case .format: "正在格式化 SQL…"
                case .minify: "正在压缩 SQL…"
                case .uppercaseKeywords, .lowercaseKeywords: "正在转换 SQL 关键字…"
                }
            }
        }

        private func transformSQL(
            in textView: UITextView,
            range: NSRange,
            mode: SQLTransformMode
        ) {
            guard jsonFormatTask == nil else {
                parent.onJSONNotice("上一次处理仍在进行，请稍候…")
                return
            }
            let selection = (textView as? LineNumberTextView)?.virtualSelectionRange ?? range
            let fullText = textView.textStorage.string
            let nsFull = fullText as NSString
            let targetRange = selection.length > 0
                ? NSIntersectionRange(selection, NSRange(location: 0, length: nsFull.length))
                : NSRange(location: 0, length: nsFull.length)
            guard targetRange.length > 0 else { return }
            let slice = nsFull.substring(with: targetRange)
            let indentWidth = min(max(parent.preferences.tabWidth, 1), 8)
            let selectsResult = selection.length > 0

            let transform: @Sendable () -> String = {
                switch mode {
                case .format:
                    return SQLFormatter.format(slice, indentWidth: indentWidth, uppercaseKeywords: true)
                case .minify:
                    return SQLFormatter.minify(slice)
                case .uppercaseKeywords:
                    return SQLFormatter.transformKeywords(slice, uppercase: true)
                case .lowercaseKeywords:
                    return SQLFormatter.transformKeywords(slice, uppercase: false)
                }
            }

            if targetRange.length < LargeFilePolicy.largeUTF16Threshold {
                let output = transform()
                applyTextReplacement(
                    output,
                    original: slice,
                    range: targetRange,
                    selectsResult: selectsResult,
                    actionName: mode.undoActionName,
                    doneMessage: mode.doneMessage,
                    unchangedMessage: mode.unchangedMessage,
                    to: textView
                )
                return
            }

            parent.onJSONNotice(mode.progressMessage)
            let generation = textEditGeneration
            let revision = parent.contentRevision
            let docID = documentID
            jsonFormatTask = Task.detached(priority: .userInitiated) { [weak self, weak textView] in
                let output = transform()
                await MainActor.run {
                    guard let self else { return }
                    self.jsonFormatTask = nil
                    guard let textView,
                          self.textEditGeneration == generation,
                          self.parent.contentRevision == revision,
                          self.documentID == docID
                    else {
                        self.parent.onJSONNotice("处理期间文档已被修改，已取消，内容未改动。")
                        return
                    }
                    self.applyTextReplacement(
                        output,
                        original: slice,
                        range: targetRange,
                        selectsResult: selectsResult,
                        actionName: mode.undoActionName,
                        doneMessage: mode.doneMessage,
                        unchangedMessage: mode.unchangedMessage,
                        to: textView
                    )
                }
            }
        }

        private func validateSQL(in textView: UITextView) {
            let source = textView.textStorage.string
            let check: @Sendable () -> SQLValidationIssue? = {
                SQLFormatter.validateStructure(source)
            }
            let handle: (SQLValidationIssue?) -> Void = { [weak self, weak textView] issue in
                guard let self, let textView else { return }
                if let issue {
                    let safe = NSRange(location: min(issue.utf16Location, textView.textStorage.length), length: 0)
                    textView.selectedRange = safe
                    self.parent.selection = safe
                    if let editor = textView as? LineNumberTextView {
                        editor.revealRangeIgnoringViewportHold(safe)
                    } else {
                        textView.scrollRangeToVisible(safe)
                    }
                    self.parent.onJSONNotice("SQL 校验失败（第 \(issue.line) 行，列 \(issue.column)）：\(issue.message)")
                } else {
                    self.parent.onJSONNotice("SQL 引号与括号校验通过")
                }
            }
            if textView.textStorage.length < LargeFilePolicy.largeUTF16Threshold {
                handle(check())
                return
            }
            parent.onJSONNotice("正在校验 SQL…")
            Task.detached(priority: .userInitiated) {
                let issue = check()
                await MainActor.run { handle(issue) }
            }
        }

        private func transformJSONEscape(in textView: UITextView, range: NSRange, escape: Bool) {
            let selection = (textView as? LineNumberTextView)?.virtualSelectionRange ?? range
            let nsFull = textView.textStorage.string as NSString
            let targetRange = selection.length > 0
                ? NSIntersectionRange(selection, NSRange(location: 0, length: nsFull.length))
                : NSRange(location: 0, length: nsFull.length)
            guard targetRange.length > 0 else { return }
            let slice = nsFull.substring(with: targetRange)
            let selectsResult = selection.length > 0
            let actionName = escape ? "转义 JSON 字符串" : "反转义 JSON 字符串"
            let done = escape ? "已转义 JSON 字符串" : "已反转义 JSON 字符串"
            let unchanged = "内容未发生变化"
            let run: @Sendable () -> String = {
                escape ? JSONFormatter.escapeString(slice) : JSONFormatter.unescapeString(slice)
            }
            if targetRange.length < LargeFilePolicy.largeUTF16Threshold {
                applyTextReplacement(
                    run(),
                    original: slice,
                    range: targetRange,
                    selectsResult: selectsResult,
                    actionName: actionName,
                    doneMessage: done,
                    unchangedMessage: unchanged,
                    to: textView
                )
                return
            }
            parent.onJSONNotice(escape ? "正在转义…" : "正在反转义…")
            let generation = textEditGeneration
            let revision = parent.contentRevision
            let docID = documentID
            jsonFormatTask = Task.detached(priority: .userInitiated) { [weak self, weak textView] in
                let output = run()
                await MainActor.run {
                    guard let self else { return }
                    self.jsonFormatTask = nil
                    guard let textView,
                          self.textEditGeneration == generation,
                          self.parent.contentRevision == revision,
                          self.documentID == docID else { return }
                    self.applyTextReplacement(
                        output,
                        original: slice,
                        range: targetRange,
                        selectsResult: selectsResult,
                        actionName: actionName,
                        doneMessage: done,
                        unchangedMessage: unchanged,
                        to: textView
                    )
                }
            }
        }

        private func applyTextReplacement(
            _ replacement: String,
            original: String,
            range: NSRange,
            selectsResult: Bool,
            actionName: String,
            doneMessage: String,
            unchangedMessage: String,
            to textView: UITextView
        ) {
            guard replacement != original else {
                parent.onJSONNotice(unchangedMessage)
                return
            }
            let nsLen = textView.textStorage.length
            guard NSMaxRange(range) <= nsLen,
                  let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                  let end = textView.position(from: start, offset: range.length),
                  let textRange = textView.textRange(from: start, to: end)
            else { return }
            if let editor = textView as? LineNumberTextView {
                editor.clearVirtualSelection(notify: false)
                editor.clearColumnSelection()
                editor.clearMultiSelections()
            }
            let replacementLength = (replacement as NSString).length
            if let editor = textView as? LineNumberTextView,
               range.length + replacementLength >= LargeFilePolicy.largeReplacementUTF16Threshold,
               editor.replaceLargeRange(range, with: replacement, selectsResult: selectsResult, actionName: actionName) {
                // Handled without UITextView.replace
            } else {
                textView.replace(textRange, withText: replacement)
                textView.selectedRange = NSRange(location: range.location, length: selectsResult ? replacementLength : 0)
            }
            textViewDidChange(textView)
            parent.onJSONNotice(doneMessage)
        }

        private func transformationAction(
            _ transformation: TextTransformation,
            title: String,
            imageName: String,
            range: NSRange,
            textView: UITextView,
            isEnabled: Bool
        ) -> UIAction {
            UIAction(
                title: title,
                image: UIImage(systemName: imageName),
                attributes: isEnabled ? [] : [.disabled]
            ) { [weak self, weak textView] _ in
                guard let self, let textView else { return }
                self.apply(transformation, to: range, in: textView)
            }
        }

        private func cycleIdentifierCase(in textView: UITextView, selection: NSRange) {
            guard
                let result = IdentifierCaseConverter.cycle(text: textView.text, selection: selection),
                let start = textView.position(from: textView.beginningOfDocument, offset: result.range.location),
                let end = textView.position(from: start, offset: result.range.length),
                let textRange = textView.textRange(from: start, to: end)
            else { return }
            textView.replace(textRange, withText: result.replacement)
            textView.selectedRange = result.selection
            textViewDidChange(textView)
        }

        private func apply(
            _ transformation: TextTransformation,
            to range: NSRange,
            in textView: UITextView
        ) {
            let source = textView.text as NSString
            let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: source.length))
            guard safeRange.length > 0 else { return }
            let replacement = transformation.apply(to: source.substring(with: safeRange))
            guard
                let start = textView.position(from: textView.beginningOfDocument, offset: safeRange.location),
                let end = textView.position(from: start, offset: safeRange.length),
                let textRange = textView.textRange(from: start, to: end)
            else { return }
            textView.replace(textRange, withText: replacement)
            textView.selectedRange = NSRange(
                location: safeRange.location,
                length: (replacement as NSString).length
            )
            textViewDidChange(textView)
        }

        func refreshHighlighting(_ textView: UITextView, force: Bool = false) {
            let styleChanged = lastLanguage != parent.language
                || lastFontSize != parent.preferences.fontSize
                || lastFontName != parent.preferences.fontName
                || lastAppearance != parent.preferences.appearance
                || lastCustomBackground != parent.preferences.customBackgroundHex
                || lastCustomForeground != parent.preferences.customForegroundHex
            if force || styleChanged {
                highlightWorkItem?.cancel()
                highlightWorkItem = nil
                if force {
                    lastHighlightedContentRevision = nil
                    lastHighlightedRange = nil
                }
                scheduleInitialHighlight(textView)
            }
        }

        private func scheduleHighlight(for textView: UITextView) {
            highlightWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self, weak textView] in
                guard let self, let textView, textView.markedTextRange == nil else { return }
                self.highlightWorkItem = nil
                self.highlightNow(textView)
            }
            highlightWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: workItem)
        }

        func scheduleInitialHighlight(_ textView: UITextView) {
            highlightWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self, weak textView] in
                guard let self, let textView, textView.markedTextRange == nil else { return }
                self.highlightWorkItem = nil
                self.highlightNow(textView)
            }
            highlightWorkItem = workItem
            DispatchQueue.main.async(execute: workItem)
        }

        func highlightNow(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            let editor = textView as? LineNumberTextView
            let appearance = parent.preferences.appearance
            let paragraphChanged = appliedParagraphLineSpacing != parent.preferences.lineSpacing
                || appliedParagraphAlignment != parent.preferences.textAlignment
            guard
                lastHighlightedContentRevision != parent.contentRevision
                    || lastLanguage != parent.language
                    || lastFontSize != parent.preferences.fontSize
                    || lastFontName != parent.preferences.fontName
                    || lastAppearance != appearance
                    || lastCustomBackground != parent.preferences.customBackgroundHex
                    || lastCustomForeground != parent.preferences.customForegroundHex
                    || paragraphChanged
            else { return }

            let font = UIFont(
                name: parent.preferences.fontName,
                size: CGFloat(parent.preferences.fontSize)
            ) ?? UIFont.monospacedSystemFont(
                ofSize: CGFloat(parent.preferences.fontSize),
                weight: .regular
            )
            let palette = EditorPalette.resolve(
                appearance: appearance,
                traits: textView.traitCollection,
                customBackgroundHex: parent.preferences.customBackgroundHex,
                customForegroundHex: parent.preferences.customForegroundHex
            )

            let wantsCustomParagraph = parent.preferences.lineSpacing != 0 || parent.preferences.textAlignment != .leading
            var typing: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: palette.foreground
            ]
            if wantsCustomParagraph {
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineSpacing = CGFloat(parent.preferences.lineSpacing)
                switch parent.preferences.textAlignment {
                case .leading: paragraph.alignment = .left
                case .center: paragraph.alignment = .center
                case .trailing: paragraph.alignment = .right
                }
                typing[.paragraphStyle] = paragraph
            }
            textView.typingAttributes = typing

            // Only touch NSTextStorage paragraphStyle when custom metrics are
            // active (or cleared back to default) and the buffer is not huge.
            // Applying paragraphStyle across megabytes on every edit forces
            // TextKit to walk and invalidate the entire layout.
            let storageLength = textView.textStorage.length
            let shouldWriteParagraph = paragraphChanged
                && (wantsCustomParagraph || appliedParagraphLineSpacing != nil)
                && storageLength > 0
                && storageLength < EditorPerformance.deferredProcessingUTF16Length
            if shouldWriteParagraph {
                editor?.beginPreservingViewport(.highlight)
                let selectedRange = textView.selectedRange
                let paragraph = NSMutableParagraphStyle()
                paragraph.lineSpacing = CGFloat(parent.preferences.lineSpacing)
                switch parent.preferences.textAlignment {
                case .leading: paragraph.alignment = .left
                case .center: paragraph.alignment = .center
                case .trailing: paragraph.alignment = .right
                }
                textView.textStorage.addAttribute(
                    .paragraphStyle,
                    value: paragraph,
                    range: NSRange(location: 0, length: storageLength)
                )
                textView.selectedRange = selectedRange
                editor?.reapplyViewportAnchor()
                DispatchQueue.main.async { [weak editor] in
                    editor?.reapplyViewportAnchor()
                    editor?.endPreservingViewport(.highlight)
                }
            }
            appliedParagraphLineSpacing = parent.preferences.lineSpacing
            appliedParagraphAlignment = parent.preferences.textAlignment

            if let editor {
                highlightViewport(editor, palette: palette, force: true)
            } else {
                SyntaxHighlighter.apply(to: textView, language: parent.language, font: font, palette: palette)
            }

            if !searchHighlightRanges.isEmpty || !appliedSearchHighlightRanges.isEmpty || currentSearchHighlightRange != nil {
                applySearchHighlights(to: textView)
            }
            refreshBracketHighlight(textView)

            lastHighlightedContentRevision = parent.contentRevision
            lastLanguage = parent.language
            lastFontSize = parent.preferences.fontSize
            lastFontName = parent.preferences.fontName
            lastAppearance = appearance
            lastCustomBackground = parent.preferences.customBackgroundHex
            lastCustomForeground = parent.preferences.customForegroundHex
        }

        private func needsViewportSyntaxLayer(for totalLength: Int) -> Bool {
            guard parent.language != .plainText, totalLength > 0 else { return false }
            let tier = LargeFilePolicy.tier(byteCount: 0, utf16Length: totalLength)
            return !LargeFilePolicy.disablesSyntaxHighlight(tier, language: parent.language)
        }

        private func scheduleViewportHighlights(for editor: LineNumberTextView) {
            guard !editor.isUserDraggingScrollbar else {
                viewportHighlightWorkItem?.cancel()
                viewportHighlightWorkItem = nil
                return
            }
            let totalLength = editor.textStorage.length
            let hasSyntax = needsViewportSyntaxLayer(for: totalLength)
            let hasSearch = !searchHighlightRanges.isEmpty || currentSearchHighlightRange != nil
            let hasSmart = smartHighlightTerm != nil && !hasSearch
            guard hasSyntax || hasSmart else { return }

            // Debounce without querying TextKit layout on every scroll frame so
            // 120Hz trackpad/scrollbar drags stay completely unblocked.
            viewportHighlightWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self, weak editor] in
                guard let self, let editor, self.textView === editor else { return }
                self.viewportHighlightWorkItem = nil
                if self.needsViewportSyntaxLayer(for: editor.textStorage.length) {
                    self.highlightViewportIfNeeded(editor)
                }
                if !self.searchHighlightRanges.isEmpty || self.currentSearchHighlightRange != nil {
                    // Underlay redraws itself on viewport change; nothing to do.
                } else if self.smartHighlightTerm != nil {
                    self.applySmartHighlightsIfNeeded(editor)
                }
            }
            viewportHighlightWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.045, execute: work)
        }

        private func withPreservedHighlightViewport(
            _ editor: LineNumberTextView?,
            _ body: () -> Void
        ) {
            guard let editor else {
                body()
                return
            }
            // Hold synchronously only across `body()` so TextKit attribute edits
            // never shift the offset, while NEVER lingering across a run-loop
            // tick where it would fight an active user scrollbar drag.
            let savedOffset = editor.contentOffset
            editor.beginPreservingViewport(.highlight)
            body()
            editor.restoreExactContentOffset(savedOffset)
            editor.endPreservingViewport(.highlight)
        }

        private func highlightViewportIfNeeded(_ editor: LineNumberTextView) {
            let visible = editor.visibleHighlightCharacterRange(bufferScreens: 0.25)
            guard visible.length > 0 else { return }
            if let covered = lastHighlightedRange,
               covered.location <= visible.location,
               NSMaxRange(covered) >= NSMaxRange(visible) {
                return
            }
            let palette = EditorPalette.resolve(
                appearance: parent.preferences.appearance,
                traits: editor.traitCollection,
                customBackgroundHex: parent.preferences.customBackgroundHex,
                customForegroundHex: parent.preferences.customForegroundHex
            )
            highlightViewport(editor, palette: palette, force: false)
        }

        private func highlightViewport(
            _ editor: LineNumberTextView,
            palette: EditorPalette,
            force: Bool
        ) {
            let totalLength = editor.textStorage.length
            guard totalLength > 0 else {
                lastHighlightedRange = nil
                return
            }
            let tier = LargeFilePolicy.tier(byteCount: 0, utf16Length: totalLength)
            if tier == .huge {
                if force {
                    let band = editor.visibleHighlightCharacterRange(bufferScreens: 1.0)
                    if band.length > 0 {
                        withPreservedHighlightViewport(editor) {
                            editor.textStorage.beginEditing()
                            editor.textStorage.addAttribute(.foregroundColor, value: palette.foreground, range: band)
                            editor.textStorage.endEditing()
                        }
                    }
                }
                lastHighlightedRange = nil
                return
            }
            let targetRange = totalLength <= 16_384
                ? NSRange(location: 0, length: totalLength)
                : editor.visibleHighlightCharacterRange(bufferScreens: 1.0)
            guard targetRange.length > 0 else { return }
            withPreservedHighlightViewport(editor) {
                SyntaxHighlighter.applyTemporary(
                    to: editor,
                    language: parent.language,
                    palette: palette,
                    characterRange: targetRange,
                    foldedRanges: editor.collapsedFoldRanges
                )
            }
            lastHighlightedRange = targetRange
        }

        private func applySearchHighlightsIfNeeded(_ editor: LineNumberTextView) {
            let visible = editor.visibleHighlightCharacterRange(bufferScreens: 0.25)
            guard visible.length > 0 else { return }
            if let covered = lastSearchHighlightedRange,
               covered.location <= visible.location,
               NSMaxRange(covered) >= NSMaxRange(visible) {
                return
            }
            applySearchHighlights(to: editor)
        }

        private func applySearchHighlights(to textView: UITextView) {
            let storage = textView.textStorage
            let totalLength = storage.length
            let fullRange = NSRange(location: 0, length: totalLength)

            // Clear any smart highlights when search highlights take over so
            // background colours never fight each other.
            if (!searchHighlightRanges.isEmpty || currentSearchHighlightRange != nil),
               !appliedSmartHighlightRanges.isEmpty {
                clearSmartHighlights(in: textView)
            }

            // Fast path: nothing painted previously and no active search highlights.
            if appliedSearchHighlightRanges.isEmpty && searchHighlightRanges.isEmpty && currentSearchHighlightRange == nil {
                (textView as? LineNumberTextView)?.setSearchHighlights([], current: nil)
                lastSearchHighlightedRange = nil
                return
            }

            let editor = textView as? LineNumberTextView
            // Paint-only path: search matches are drawn by a lightweight
            // underlay view beneath the text canvas. Mutating NSTextStorage
            // attributes forced TextKit to invalidate, re-rasterize every text
            // tile and recompute background rect arrays on each click/scroll.
            if let editor {
                if !appliedSearchHighlightRanges.isEmpty {
                    withPreservedHighlightViewport(editor) {
                        storage.beginEditing()
                        for previous in appliedSearchHighlightRanges {
                            let safe = NSIntersectionRange(previous, fullRange)
                            if safe.length > 0 {
                                storage.removeAttribute(.backgroundColor, range: safe)
                                storage.removeAttribute(.underlineStyle, range: safe)
                                storage.removeAttribute(.underlineColor, range: safe)
                            }
                        }
                        storage.endEditing()
                    }
                    appliedSearchHighlightRanges.removeAll(keepingCapacity: true)
                }
                editor.setSearchHighlights(
                    searchHighlightRanges,
                    current: currentSearchHighlightRange.map { NSIntersectionRange($0, fullRange) }
                )
                lastSearchHighlightedRange = nil
                return
            }
            let visibleRange = fullRange
            withPreservedHighlightViewport(editor) {
                storage.beginEditing()

                // Clear only previously highlighted ranges instead of walking the
                // entire NSTextStorage.
                for previous in appliedSearchHighlightRanges {
                    let safe = NSIntersectionRange(previous, fullRange)
                    if safe.length > 0 {
                        storage.removeAttribute(.backgroundColor, range: safe)
                        storage.removeAttribute(.underlineStyle, range: safe)
                        storage.removeAttribute(.underlineColor, range: safe)
                    }
                }
                appliedSearchHighlightRanges.removeAll(keepingCapacity: true)

                if totalLength > 0 {
                    let marker = UIColor.systemYellow.withAlphaComponent(0.30)
                    let currentMarker = UIColor.systemOrange.withAlphaComponent(0.76)

                    // Only paint matches that intersect the visible viewport band.
                    let visibleEnd = NSMaxRange(visibleRange)
                    lastSearchHighlightedRange = (!searchHighlightRanges.isEmpty || currentSearchHighlightRange != nil)
                        ? visibleRange
                        : nil

                    if !searchHighlightRanges.isEmpty {
                        // Binary search for the first match whose end >= visibleRange.location.
                        var low = 0
                        var high = searchHighlightRanges.count
                        while low < high {
                            let mid = low + (high - low) / 2
                            if NSMaxRange(searchHighlightRanges[mid]) < visibleRange.location {
                                low = mid + 1
                            } else {
                                high = mid
                            }
                        }
                        var idx = low
                        while idx < searchHighlightRanges.count {
                            let range = searchHighlightRanges[idx]
                            if range.location > visibleEnd { break }
                            let safe = NSIntersectionRange(range, fullRange)
                            if safe.length > 0 {
                                storage.addAttribute(.backgroundColor, value: marker, range: safe)
                                appliedSearchHighlightRanges.append(safe)
                            }
                            idx += 1
                        }
                    }

                    if let current = currentSearchHighlightRange {
                        let safe = NSIntersectionRange(current, fullRange)
                        if safe.length > 0 {
                            storage.addAttributes([
                                .backgroundColor: currentMarker,
                                .underlineStyle: NSUnderlineStyle.single.rawValue,
                                .underlineColor: UIColor.systemOrange
                            ], range: safe)
                            appliedSearchHighlightRanges.append(safe)
                        }
                    }
                }

                storage.endEditing()
            }
        }

        // MARK: - Smart Highlighting (Viewport-Scoped, O(viewport))

        private static func isSmartHighlightWordUnit(_ unit: unichar) -> Bool {
            if (unit >= 0x30 && unit <= 0x39)
                || (unit >= 0x41 && unit <= 0x5A)
                || (unit >= 0x61 && unit <= 0x7A)
                || unit == 0x5F {
                return true
            }
            // Treat CJK / non-ASCII letters as word units unless whitespace/punctuation.
            if unit >= 0x80 {
                if let scalar = UnicodeScalar(unit) {
                    return !CharacterSet.whitespacesAndNewlines.contains(scalar)
                        && !CharacterSet.punctuationCharacters.contains(scalar)
                        && !CharacterSet.symbols.contains(scalar)
                }
            }
            return false
        }

        private func scheduleSmartHighlight(for textView: UITextView) {
            smartHighlightWorkItem?.cancel()
            smartHighlightWorkItem = nil

            guard parent.preferences.smartHighlightEnabled,
                  searchHighlightRanges.isEmpty,
                  currentSearchHighlightRange == nil else {
                if !appliedSmartHighlightRanges.isEmpty || smartHighlightTerm != nil {
                    clearSmartHighlights(in: textView)
                }
                return
            }

            let selection = textView.selectedRange
            guard selection.length >= 2, selection.length <= 128 else {
                if !appliedSmartHighlightRanges.isEmpty || smartHighlightTerm != nil {
                    clearSmartHighlights(in: textView)
                }
                return
            }

            let work = DispatchWorkItem { [weak self, weak textView] in
                guard let self, let textView, self.textView === textView else { return }
                self.smartHighlightWorkItem = nil
                self.updateSmartHighlightFromSelection(in: textView)
            }
            smartHighlightWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: work)
        }

        private func updateSmartHighlightFromSelection(in textView: UITextView) {
            guard parent.preferences.smartHighlightEnabled,
                  searchHighlightRanges.isEmpty,
                  currentSearchHighlightRange == nil else {
                clearSmartHighlights(in: textView)
                return
            }
            let storage = textView.textStorage
            let totalLength = storage.length
            let selection = textView.selectedRange
            guard selection.length >= 2,
                  selection.length <= 128,
                  NSMaxRange(selection) <= totalLength else {
                clearSmartHighlights(in: textView)
                return
            }

            let nsText = storage.string as NSString
            let candidate = nsText.substring(with: selection)
            if candidate.contains("\n") || candidate.contains("\r") {
                clearSmartHighlights(in: textView)
                return
            }
            guard !candidate.trimmingCharacters(in: .whitespaces).isEmpty else {
                clearSmartHighlights(in: textView)
                return
            }

            var allWordUnits = true
            for idx in 0..<selection.length {
                if !Self.isSmartHighlightWordUnit(nsText.character(at: selection.location + idx)) {
                    allWordUnits = false
                    break
                }
            }
            let leftBoundary = selection.location == 0
                || !Self.isSmartHighlightWordUnit(nsText.character(at: selection.location - 1))
            let rightIndex = NSMaxRange(selection)
            let rightBoundary = rightIndex >= totalLength
                || !Self.isSmartHighlightWordUnit(nsText.character(at: rightIndex))

            smartHighlightTerm = candidate
            smartHighlightWordOnly = allWordUnits && leftBoundary && rightBoundary
            smartHighlightSourceRange = selection
            applySmartHighlights(to: textView)
        }

        private func clearSmartHighlights(in textView: UITextView) {
            smartHighlightTerm = nil
            smartHighlightSourceRange = nil
            lastSmartHighlightedRange = nil
            guard !appliedSmartHighlightRanges.isEmpty else { return }
            let storage = textView.textStorage
            let fullRange = NSRange(location: 0, length: storage.length)
            let editor = textView as? LineNumberTextView
            withPreservedHighlightViewport(editor) {
                storage.beginEditing()
                for previous in appliedSmartHighlightRanges {
                    let safe = NSIntersectionRange(previous, fullRange)
                    if safe.length > 0 {
                        storage.removeAttribute(.backgroundColor, range: safe)
                    }
                }
                appliedSmartHighlightRanges.removeAll(keepingCapacity: true)
                storage.endEditing()
            }
        }

        private func applySmartHighlightsIfNeeded(_ editor: LineNumberTextView) {
            guard smartHighlightTerm != nil else { return }
            let visible = editor.visibleHighlightCharacterRange(bufferScreens: 0.25)
            guard visible.length > 0 else { return }
            if let covered = lastSmartHighlightedRange,
               covered.location <= visible.location,
               NSMaxRange(covered) >= NSMaxRange(visible) {
                return
            }
            applySmartHighlights(to: editor)
        }

        private func applySmartHighlights(to textView: UITextView) {
            guard let term = smartHighlightTerm, !term.isEmpty else {
                clearSmartHighlights(in: textView)
                return
            }
            let storage = textView.textStorage
            let totalLength = storage.length
            let fullRange = NSRange(location: 0, length: totalLength)
            guard totalLength > 0 else { return }

            let editor = textView as? LineNumberTextView
            let visibleRange = editor?.visibleHighlightCharacterRange(bufferScreens: 1.0) ?? fullRange
            let searchRange = NSIntersectionRange(visibleRange, fullRange)
            guard searchRange.length > 0 else { return }

            let nsText = storage.string as NSString
            let wordOnly = smartHighlightWordOnly
            let sourceRange = smartHighlightSourceRange
            var matches: [NSRange] = []
            matches.reserveCapacity(32)
            let maxVisibleMatches = 160

            var cursor = searchRange.location
            let searchEnd = NSMaxRange(searchRange)
            while cursor < searchEnd && matches.count < maxVisibleMatches {
                let remaining = NSRange(location: cursor, length: searchEnd - cursor)
                let found = nsText.range(of: term, options: [.literal], range: remaining)
                if found.location == NSNotFound || found.length == 0 { break }
                let after = NSMaxRange(found)
                let validBoundary: Bool
                if wordOnly {
                    let leftOK = found.location == 0
                        || !Self.isSmartHighlightWordUnit(nsText.character(at: found.location - 1))
                    let rightOK = after >= totalLength
                        || !Self.isSmartHighlightWordUnit(nsText.character(at: after))
                    validBoundary = leftOK && rightOK
                } else {
                    validBoundary = true
                }
                if validBoundary, sourceRange != found {
                    matches.append(found)
                }
                cursor = max(after, cursor + 1)
            }

            lastSmartHighlightedRange = searchRange
            if matches.isEmpty && appliedSmartHighlightRanges.isEmpty { return }

            let tint = UIColor.systemTeal.withAlphaComponent(0.24)
            withPreservedHighlightViewport(editor) {
                storage.beginEditing()
                for previous in appliedSmartHighlightRanges {
                    let safe = NSIntersectionRange(previous, fullRange)
                    if safe.length > 0 {
                        storage.removeAttribute(.backgroundColor, range: safe)
                    }
                }
                appliedSmartHighlightRanges.removeAll(keepingCapacity: true)
                for match in matches {
                    let safe = NSIntersectionRange(match, fullRange)
                    if safe.length > 0 {
                        storage.addAttribute(.backgroundColor, value: tint, range: safe)
                        appliedSmartHighlightRanges.append(safe)
                    }
                }
                storage.endEditing()
            }
        }
    }
}

enum EditorNativeAction {
    case undo, redo, cut, copy, paste, selectAll, clearColumnSelection
    case selectNextOccurrence, clearMultiSelections, cycleIdentifierCase
    case deleteJSONValue, foldCurrentJSON, foldAllJSON, unfoldAllJSON, formatJSON, minifyJSON, sortJSONKeys
    case escapeJSON, unescapeJSON, copyCurrentJSONPath
    case jumpToMatchingBracket, selectBracketBlock
    case formatSQL, minifySQL, uppercaseSQLKeywords, lowercaseSQLKeywords, validateSQL

    /// Commands that mutate the text buffer and must be blocked in read-only mode.
    var mutatesBuffer: Bool {
        switch self {
        case .undo, .redo, .cut, .paste, .cycleIdentifierCase,
             .deleteJSONValue, .formatJSON, .minifyJSON, .sortJSONKeys,
             .escapeJSON, .unescapeJSON,
             .formatSQL, .minifySQL, .uppercaseSQLKeywords, .lowercaseSQLKeywords:
            true
        default:
            false
        }
    }

    /// Commands that act on the active document even when no editor has
    /// keyboard focus (menu bar, toolbar, command palette, JSON toolbox).
    var worksWithoutEditorFocus: Bool {
        switch self {
        case .deleteJSONValue, .foldCurrentJSON, .foldAllJSON, .unfoldAllJSON,
             .formatJSON, .minifyJSON, .sortJSONKeys, .escapeJSON, .unescapeJSON,
             .copyCurrentJSONPath, .jumpToMatchingBracket, .selectBracketBlock,
             .formatSQL, .minifySQL, .uppercaseSQLKeywords, .lowercaseSQLKeywords,
             .validateSQL, .cycleIdentifierCase:
            true
        default:
            false
        }
    }
}

struct EditorBracketMatchInfo: Equatable {
    let openingSymbol: String
    let closingSymbol: String
    let matchedLocation: Int
    let matchedLine: Int
    let spanLines: Int
    let isOffscreen: Bool
}

struct EditorBracketMatchUpdate {
    let documentID: UUID
    let info: EditorBracketMatchInfo?
}

/// Routing info attached to `.editorNativeAction` notifications.
struct EditorNativeActionRequest {
    private static let documentIDKey = "documentID"
    private static let explicitKey = "explicitTarget"
    private static let requestIDKey = "requestID"

    var documentID: UUID?
    /// When true only the editor showing `documentID` handles the action.
    var isExplicitTarget = false
    var requestID: UUID?

    init(documentID: UUID?, isExplicitTarget: Bool = false) {
        self.documentID = documentID
        self.isExplicitTarget = isExplicitTarget
        self.requestID = UUID()
    }

    init(userInfo: [AnyHashable: Any]?) {
        documentID = userInfo?[Self.documentIDKey] as? UUID
        isExplicitTarget = userInfo?[Self.explicitKey] as? Bool ?? false
        requestID = userInfo?[Self.requestIDKey] as? UUID
    }

    var userInfo: [AnyHashable: Any] {
        var info: [AnyHashable: Any] = [Self.explicitKey: isExplicitTarget]
        if let documentID { info[Self.documentIDKey] = documentID }
        if let requestID { info[Self.requestIDKey] = requestID }
        return info
    }

    static func post(_ action: EditorNativeAction, documentID: UUID?, explicit: Bool = false) {
        NotificationCenter.default.post(
            name: .editorNativeAction,
            object: action,
            userInfo: EditorNativeActionRequest(documentID: documentID, isExplicitTarget: explicit).userInfo
        )
    }
}

extension Notification.Name {
    static let editorNativeAction = Notification.Name("NotepadPlus.editorNativeAction")
    static let workspaceWillActivateDocument = Notification.Name("NotepadPlus.workspaceWillActivateDocument")
    static let searchAllRequested = Notification.Name("NotepadPlus.searchAllRequested")
    static let markAllSearchRequested = Notification.Name("NotepadPlus.markAllSearchRequested")
    static let clearSearchMarksRequested = Notification.Name("NotepadPlus.clearSearchMarksRequested")
    static let editorSearchRevealSelection = Notification.Name("NotepadPlus.editorSearchRevealSelection")
    static let editorSearchHighlightsChanged = Notification.Name("NotepadPlus.editorSearchHighlightsChanged")
    static let editorSearchReplaceText = Notification.Name("NotepadPlus.editorSearchReplaceText")
    static let editorExternalContentReloaded = Notification.Name("NotepadPlus.editorExternalContentReloaded")
    static let editorTailReloaded = Notification.Name("NotepadPlus.editorTailReloaded")
}

struct SearchReplacementRequest {
    let documentID: UUID
    let originalText: String
    let text: String
    let selection: NSRange
}

struct SearchSelectionRequest {
    let documentID: UUID
    let selection: NSRange
}

struct SearchHighlightRequest {
    let documentID: UUID
    let ranges: [NSRange]
    /// Distinct “current” match so next/previous navigation is visible in the
    /// buffer, not only in the find bar counter.
    var currentRange: NSRange? = nil
}

/// A one-shot search reveal can arrive before SwiftUI has attached the new
/// editor coordinator. Keep it by document until that coordinator is ready.
final class SearchRevealStore {
    static let shared = SearchRevealStore()
    private var pending: [UUID: NSRange] = [:]

    func set(_ selection: NSRange, for documentID: UUID) {
        pending[documentID] = selection
    }

    func consume(for documentID: UUID) -> NSRange? {
        defer { pending[documentID] = nil }
        return pending[documentID]
    }
}

/// Keeps the latest viewport independently of SwiftUI's update timing. A tab
/// can be replaced before the old representable's callback has propagated
/// through the workspace, so the UIKit-to-UIKit handoff needs a synchronous
/// per-document cache as well.
final class ScrollPositionStore {
    static let shared = ScrollPositionStore()

    private let store = DocumentScrollPositionStore()

    func set(
        _ offset: CGPoint,
        anchorLocation: Int = 0,
        anchorPixelDelta: CGFloat = 0,
        for documentID: UUID
    ) {
        store.set(
            EditorScrollPosition(
                x: offset.x,
                y: offset.y,
                anchorLocation: anchorLocation,
                anchorPixelDelta: Double(anchorPixelDelta)
            ),
            for: documentID
        )
    }

    func offset(for documentID: UUID) -> CGPoint? {
        guard let offset = store.offset(for: documentID) else { return nil }
        return CGPoint(x: offset.x, y: offset.y)
    }

    func position(for documentID: UUID) -> EditorScrollPosition? {
        store.offset(for: documentID)
    }

    func remove(for documentID: UUID) {
        store.remove(for: documentID)
        EditorTextViewPool.shared.evict(documentID: documentID)
    }
}

final class LineNumberTextView: UITextView {
    /// The editor that currently owns keyboard focus, if any.
    static weak var focusedEditor: LineNumberTextView?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { Self.focusedEditor = self }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned, Self.focusedEditor === self { Self.focusedEditor = nil }
        return resigned
    }

    /// Handles the standard document-close command at the text view responder
    /// level. Mac Catalyst can route ⌘W to the window responder before the
    /// SwiftUI `CommandGroup` item is considered, so the menu binding alone is
    /// not reliable while the editor is first responder.
    var onCloseDocumentCommand: (() -> Void)?
    var onFindCommand: (() -> Void)?

    deinit {
        jsonFoldWorkItem?.cancel()
    }
    var onReplaceCommand: (() -> Void)?

    #if targetEnvironment(macCatalyst)
    override var keyCommands: [UIKeyCommand]? {
        var commands = super.keyCommands ?? []
        if closeCommandIsEnabled {
            commands.append(
                UIKeyCommand(
                    input: "w",
                    modifierFlags: [.command],
                    action: #selector(handleCloseDocumentCommand),
                    discoverabilityTitle: "关闭当前文档"
                )
            )
        }
        commands.append(
            UIKeyCommand(
                input: "f",
                modifierFlags: [.command],
                action: #selector(handleFindCommand),
                discoverabilityTitle: "查找与替换"
            )
        )
        commands.append(
            UIKeyCommand(
                input: "h",
                modifierFlags: [.command],
                action: #selector(handleReplaceCommand),
                discoverabilityTitle: "替换"
            )
        )
        return commands
    }

    @objc private func handleCloseDocumentCommand() {
        onCloseDocumentCommand?()
    }

    @objc private func handleFindCommand() {
        onFindCommand?()
    }

    @objc private func handleReplaceCommand() {
        onReplaceCommand?()
    }
    #endif

    var closeCommandIsEnabled = true

    var gutterWidth: CGFloat {
        rebuildLineNumberCacheIfNeeded()
        let pointSize = max((font?.pointSize ?? 15) - 2, 9)
        let digits = max(2, String(max(cachedLineStarts.count, 1)).count)
        if let cached = cachedGutterWidth, cached.pointSize == pointSize, cached.digits == digits {
            return cached.width
        }
        let font = UIFont.monospacedDigitSystemFont(ofSize: pointSize, weight: .regular)
        let sample = String(repeating: "8", count: digits) as NSString
        let width = max(42, ceil(sample.size(withAttributes: [.font: font]).width) + 18)
        cachedGutterWidth = (pointSize, digits, width)
        return width
    }
    private var cachedGutterWidth: (pointSize: CGFloat, digits: Int, width: CGFloat)?
    /// Line numbers live in their own narrow view so a scroll frame repaints
    /// a gutter-sized strip. Drawing them in the text view itself forced the
    /// whole viewport to be re-rasterized on the CPU for every frame.
    private var gutterView: LineNumberGutterView?
    /// Paint-only overlays (virtual Select All, column selection, multi-carets,
    /// whitespace glyphs) live in their own lightweight viewport-sized overlay
    /// view so scrolling NEVER triggers `UITextView.setNeedsDisplay()`.
    private var overlayView: EditorOverlayView?
    /// Search matches are painted beneath the text canvas so the text tiles
    /// are never re-rasterized when the current match or viewport changes.
    private var searchUnderlayView: SearchHighlightUnderlayView?
    private var searchUnderlayRanges: [NSRange] = []
    private var searchUnderlayCurrent: NSRange?

    func setSearchHighlights(_ ranges: [NSRange], current: NSRange?) {
        let changed = searchUnderlayCurrent != current
            || searchUnderlayRanges.count != ranges.count
            || searchUnderlayRanges.first != ranges.first
            || searchUnderlayRanges.last != ranges.last
        searchUnderlayRanges = ranges
        searchUnderlayCurrent = (current?.length ?? 0) > 0 ? current : nil
        guard changed || searchUnderlayView?.isHidden == true else { return }
        updateSearchUnderlay(force: true)
    }

    private func updateSearchUnderlay(force: Bool = false) {
        guard window != nil else { return }
        guard !searchUnderlayRanges.isEmpty || searchUnderlayCurrent != nil else {
            searchUnderlayView?.isHidden = true
            return
        }
        let underlay: SearchHighlightUnderlayView
        if let existing = searchUnderlayView {
            underlay = existing
        } else {
            underlay = SearchHighlightUnderlayView()
            underlay.owner = self
            insertSubview(underlay, at: 0)
            searchUnderlayView = underlay
        }
        if underlay.isHidden {
            underlay.isHidden = false
        }
        if let index = subviews.firstIndex(of: underlay), index != 0 {
            insertSubview(underlay, at: 0)
        }
        // A 3-screen band: scrolling inside it needs no redraw at all.
        let visibleHeight = max(bounds.height, 1)
        let band = underlay.frame
        let covers = band.minX == bounds.minX
            && band.width == bounds.width
            && band.minY <= bounds.minY
            && band.maxY >= bounds.maxY
            && band.height == visibleHeight * 3
        if covers && !force { return }
        if !covers {
            underlay.frame = CGRect(
                x: bounds.minX,
                y: bounds.minY - visibleHeight,
                width: bounds.width,
                height: visibleHeight * 3
            )
        }
        underlay.setNeedsDisplay()
    }

    /// Draws search matches intersecting `band` (content coordinates).
    fileprivate func drawSearchUnderlay(in band: CGRect) {
        guard textStorage.length > 0, layoutManager.numberOfGlyphs > 0 else { return }
        let inset = textContainerInset
        let containerRect = CGRect(
            x: max(0, band.minX - inset.left),
            y: max(0, band.minY - inset.top),
            width: band.width,
            height: band.height
        )
        let glyphs = isUserDraggingScrollbar
            ? layoutManager.glyphRange(forBoundingRectWithoutAdditionalLayout: containerRect, in: textContainer)
            : layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        guard glyphs.length > 0 else { return }
        let chars = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let start = chars.location
        let end = NSMaxRange(chars)
        let dark = traitCollection.userInterfaceStyle == .dark
        let marker = UIColor.systemYellow.withAlphaComponent(dark ? 0.32 : 0.42)
        let currentFill = UIColor.systemOrange.withAlphaComponent(dark ? 0.70 : 0.62)

        func paint(_ rect: CGRect, color: UIColor, underline: Bool) {
            let r = rect.offsetBy(dx: inset.left, dy: inset.top)
            guard r.intersects(band) else { return }
            UIBezierPath(roundedRect: r.insetBy(dx: -0.5, dy: 0.5), cornerRadius: 2).fill()
            if underline {
                UIColor.systemOrange.setFill()
                UIRectFill(CGRect(x: r.minX, y: r.maxY - 1.5, width: r.width, height: 1.5))
                color.setFill()
            }
        }

        func fill(_ range: NSRange, color: UIColor, underline: Bool) {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { return }
            color.setFill()
            // `enumerateEnclosingRects` resolves insertion points per character
            // and dominated jump redraws; single-fragment matches (nearly all
            // of them) only need the fragment rect plus two glyph locations.
            var fragmentGlyphs = NSRange(location: 0, length: 0)
            let fragment = layoutManager.lineFragmentRect(
                forGlyphAt: glyphRange.location,
                effectiveRange: &fragmentGlyphs,
                withoutAdditionalLayout: true
            )
            let matchEnd = NSMaxRange(glyphRange)
            if !fragment.isEmpty, fragmentGlyphs.length > 0, matchEnd <= NSMaxRange(fragmentGlyphs) {
                let startX = layoutManager.location(forGlyphAt: glyphRange.location).x
                let endX: CGFloat
                if matchEnd < NSMaxRange(fragmentGlyphs) {
                    endX = layoutManager.location(forGlyphAt: matchEnd).x
                } else {
                    let used = layoutManager.lineFragmentUsedRect(
                        forGlyphAt: glyphRange.location,
                        effectiveRange: nil,
                        withoutAdditionalLayout: true
                    )
                    endX = used.maxX - fragment.minX
                }
                if endX > startX {
                    paint(
                        CGRect(x: fragment.minX + startX, y: fragment.minY, width: endX - startX, height: fragment.height),
                        color: color,
                        underline: underline
                    )
                    return
                }
            }
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: glyphRange,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: textContainer
            ) { rect, _ in
                paint(rect, color: color, underline: underline)
            }
        }

        if !searchUnderlayRanges.isEmpty {
            var low = 0
            var high = searchUnderlayRanges.count
            while low < high {
                let mid = low + (high - low) / 2
                if NSMaxRange(searchUnderlayRanges[mid]) < start { low = mid + 1 } else { high = mid }
            }
            var idx = low
            var drawn = 0
            while idx < searchUnderlayRanges.count, drawn < 2_000 {
                let range = searchUnderlayRanges[idx]
                if range.location > end { break }
                if range != searchUnderlayCurrent, range.length > 0, NSMaxRange(range) <= textStorage.length {
                    fill(range, color: marker, underline: false)
                    drawn += 1
                }
                idx += 1
            }
        }
        if let current = searchUnderlayCurrent,
           NSMaxRange(current) <= textStorage.length,
           NSMaxRange(current) >= start, current.location <= end {
            fill(current, color: currentFill, underline: true)
        }
    }
    /// The gutter is not repainted while scrolling, so any change in where
    /// lines sit (edits, highlighting, wrapping, lazily laid-out text) must
    /// repaint it.
    private let gutterLayoutObserver = GutterLayoutObserver()
    fileprivate var isDrawingGutter = false

    fileprivate func textLayoutDidChange() {
        guard !isDrawingGutter else { return }
        gutterView?.setNeedsDisplay()
        if hasScrollingOverlays { overlayView?.setNeedsDisplay() }
        if let searchUnderlayView, !searchUnderlayView.isHidden, !isDrawingSearchUnderlay {
            searchUnderlayView.setNeedsDisplay()
        }
    }
    fileprivate var isDrawingSearchUnderlay = false
    /// Paint-only overlays drawn by `overlayView` in content coordinates.
    fileprivate var hasScrollingOverlays: Bool {
        virtualSelectionRange != nil || hasColumnSelection || !multiSelections.isEmpty || showWhitespace
    }
    private var lastLayoutSize: CGSize = .zero

    var collapsedFoldRanges: [NSRange] {
        foldedJSONSnapshots.map(\.range)
    }

    func buildRectangularSelection(anchor: Int, head: Int) -> RectangularSelection {
        rebuildLineNumberCacheIfNeeded()
        return RectangularSelectionEngine.selection(
            in: textStorage.string as NSString,
            lineStarts: cachedLineStarts,
            anchor: anchor,
            head: head
        )
    }

    /// Returns the character range covering the current visible viewport plus
    /// `bufferScreens` above and below, expanded to whole lines and capped at
    /// `SyntaxHighlighter.maxViewportHighlightUTF16Length`.
    func visibleHighlightCharacterRange(bufferScreens: CGFloat = 1.0) -> NSRange {
        let totalLength = textStorage.length
        guard totalLength > 0 else { return NSRange(location: 0, length: 0) }
        let viewHeight = max(bounds.height, 400)
        let extra = viewHeight * max(0, bufferScreens)
        let visibleTop = max(0, contentOffset.y - textContainerInset.top - extra)
        let visibleHeight = viewHeight + extra * 2

        let queryWidth = textContainer.widthTracksTextView
            ? max(textContainer.size.width, bounds.width, 1)
            : max(bounds.width, 1)
        let containerRect = CGRect(
            x: 0,
            y: visibleTop,
            width: queryWidth,
            height: visibleHeight
        )
        let glyphRange = layoutManager.glyphRange(forBoundingRectWithoutAdditionalLayout: containerRect, in: textContainer)
        let resolvedGlyphs = glyphRange.length > 0
            ? glyphRange
            : layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        let glyphCount = layoutManager.numberOfGlyphs
        let safeGlyphs = glyphCount > 0
            ? NSIntersectionRange(resolvedGlyphs, NSRange(location: 0, length: glyphCount))
            : NSRange(location: 0, length: 0)
        guard safeGlyphs.length > 0 else {
            return NSRange(location: 0, length: min(totalLength, SyntaxHighlighter.maxViewportHighlightUTF16Length))
        }
        let chars = layoutManager.characterRange(forGlyphRange: safeGlyphs, actualGlyphRange: nil)
        let nsText = textStorage.string as NSString
        let lineStart = nsText.lineRange(for: NSRange(location: min(chars.location, totalLength), length: 0)).location
        let rawEnd = min(NSMaxRange(chars), totalLength)
        let lineEnd = rawEnd < totalLength
            ? NSMaxRange(nsText.lineRange(for: NSRange(location: rawEnd, length: 0)))
            : totalLength
        let span = max(0, lineEnd - lineStart)
        let cap = SyntaxHighlighter.maxViewportHighlightUTF16Length
        return NSRange(location: lineStart, length: min(span, cap))
    }

    func refreshVisibleOverlays() {
        updateOverlayView()
        overlayView?.setNeedsDisplay()
        gutterView?.setNeedsDisplay()
        updateSearchUnderlay(force: true)
    }

    override func setNeedsDisplay() {
        gutterView?.setNeedsDisplay()
        updateOverlayView()
        overlayView?.setNeedsDisplay()
        searchUnderlayView?.setNeedsDisplay()
    }

    /// Repaint for a viewport move: update gutter band & lightweight overlay
    /// without invalidating `UITextView`'s backing store.
    private func setNeedsDisplayForViewportChange() {
        updateGutterView()
        updateOverlayView()
        updateSearchUnderlay()
    }

    override var textContainerInset: UIEdgeInsets {
        didSet {
            if oldValue != textContainerInset {
                restoreUnboundedContainerWidthIfNeeded()
                setNeedsDisplay()
            }
        }
    }

    /// Set while word wrap is off. UITextView resizes its text container to
    /// the view width on every frame change even when `widthTracksTextView`
    /// is false, which silently re-wraps "unwrapped" documents.
    var keepsUnboundedContainerWidth = false {
        didSet { restoreUnboundedContainerWidthIfNeeded() }
    }

    private func restoreUnboundedContainerWidthIfNeeded() {
        guard keepsUnboundedContainerWidth,
              textContainer.size.width != CGFloat.greatestFiniteMagnitude
        else { return }
        textContainer.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    }

    override var frame: CGRect {
        didSet {
            if frame.size != oldValue.size { restoreUnboundedContainerWidthIfNeeded() }
        }
    }

    override var bounds: CGRect {
        didSet {
            if bounds.size != oldValue.size { restoreUnboundedContainerWidthIfNeeded() }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if layoutManager.delegate == nil {
            gutterLayoutObserver.owner = self
            layoutManager.delegate = gutterLayoutObserver
        }
        updateGutterView()
        updateOverlayView()
    }

    private func updateOverlayView() {
        guard window != nil else { return }
        guard hasScrollingOverlays else {
            overlayView?.isHidden = true
            return
        }
        let overlay: EditorOverlayView
        if let existing = overlayView {
            overlay = existing
        } else {
            overlay = EditorOverlayView()
            overlay.owner = self
            addSubview(overlay)
            overlayView = overlay
            keepGutterOnTop()
        }
        overlay.isHidden = false
        let targetFrame = CGRect(origin: bounds.origin, size: bounds.size)
        if overlay.frame != targetFrame {
            overlay.frame = targetFrame
        }
        overlay.setNeedsDisplay()
    }

    private func updateGutterView() {
        // UIKit sets contentOffset from inside init, before TextKit state exists.
        guard window != nil else { return }
        guard showLineNumbers else {
            gutterView?.isHidden = true
            return
        }
        let gutter: LineNumberGutterView
        if let gutterView {
            gutter = gutterView
        } else {
            gutter = LineNumberGutterView()
            gutter.owner = self
            addSubview(gutter)
            gutterView = gutter
            keepGutterOnTop()
        }
        gutter.isHidden = false
        let width = gutterWidth
        let minimumInsetLeft = width + 10
        if textContainerInset.left < width + 8 {
            textContainerInset.left = minimumInsetLeft
        }
        let visibleHeight = max(bounds.height, 1)
        let band = gutter.frame
        let covers = band.width == width
            && band.minY <= bounds.minY
            && band.maxY >= bounds.maxY
            && band.height == visibleHeight * 3
        if covers {
            if band.minX != bounds.minX { gutter.frame.origin.x = bounds.minX }
            return
        }
        gutter.frame = CGRect(
            x: bounds.minX,
            y: bounds.minY - visibleHeight,
            width: width,
            height: visibleHeight * 3
        )
        gutter.setNeedsDisplay()
    }

    /// TextKit adds its own content subviews; keep overlays above text, the
    /// gutter above overlays, and the fold hit target above the gutter.
    private func keepGutterOnTop() {
        if let overlayView, !overlayView.isHidden {
            bringSubviewToFront(overlayView)
        }
        if let gutterView, !gutterView.isHidden {
            bringSubviewToFront(gutterView)
        }
        if let foldGutterTapView, !foldGutterTapView.isHidden {
            bringSubviewToFront(foldGutterTapView)
        }
    }

    var showLineNumbers = true {
        didSet {
            updateGutterView()
            updateFoldGutterTapView()
            setNeedsDisplay()
        }
    }
    var showWhitespace = false {
        didSet { setNeedsDisplay() }
    }
    var editorPalette = EditorPalette.resolve(appearance: .system, traits: .current) {
        didSet { setNeedsDisplay() }
    }
    enum CodeFoldStyle: Equatable {
        case none
        case json
        case braces
    }

    var codeFoldStyle: CodeFoldStyle = .none {
        didSet {
            if codeFoldStyle == .none { foldedJSONLines.removeAll() }
            updateJSONFoldRegions()
            updateFoldGutterTapView()
        }
    }
    /// Backward-compatible alias used by draw/fold helpers.
    var jsonFoldingEnabled: Bool {
        get { codeFoldStyle != .none }
        set { codeFoldStyle = newValue ? (codeFoldStyle == .none ? .json : codeFoldStyle) : .none }
    }
    var onJSONFoldingChanged: (() -> Void)?
    private(set) var jsonFoldRegions: [Int: NSRange] = [:]
    private var foldedJSONLines: Set<Int> = []
    /// Additional carets/selections for Select Next Occurrence editing.
    private(set) var multiSelections: [NSRange] = []
    var hasMultiSelections: Bool { multiSelections.count > 1 }
    /// Logical line intervals hidden by currently collapsed JSON regions.
    /// Keeping these as merged intervals lets the gutter skip line numbers in
    /// O(log n) while drawing a large document, instead of checking every
    /// collapsed region for every visible glyph fragment.
    private var hiddenJSONLineIntervals: [(start: Int, end: Int)] = []
    private struct FoldedJSONSnapshot {
        let range: NSRange
        // Large JSON documents are intentionally kept in their baseline
        // typing style until they are edited. Copying an attributed snapshot
        // of a whole multi-megabyte root object would defeat the non-contiguous
        // layout optimization, so large ranges are restored from that baseline
        // instead of retaining another full document-sized buffer.
        let attributes: NSAttributedString?
    }
    private var foldedJSONSnapshots: [FoldedJSONSnapshot] = []
    private var jsonFoldGeneration = 0
    private var jsonFoldWorkItem: DispatchWorkItem?
    private var foldedSnapshotGeneration = -1
    private(set) var columnSelection: RectangularSelection?
    var columnTextDidChange: (() -> Void)?
    var contentOffsetDidChange: ((CGPoint) -> Void)?
    // Keep a local copy because some Mac Catalyst scroll paths do not invoke
    // every UIScrollView delegate callback before a view is replaced.
    private(set) var lastKnownContentOffset: CGPoint = .zero

    func rememberContentOffset(_ offset: CGPoint) {
        lastKnownContentOffset = offset
    }

    /// Why the viewport is being held. Each caller releases only its own
    /// reason, so a click cannot drop a tab-restore hold and highlighting
    /// cannot freeze later scrolling.
    enum ViewportHold: Hashable {
        case restore, highlight, click, externalReload
    }

    private var viewportHolds: Set<ViewportHold> = []
    private(set) var preservesViewport = false
    private var prefersExactPreservedOffset = false
    private var isApplyingPreservedOffset = false
    private var preservedContentOffset: CGPoint = .zero
    private var viewportAnchorLine = 0
    private var viewportAnchorPixelDelta: CGFloat = 0
    private var viewportAnchorLocation = 0
    private var lastHitPoint: CGPoint?
    private var clickStartPoint: CGPoint?
    /// Armed only for a stationary click. A drag or a cancelled touch (the
    /// scroll view took the gesture) clears it so flick-scrolling still moves.
    private var clickCorrectionArmed = false
    private var clickIsDrag = false
    /// After a tab restore, reject EOF selection jumps until the visible
    /// band has been interacted with or the guard expires.
    private var postRestoreGuardUntil: Date?
    private var allowScrollReveal = false
    private var cachedUniformLineHeight: CGFloat?
    private var cachedUniformLineHeightKey: String?
    /// The first visible line, in the same sense as Scintilla's `topLine`.
    var viewportAnchor: (location: Int, pixelDelta: CGFloat) {
        (viewportAnchorLocation, viewportAnchorPixelDelta)
    }

    func beginPreservingViewport(_ hold: ViewportHold) {
        if viewportHolds.isEmpty {
            captureViewportAnchor()
            preservedContentOffset = contentOffset
        }
        viewportHolds.insert(hold)
        preservesViewport = true
    }

    func endPreservingViewport(_ hold: ViewportHold) {
        viewportHolds.remove(hold)
        preservesViewport = !viewportHolds.isEmpty
        if !preservesViewport {
            prefersExactPreservedOffset = false
            captureViewportAnchor()
        }
    }

    func clearAllViewportHolds() {
        viewportHolds.removeAll()
        preservesViewport = false
        prefersExactPreservedOffset = false
        postRestoreGuardUntil = nil
        clickCorrectionArmed = false
    }

    var isUserDraggingScrollbar = false
    var onViewportMetricsChanged: (() -> Void)?

    var estimatedStableContentHeight: CGFloat {
        if !textContainer.widthTracksTextView, !jsonFoldingEnabled {
            rebuildLineNumberCacheIfNeeded()
            return textContainerInset.top + textContainerInset.bottom
                + CGFloat(max(cachedLineStarts.count, 1)) * uniformLineHeight()
        }
        return contentSize.height
    }

    /// Puts the saved line back on screen. Used after tab switches and after
    /// TextKit replaces an estimated content size.
    func restoreViewport(anchorLocation: Int, anchorPixelDelta: CGFloat, fallback: CGPoint) {
        if textContainer.widthTracksTextView {
            preservedContentOffset = fallback
            viewportAnchorLocation = anchorLocation
            viewportAnchorPixelDelta = anchorPixelDelta
            viewportHolds.insert(.restore)
            preservesViewport = true
            applyPreservedContentOffset(fallback)
            return
        }
        rebuildLineNumberCacheIfNeeded()
        let lineCount = max(cachedLineStarts.count, 1)
        let line: Int
        if anchorLocation > 0 || anchorPixelDelta != 0 || fallback.y != 0 {
            line = min(max(0, logicalLineNumber(atUTF16Offset: anchorLocation) - 1), lineCount - 1)
        } else {
            line = 0
        }
        viewportAnchorLine = line
        viewportAnchorLocation = cachedLineStarts.indices.contains(line) ? cachedLineStarts[line] : 0
        viewportAnchorPixelDelta = anchorPixelDelta
        let anchored = offsetForViewportAnchor()
        // A missing anchor (older sessions, brand new documents) still has a
        // pixel offset. Prefer the line when we have one so an estimated
        // content size cannot clamp the document to its end.
        let target = (anchorLocation > 0 || anchorPixelDelta != 0) ? anchored : fallback
        preservedContentOffset = CGPoint(x: fallback.x, y: target.y)
        viewportHolds.insert(.restore)
        preservesViewport = true
        applyPreservedContentOffset(preservedContentOffset)
    }

    func reapplyViewportAnchor() {
        guard preservesViewport || viewportAnchorLocation > 0 || viewportAnchorPixelDelta != 0 else { return }
        let target = offsetForViewportAnchor()
        preservedContentOffset = CGPoint(x: contentOffset.x, y: target.y)
        applyPreservedContentOffset(preservedContentOffset)
    }

    func restoreExactContentOffset(_ offset: CGPoint) {
        prefersExactPreservedOffset = true
        preservedContentOffset = offset
        applyPreservedContentOffset(offset)
    }

    private func applyPreservedContentOffset(_ offset: CGPoint) {
        let inset = adjustedContentInset
        let minimumX = -inset.left
        let minimumY = -inset.top
        let maximumX = max(minimumX, contentSize.width - bounds.width + inset.right)
        let maximumY = max(minimumY, contentSize.height - bounds.height + inset.bottom)
        // UITextView clamps every assignment to the current content size.
        // While that size is still an estimate, pushing a line near the
        // middle clamps to the temporary end and the offset observer would
        // try the same assignment again.
        if textStorage.length > 0, offset.y > maximumY + 1 {
            return
        }
        let clamped = CGPoint(
            x: min(max(offset.x, minimumX), maximumX),
            y: min(max(offset.y, minimumY), maximumY)
        )
        guard abs(clamped.x - contentOffset.x) > 0.5 || abs(clamped.y - contentOffset.y) > 0.5 else { return }
        isApplyingPreservedOffset = true
        setContentOffset(clamped, animated: false)
        isApplyingPreservedOffset = false
    }

    private func captureViewportAnchor(allowLayoutQuery: Bool = true) {
        // Unwrapped documents can still have variable visual line heights
        // (CJK fallback glyphs, CoreText soft breaks on ultra-long lines),
        // so always anchor by exact contentOffset and query layout only at
        // discrete boundaries (hold, click, tab switch).
        if allowLayoutQuery {
            viewportAnchorLocation = firstVisibleCharacterLocationByLayout()
        }
        viewportAnchorPixelDelta = 0
        preservedContentOffset = contentOffset
    }

    private func offsetForViewportAnchor() -> CGPoint {
        preservedContentOffset
    }

    private func uniformLineHeight() -> CGFloat {
        let spacing = paragraphLineSpacing()
        let key = "\(font?.fontName ?? "")-\(font?.pointSize ?? 0)-\(spacing)-\(textStorage.length > 0)"
        if key == cachedUniformLineHeightKey, let cachedUniformLineHeight {
            return cachedUniformLineHeight
        }
        var height = (font?.lineHeight ?? 18) + spacing
        if textStorage.length > 0, !textContainer.widthTracksTextView {
            layoutManager.ensureLayout(forCharacterRange: NSRange(location: 0, length: 1))
            let glyph = layoutManager.glyphRange(
                forCharacterRange: NSRange(location: 0, length: 1),
                actualCharacterRange: nil
            )
            if glyph.length > 0, glyph.location < layoutManager.numberOfGlyphs {
                let rect = layoutManager.lineFragmentRect(
                    forGlyphAt: glyph.location,
                    effectiveRange: nil,
                    withoutAdditionalLayout: true
                )
                if rect.height > 1 { height = rect.height }
            }
        }
        let resolved = max(1, height)
        cachedUniformLineHeight = resolved
        cachedUniformLineHeightKey = key
        return resolved
    }

    private func paragraphLineSpacing() -> CGFloat {
        guard textStorage.length > 0,
              let style = textStorage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        else { return 0 }
        return style.lineSpacing
    }

    private func firstVisibleCharacterLocationByLayout() -> Int {
        guard textStorage.length > 0 else { return 0 }
        let y = max(0, contentOffset.y - textContainerInset.top)
        layoutManager.ensureLayout(
            forBoundingRect: CGRect(x: 0, y: y, width: max(bounds.width, 1), height: 4),
            in: textContainer
        )
        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else { return 0 }
        let glyph = min(
            layoutManager.glyphIndex(for: CGPoint(x: textContainer.lineFragmentPadding, y: y), in: textContainer),
            glyphCount - 1
        )
        return min(layoutManager.characterIndexForGlyph(at: glyph), textStorage.length)
    }
    // UIKit can invoke selectAll directly for the standard Command-A action,
    // bypassing the SwiftUI command notification. Keep this flag on the view
    // so the delegate can skip rectangular-selection conversion on both paths.
    private(set) var isSelectingAllFast = false
    /// A full-document selection is represented virtually for large buffers.
    /// TextKit's native selectedRange setter eagerly lays out selection
    /// geometry across the entire document, which is prohibitively expensive
    /// for tens of megabytes. The coordinator still publishes this range to
    /// the document, while the text view keeps its existing lightweight caret.
    private(set) var virtualSelectionRange: NSRange?
    var selectionForBinding: NSRange { virtualSelectionRange ?? selectedRange }
    var onVirtualSelectionChanged: ((NSRange?) -> Void)?
    private var cachedLineStarts = [0]
    private var lineNumberCacheIsValid = false
    private var foldGutterTapView: FoldGutterTapView?

    var hasColumnSelection: Bool { columnSelection?.ranges.isEmpty == false }

    override func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
        let requested = contentOffset
        super.setContentOffset(requested, animated: animated)
        // With `allowsNonContiguousLayout = true`, jumping across an unlaid-out
        // hole can cause UITextView to resize `contentSize` and snap the offset
        // back to 0 or the previous position. Once the first call fills that
        // band, re-apply the requested offset so scrollbar drags never jump back.
        if !animated, !preservesViewport, !isApplyingPreservedOffset,
           textStorage.length > 0,
           abs(self.contentOffset.y - requested.y) > max(uniformLineHeight() * 3, 48) {
            let inset = adjustedContentInset
            let minY = -inset.top
            let maxY = max(minY, contentSize.height - bounds.height + inset.bottom)
            if requested.y >= minY - 1, requested.y <= maxY + 1 {
                let clamped = CGPoint(
                    x: requested.x,
                    y: min(max(requested.y, minY), maxY)
                )
                isApplyingPreservedOffset = true
                super.setContentOffset(clamped, animated: false)
                isApplyingPreservedOffset = false
                captureViewportAnchor(allowLayoutQuery: false)
                lastKnownContentOffset = self.contentOffset
                setNeedsDisplayForViewportChange()
                contentOffsetDidChange?(self.contentOffset)
            }
        }
    }

    override var contentOffset: CGPoint {
        didSet {
            if preservesViewport, !isApplyingPreservedOffset {
                let lineHeight = uniformLineHeight()
                let jumped = abs(contentOffset.y - preservedContentOffset.y) > max(lineHeight * 3, 48)
                    || abs(contentOffset.x - preservedContentOffset.x) > 120
                if jumped {
                    applyPreservedContentOffset(offsetForViewportAnchor())
                    return
                }
            } else if !isApplyingPreservedOffset, oldValue != contentOffset, !(clickCorrectionArmed && !clickIsDrag) {
                // While a click is in flight, TextKit may assign an EOF offset.
                // Capturing that would make the later correction restore the end.
                captureViewportAnchor(allowLayoutQuery: false)
            }
            lastKnownContentOffset = contentOffset
            updateFoldGutterTapView()
            setNeedsDisplayForViewportChange()
            onViewportMetricsChanged?()
            if oldValue != contentOffset, !preservesViewport {
                contentOffsetDidChange?(contentOffset)
            }
        }
    }

    override var contentSize: CGSize {
        didSet {
            guard !isApplyingPreservedOffset, oldValue != contentSize else { return }
            onViewportMetricsChanged?()
            if isUserDraggingScrollbar { return }
            let shouldHold = preservesViewport || (clickCorrectionArmed && !clickIsDrag)
            guard shouldHold else { return }
            let target = offsetForViewportAnchor()
            let lineHeight = uniformLineHeight()
            // Ignore sub-line size changes. A jump of more than a few lines
            // is TextKit replacing an estimated height and clamping the offset
            // to the new end.
            guard abs(target.y - contentOffset.y) > lineHeight * 3 else { return }
            preservedContentOffset = CGPoint(x: preservedContentOffset.x, y: target.y)
            applyPreservedContentOffset(preservedContentOffset)
        }
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        // A click inside the visible text must not move the viewport. The
        // first TextKit hit after a non-contiguous layout often reports the
        // end of the buffer, and UITextView then scrolls that caret into view.
        if allowScrollReveal {
            super.scrollRangeToVisible(range)
            return
        }
        if preservesViewport { return }
        if isPostRestoreGuardActive, rangeIsFarFromViewport(range) { return }
        if clickCorrectionArmed, !clickIsDrag, rangeIsFarFromViewport(range) {
            return
        }
        super.scrollRangeToVisible(range)
    }

    /// Find next/previous must be able to scroll even while a restore hold is
    /// still draining.
    func revealRangeIgnoringViewportHold(_ range: NSRange) {
        revealRangeCentered(range, selectingRange: false)
    }

    /// Reliably reveals and centers `range` vertically (and horizontally when
    /// unwrapped), clearing any competing viewport holds first so jumps into
    /// multi-megabyte documents with long lines always land on the exact match.
    func revealRangeCentered(_ range: NSRange, selectingRange: Bool) {
        viewportHolds.removeAll()
        preservesViewport = false
        prefersExactPreservedOffset = false
        postRestoreGuardUntil = nil
        clickCorrectionArmed = false

        allowScrollReveal = true
        defer { allowScrollReveal = false }

        let totalLength = textStorage.length
        let safe = NSIntersectionRange(range, NSRange(location: 0, length: totalLength))
        if selectingRange {
            selectedRange = safe
        }
        guard totalLength > 0, bounds.height > 0 else { return }

        if !textContainer.widthTracksTextView, !jsonFoldingEnabled {
            rebuildLineNumberCacheIfNeeded()
            let lineIndex = max(0, logicalLineNumber(atUTF16Offset: safe.location) - 1)
            let lineHeight = uniformLineHeight()
            let matchY = textContainerInset.top + CGFloat(lineIndex) * lineHeight
            let expectedTotalHeight = textContainerInset.top + textContainerInset.bottom
                + CGFloat(max(cachedLineStarts.count, 1)) * lineHeight
            let inset = adjustedContentInset
            let minY = -inset.top
            let requiredHeight = max(contentSize.height, expectedTotalHeight)
            let maxY = max(minY, requiredHeight - bounds.height + inset.bottom)
            let targetY = min(max(matchY - bounds.height * 0.40, minY), maxY)

            // Compute exact X offset for the match on long lines (e.g. col 1,460).
            let layoutSpan = NSRange(location: max(0, safe.location - 1), length: min(totalLength - max(0, safe.location - 1), max(1, safe.length + 2)))
            layoutManager.ensureLayout(forCharacterRange: layoutSpan)
            let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: safe.location, length: max(1, min(safe.length, totalLength - safe.location))), actualCharacterRange: nil)
            let matchRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            // Prefer TextKit's actual laid-out Y (handles CJK fallback heights and
            // ultra-long lines that exceed CoreText's line-fragment width).
            let actualMatchY = matchRect.height > 0
                ? (matchRect.midY + textContainerInset.top)
                : matchY
            let resolvedRequiredHeight = max(requiredHeight, actualMatchY + bounds.height * 0.6)
            let resolvedMaxY = max(minY, resolvedRequiredHeight - bounds.height + inset.bottom)
            let resolvedTargetY = min(max(actualMatchY - bounds.height * 0.40, minY), resolvedMaxY)
            // Fallback monospace width estimate if TextKit deferred laying out the long line.
            let charWidth = (font?.pointSize ?? 14) * 0.60
            let lineStart = cachedLineStarts.indices.contains(lineIndex) ? cachedLineStarts[lineIndex] : 0
            let estimatedX = CGFloat(max(0, safe.location - lineStart)) * charWidth
            let resolvedMinX = matchRect.minX > 0 || safe.location == lineStart ? matchRect.minX : estimatedX
            let resolvedMaxX = matchRect.maxX > 0 || safe.location == lineStart ? matchRect.maxX : estimatedX + CGFloat(safe.length) * charWidth
            let minX = -inset.left
            let requiredWidth = max(contentSize.width, resolvedMaxX + textContainerInset.left + 160)
            if requiredWidth > contentSize.width || resolvedRequiredHeight > contentSize.height {
                contentSize = CGSize(width: requiredWidth, height: resolvedRequiredHeight)
            }
            let maxX = max(minX, requiredWidth - bounds.width + inset.right)
            let visibleTextWidth = max(120, bounds.width - textContainerInset.left - 16)
            let desiredX: CGFloat
            if resolvedMaxX <= visibleTextWidth * 0.92 {
                desiredX = minX
            } else {
                desiredX = resolvedMinX - visibleTextWidth * 0.28
            }
            let targetX = min(max(desiredX, minX), maxX)
            let target = CGPoint(x: targetX, y: resolvedTargetY)
            setContentOffset(target, animated: false)
            captureViewportAnchor(allowLayoutQuery: false)
            lastKnownContentOffset = contentOffset
            setNeedsDisplayForViewportChange()
            return
        }

        let ensureStart = max(0, safe.location - 1)
        let ensureLen = min(totalLength - ensureStart, max(1, safe.length + 2))
        layoutManager.ensureLayout(forCharacterRange: NSRange(location: ensureStart, length: ensureLen))
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: safe.location, length: max(1, min(safe.length, totalLength - safe.location))),
            actualCharacterRange: nil
        )
        let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        if !rect.isEmpty {
            let inset = adjustedContentInset
            let minY = -inset.top
            let maxY = max(minY, contentSize.height - bounds.height + inset.bottom)
            let targetY = min(max(rect.midY + textContainerInset.top - bounds.height * 0.40, minY), maxY)
            setContentOffset(CGPoint(x: -inset.left, y: targetY), animated: false)
        } else {
            super.scrollRangeToVisible(safe)
        }
        captureViewportAnchor(allowLayoutQuery: false)
        lastKnownContentOffset = contentOffset
        setNeedsDisplayForViewportChange()
    }

    var isPostRestoreGuardActive: Bool {
        if let until = postRestoreGuardUntil, until > Date() { return true }
        return false
    }

    func armPostRestoreInteractionGuard(duration: TimeInterval = 1.2) {
        postRestoreGuardUntil = Date().addingTimeInterval(duration)
        captureViewportAnchor()
        // Force layout of the visible band so the first click has glyphs.
        let visible = CGRect(origin: contentOffset, size: bounds.size)
            .insetBy(dx: 0, dy: -textContainerInset.top)
        layoutManager.ensureLayout(forBoundingRect: visible, in: textContainer)
    }

    override var selectedTextRange: UITextRange? {
        get { super.selectedTextRange }
        set {
            if shouldRejectSelectionJump(newValue) {
                // Prefer the touch's own start point — closestPosition may have
                // overwritten lastHitPoint with a visible-local coordinate.
                if let point = clickStartPoint ?? lastHitPoint {
                    let index = characterIndex(atViewPoint: point)
                    if let position = position(from: beginningOfDocument, offset: index) {
                        super.selectedTextRange = textRange(from: position, to: position)
                        restoreViewportIfClickJumped()
                        return
                    }
                }
                // Keep the caret where it was rather than jumping to EOF.
                restoreViewportIfClickJumped()
                return
            }
            super.selectedTextRange = newValue
        }
    }

    private func shouldRejectSelectionJump(_ range: UITextRange?) -> Bool {
        if allowScrollReveal { return false }
        guard let range else { return false }
        let location = offset(from: beginningOfDocument, to: range.start)
        let length = offset(from: range.start, to: range.end)
        let nsRange = NSRange(location: location, length: length)
        let guarding = (clickCorrectionArmed && !clickIsDrag) || isPostRestoreGuardActive
        guard guarding, rangeIsFarFromViewport(nsRange) else { return false }
        return true
    }

    private func rangeIsFarFromViewport(_ range: NSRange) -> Bool {
        rebuildLineNumberCacheIfNeeded()
        let targetLine = logicalLineNumber(atUTF16Offset: range.location)
        // Always query TextKit's actual layout at the current scroll offset:
        // CJK fallback fonts and ultra-long lines make unwrapped documents
        // taller than `lineCount * uniformLineHeight()`, so fixed-height line
        // division overflows in the second half of large logs.
        let visibleLocation = firstVisibleCharacterLocationByLayout()
        let visibleLine = logicalLineNumber(atUTF16Offset: visibleLocation)
        let linesOnScreen = max(1, Int(bounds.height / uniformLineHeight()))
        return abs(targetLine - visibleLine) > linesOnScreen + 2
    }

    override func closestPosition(to point: CGPoint) -> UITextPosition? {
        let content = contentPoint(for: point)
        lastHitPoint = content
        let index = characterIndex(atViewPoint: content)
        return position(from: beginningOfDocument, offset: index) ?? super.closestPosition(to: point)
    }

    override func closestPosition(to point: CGPoint, within range: UITextRange) -> UITextPosition? {
        closestPosition(to: point) ?? super.closestPosition(to: point, within: range)
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        // Select All keeps a zero-length native caret so TextKit does not
        // build selection rects. Hide that caret while the virtual highlight
        // is showing, matching Scintilla's stream selection.
        if virtualSelectionRange != nil { return .zero }
        return super.caretRect(for: position)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let touch = touches.first
        let raw = touch?.location(in: self)
        if let raw {
            let localX = raw.x - contentOffset.x
            let localY = raw.y - contentOffset.y
            let inVerticalTrack = bounds.width > 44 && localX >= bounds.width - 22
            let inHorizontalTrack = showsHorizontalScrollIndicator && bounds.height > 44 && localY >= bounds.height - 22
            if inVerticalTrack || inHorizontalTrack {
                clickCorrectionArmed = false
                super.touchesBegan(touches, with: event)
                return
            }
        }
        let point = raw.map { contentPoint(for: $0) }
        let tapCount = touch?.tapCount ?? 1
        let isShiftClick = event?.modifierFlags.contains(.shift) == true

        // Multi-click (double-click word, triple-click line) and Shift+Click
        // must flow directly to UIKit's native text selection without being
        // collapsed back to a zero-length caret.
        if tapCount > 1 || isShiftClick {
            clickStartPoint = point
            lastHitPoint = point
            clickIsDrag = true
            clickCorrectionArmed = false
            if let point {
                let containerY = max(0, point.y - textContainerInset.top)
                let bandWidth = textContainer.widthTracksTextView
                    ? max(bounds.width, 1)
                    : max(bounds.width, max(0, point.x - textContainerInset.left) + 200, 1)
                let band = CGRect(
                    x: 0,
                    y: max(0, containerY - uniformLineHeight()),
                    width: bandWidth,
                    height: uniformLineHeight() * 3
                )
                layoutManager.ensureLayout(forBoundingRect: band, in: textContainer)
            }
            super.touchesBegan(touches, with: event)
            return
        }

        // Single-clicking the line-number gutter (outside JSON fold icons)
        // selects the entire logical line, matching Notepad++ / Xcode.
        if let raw, let point, showLineNumbers, virtualSelectionRange == nil {
            let localX = raw.x - contentOffset.x
            let gutterHitWidth = max(0, gutterWidth - (jsonFoldingEnabled ? 18 : 2))
            if localX >= 0, localX < gutterHitWidth {
                clickStartPoint = point
                lastHitPoint = point
                clickIsDrag = true
                clickCorrectionArmed = false
                let index = characterIndex(atViewPoint: point)
                let nsText = textStorage.string as NSString
                if nsText.length > 0 {
                    let safeIndex = min(max(0, index), nsText.length - 1)
                    let lineRange = nsText.lineRange(for: NSRange(location: safeIndex, length: 0))
                    becomeFirstResponder()
                    if let startPos = position(from: beginningOfDocument, offset: lineRange.location),
                       let endPos = position(from: beginningOfDocument, offset: NSMaxRange(lineRange)) {
                        super.selectedTextRange = textRange(from: startPos, to: endPos)
                    } else {
                        selectedRange = lineRange
                    }
                    delegate?.textViewDidChangeSelection?(self)
                }
                return
            }
        }

        clickStartPoint = point
        lastHitPoint = point
        clickIsDrag = false
        captureViewportAnchor()
        clickCorrectionArmed = true
        // Place the caret on the line the user is looking at *before* UIKit's
        // non-contiguous hit tester runs. After a tab switch that tester often
        // reports index 0 or EOF, which is what scrolled the viewport away.
        if let point, virtualSelectionRange == nil {
            let index = characterIndex(atViewPoint: point)
            if let position = position(from: beginningOfDocument, offset: index) {
                super.selectedTextRange = textRange(from: position, to: position)
            }
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let raw = touches.first?.location(in: self),
           let start = clickStartPoint {
            let point = contentPoint(for: raw)
            if hypot(point.x - start.x, point.y - start.y) > 4 {
                // Any real drag extends the selection and must never be
                // collapsed back to a stationary click.
                clickIsDrag = true
                clickCorrectionArmed = false
            }
        }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let touch = touches.first
        let raw = touch?.location(in: self) ?? clickStartPoint
        let point = raw.map { contentPoint(for: $0) } ?? clickStartPoint
        if let point, jsonFoldingEnabled, point.x <= textContainerInset.left + contentOffset.x {
            clickCorrectionArmed = false
            toggleJSONFoldFromGutter(at: point)
            return
        }
        super.touchesEnded(touches, with: event)
        if (touch?.tapCount ?? 1) > 1 || selectedRange.length > 0 {
            clickCorrectionArmed = false
            return
        }
        guard clickCorrectionArmed, !clickIsDrag else { return }
        correctSelectionAfterClick(at: point)
        restoreViewportIfClickJumped()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.clickCorrectionArmed, !self.clickIsDrag, self.selectedRange.length == 0 else { return }
            self.correctSelectionAfterClick(at: self.clickStartPoint ?? point)
            self.restoreViewportIfClickJumped()
            self.clickCorrectionArmed = false
            self.postRestoreGuardUntil = nil
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        // UIScrollView cancels the touch once a pan/wheel scroll wins.
        clickCorrectionArmed = false
        clickIsDrag = true
        super.touchesCancelled(touches, with: event)
    }

    private func restoreViewportIfClickJumped() {
        let target = offsetForViewportAnchor()
        let lineHeight = uniformLineHeight()
        guard abs(contentOffset.y - target.y) > lineHeight * 3
                || abs(contentOffset.x - target.x) > 120 else { return }
        preservedContentOffset = target
        applyPreservedContentOffset(target)
    }

    /// Catalyst / UIKit sometimes hand us a visible-local point (origin at the
    /// top-left of what is on screen, y in `0...bounds.height`) and sometimes a
    /// content point (`bounds.origin` / `contentOffset` already applied). Map
    /// both to content space before line math so a mid-file click cannot be
    /// resolved as line 1 after a tab restore.
    private func contentPoint(for point: CGPoint) -> CGPoint {
        let offset = contentOffset
        var x = point.x
        var y = point.y
        // Visible-local points sit in 0...bounds.size while content points for
        // the same pixel already include contentOffset (== bounds.origin).
        if offset.y > 1, y < offset.y - 1, y >= -1, y <= bounds.height + 48 {
            y += offset.y
        }
        if offset.x > 1, x < offset.x - 1, x >= -1, x <= bounds.width + 48 {
            x += offset.x
        }
        return CGPoint(x: x, y: y)
    }

    /// Resolves a click from TextKit's actual laid-out line fragments at the
    /// clicked coordinate. Always uses real layout rather than `y / lineHeight`
    /// so CJK fallback glyphs and CoreText-broken ultra-long lines remain exact
    /// all the way to the end of multi-megabyte unwrapped files.
    func characterIndex(atViewPoint point: CGPoint) -> Int {
        let length = textStorage.length
        guard length > 0 else { return 0 }
        let point = contentPoint(for: point)
        rebuildLineNumberCacheIfNeeded()
        return layoutCharacterIndex(at: point, length: length)
    }

    private func layoutCharacterIndex(at point: CGPoint, length: Int) -> Int {
        let containerPoint = CGPoint(
            x: max(0, point.x - textContainerInset.left),
            y: max(0, point.y - textContainerInset.top)
        )
        let bandWidth = textContainer.widthTracksTextView
            ? max(bounds.width, 1)
            : max(bounds.width, containerPoint.x + 200, 1)
        let band = CGRect(
            x: 0,
            y: max(0, containerPoint.y - uniformLineHeight()),
            width: bandWidth,
            height: uniformLineHeight() * 3
        )
        layoutManager.ensureLayout(forBoundingRect: band, in: textContainer)
        if let emptyLineStart = emptyWrappedLineStart(at: containerPoint, length: length, bandWidth: bandWidth) {
            return emptyLineStart
        }
        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else { return 0 }
        var fraction: CGFloat = 0
        let glyph = min(
            layoutManager.glyphIndex(for: containerPoint, in: textContainer, fractionOfDistanceThroughGlyph: &fraction),
            glyphCount - 1
        )
        var index = layoutManager.characterIndexForGlyph(at: glyph)
        // Stay on an empty / newline-only line: advancing by fraction would
        // jump the caret to the next content line, which is what made blank
        // lines in chat logs untappable.
        rebuildLineNumberCacheIfNeeded()
        let line = logicalLineNumber(atUTF16Offset: index)
        let lineStart = cachedLineStarts[max(0, line - 1)]
        let next = line < cachedLineStarts.count ? cachedLineStarts[line] : length
        let lineSpan = max(0, next - lineStart)
        let newline = lineSpan > 0 && isNewline(at: lineStart + lineSpan - 1) ? 1 : 0
        let contentLength = max(0, lineSpan - newline)
        if contentLength == 0 {
            return lineStart
        }
        if fraction >= 0.5, index < lineStart + contentLength { index += 1 }
        return min(max(lineStart, index), lineStart + contentLength)
    }

    /// When the click lands on a wrapped empty line fragment, return that
    /// line's start. TextKit's glyphIndex often drifts to a neighbour glyph.
    private func emptyWrappedLineStart(at containerPoint: CGPoint, length: Int, bandWidth: CGFloat) -> Int? {
        guard length > 0, layoutManager.numberOfGlyphs > 0 else { return nil }
        var result: Int?
        let probe = CGRect(
            x: 0,
            y: max(0, containerPoint.y - 1),
            width: max(bandWidth, 1),
            height: max(2, uniformLineHeight())
        )
        layoutManager.enumerateLineFragments(forGlyphRange: layoutManager.glyphRange(forBoundingRect: probe, in: textContainer)) {
            rect, usedRect, _, glyphRange, stop in
            guard containerPoint.y >= rect.minY - 0.5, containerPoint.y < rect.maxY + 0.5 else { return }
            let characters = self.layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            guard characters.length > 0 else { return }
            let onlyNewline = characters.length == 1 && self.isNewline(at: characters.location)
            let visuallyEmpty = usedRect.width <= self.textContainer.lineFragmentPadding + 1
            if onlyNewline || visuallyEmpty {
                result = characters.location
                stop.pointee = true
            }
        }
        return result
    }

    private func isNewline(at index: Int) -> Bool {
        let source = textStorage.string as NSString
        guard index >= 0, index < source.length else { return false }
        let ch = source.character(at: index)
        return ch == 10 || ch == 13
    }

    private func correctSelectionAfterClick(at point: CGPoint?) {
        guard let point, virtualSelectionRange == nil, selectedRange.length == 0 else { return }
        let index = characterIndex(atViewPoint: point)
        let corrected = NSRange(location: index, length: 0)
        // A stationary click always wins over TextKit's EOF/line-0 guess.
        // Previously we only corrected when the selection looked "far" from a
        // (sometimes stale) viewport anchor, which let the first click after a
        // tab switch stick at the document head or tail.
        if selectedRange != corrected {
            if let position = position(from: beginningOfDocument, offset: index) {
                super.selectedTextRange = textRange(from: position, to: position)
            } else {
                selectedRange = corrected
            }
        }
        // Empty-line clicks can leave the caret glued to the previous visual
        // line (upstream affinity on the newline). If the caret is clearly
        // above the click, re-apply after ensuring that line's layout.
        if let position = position(from: beginningOfDocument, offset: index) {
            layoutManager.ensureLayout(forCharacterRange: NSRange(location: index, length: max(1, min(1, textStorage.length - index))))
            let caret = caretRect(for: position)
            if caret.minY + caret.height * 0.5 < point.y - uniformLineHeight() * 0.4 {
                super.selectedTextRange = textRange(from: position, to: position)
            }
        }
        applyPreservedContentOffset(offsetForViewportAnchor())
        postRestoreGuardUntil = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // UIScrollView lays out on every scroll frame; only a size change
        // needs the full overlay layer repainted.
        if bounds.size != lastLayoutSize {
            lastLayoutSize = bounds.size
            setNeedsDisplay()
        }
        setNeedsDisplayForViewportChange()
        updateFoldGutterTapView()
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        if subview !== gutterView, subview !== foldGutterTapView, subview !== overlayView, subview !== searchUnderlayView {
            keepGutterOnTop()
            if let searchUnderlayView, subviews.first !== searchUnderlayView {
                insertSubview(searchUnderlayView, at: 0)
            }
        }
    }

    private func updateFoldGutterTapView() {
        guard jsonFoldingEnabled, showLineNumbers else {
            foldGutterTapView?.isHidden = true
            return
        }
        var created = false
        if foldGutterTapView == nil {
            let tapView = FoldGutterTapView()
            tapView.onTap = { [weak self, weak tapView] point in
                guard let self, tapView != nil else { return }
                let textPoint = tapView?.convert(point, to: self) ?? point
                self.toggleJSONFoldFromGutter(at: textPoint)
            }
            addSubview(tapView)
            foldGutterTapView = tapView
            created = true
        }
        let targetFrame = CGRect(
            x: bounds.minX,
            y: bounds.minY,
            width: max(gutterWidth, textContainerInset.left),
            height: bounds.height
        )
        if let tapView = foldGutterTapView {
            if tapView.frame != targetFrame { tapView.frame = targetFrame }
            if tapView.isHidden {
                tapView.isHidden = false
                created = true
            }
            if created { bringSubviewToFront(tapView) }
        }
    }

    /// Called by `EditorOverlayView` with its context translated into this
    /// view's content coordinates.
    fileprivate func drawOverlays(in visibleRect: CGRect) {
        drawVirtualSelection()
        drawColumnSelection()
        drawMultiSelections()
        if showWhitespace { drawWhitespaceMarkers() }
    }

    /// Called by the gutter view with its context translated into this
    /// view's content coordinates.
    fileprivate func drawGutter(in band: CGRect) {
        rebuildLineNumberCacheIfNeeded()
        editorPalette.gutterBackground.setFill()
        UIRectFill(band)

        guard let font = font else { return }
        let textLength = textStorage.length
        let gutterWidth = band.width
        let originX = band.minX
        let numberFont = UIFont.monospacedDigitSystemFont(ofSize: max(font.pointSize - 2, 9), weight: .regular)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: numberFont,
            .foregroundColor: editorPalette.gutterForeground
        ]
        // Monospaced digits: one measurement sizes every number.
        let digitSize = ("8" as NSString).size(withAttributes: attributes)

        // Always derive line-number Y positions from TextKit's actual laid-out
        // line fragments so CJK fallback heights and ultra-long lines (47 KB+)
        // never drift or disappear in the second half of the document.
        // During active scrollbar thumb dragging, query only the visible band
        // without forcing synchronous layout so dragging stays 120fps; the full
        // layout pass repaints immediately when the drag ends.
        let queryMinY = isUserDraggingScrollbar ? (bounds.minY - 60) : (band.minY - textContainerInset.top * 2)
        let queryHeight = isUserDraggingScrollbar ? (bounds.height + 120) : (band.height + textContainerInset.top * 2)
        let containerRect = CGRect(
            x: 0,
            y: queryMinY,
            width: min(max(textContainer.size.width, 1), 1_000_000),
            height: queryHeight
        )
        let glyphRange: NSRange
        if isUserDraggingScrollbar {
            let cached = layoutManager.glyphRange(forBoundingRectWithoutAdditionalLayout: containerRect, in: textContainer)
            glyphRange = cached.length > 0
                ? cached
                : layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        } else {
            glyphRange = layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        }
        let symbolAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: max(font.pointSize - 2, 10), weight: .semibold),
            .foregroundColor: editorPalette.gutterForeground
        ]
        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { [weak self] rect, _, _, glyphRange, _ in
            guard let self else { return }
            let characterIndex = min(
                self.layoutManager.characterIndexForGlyph(at: glyphRange.location),
                textLength
            )
            let insertion = self.cachedLineStarts.partitioningIndex { $0 >= characterIndex }
            let lineIndex: Int
            if insertion < self.cachedLineStarts.count, self.cachedLineStarts[insertion] == characterIndex {
                lineIndex = insertion
            } else {
                lineIndex = max(0, insertion - 1)
                // A wrapped continuation is not a new logical line and should not repeat the number.
                guard self.cachedLineStarts[lineIndex] == characterIndex else { return }
            }
            let lineNumber = lineIndex + 1
            if self.isLineHiddenByJSONFold(lineNumber) { return }
            let value = "\(lineNumber)" as NSString
            let size = CGSize(width: digitSize.width * CGFloat(value.length), height: digitSize.height)
            let point = CGPoint(
                x: originX + gutterWidth - size.width - 7,
                y: rect.minY + self.textContainerInset.top + (rect.height - size.height) / 2
            )
            value.draw(at: point, withAttributes: attributes)
            if self.jsonFoldingEnabled, self.jsonFoldRegions[lineNumber] != nil {
                let symbol = self.foldedJSONLines.contains(lineNumber) ? "+" : "−"
                (symbol as NSString).draw(
                    at: CGPoint(x: originX + 3, y: point.y),
                    withAttributes: symbolAttributes
                )
            }
        }
    }

    /// Draw whitespace as a paint-only overlay.  The underlying string is
    /// untouched, so toggling this option is instant and remains safe for
    /// multi-megabyte documents.  Only glyphs in the visible viewport are
    /// inspected.
    private func drawWhitespaceMarkers() {
        guard let font else { return }
        let visibleRect = CGRect(origin: contentOffset, size: bounds.size)
            .insetBy(dx: 0, dy: -textContainerInset.top)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let characterRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let source = textStorage.string as NSString
        guard characterRange.length > 0 else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: max(font.pointSize - 5, 7), weight: .medium),
            .foregroundColor: editorPalette.gutterForeground.withAlphaComponent(0.65)
        ]
        let dot = "·" as NSString
        let arrow = "→" as NSString
        let dotSize = dot.size(withAttributes: attributes)
        let arrowSize = arrow.size(withAttributes: attributes)
        var drawn = 0
        let end = min(NSMaxRange(characterRange), source.length)
        for index in characterRange.location..<end {
            guard drawn < 5_000 else { break }
            let value = source.character(at: index)
            guard value == 0x20 || value == 0x09 else { continue }
            let glyphRange = layoutManager.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }
            let glyphRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            let isTab = value == 0x09
            let marker = isTab ? arrow : dot
            let size = isTab ? arrowSize : dotSize
            let point = CGPoint(
                x: glyphRect.midX + textContainerInset.left - size.width / 2,
                y: glyphRect.midY + textContainerInset.top - size.height / 2
            )
            marker.draw(at: point, withAttributes: attributes)
            drawn += 1
        }
    }

    func updateJSONFoldRegions() {
        guard codeFoldStyle != .none else {
            jsonFoldWorkItem?.cancel()
            jsonFoldWorkItem = nil
            jsonFoldRegions = [:]
            foldedJSONLines.removeAll()
            reapplyJSONFoldingAttributes()
            setNeedsDisplay()
            return
        }
        jsonFoldGeneration &+= 1
        let generation = jsonFoldGeneration
        let source = text ?? ""
        let style = codeFoldStyle
        jsonFoldWorkItem?.cancel()
        jsonFoldRegions = [:]
        foldedJSONLines.removeAll()
        reapplyJSONFoldingAttributes()

        // Folding follows the same strategy used by mature code editors:
        // build a lightweight delimiter index off the UI thread, then publish
        // it atomically. Opening, selecting and typing in a large document do
        // not wait for a full parse.
        let workItem = DispatchWorkItem { [weak self] in
            let regions: [Int: NSRange]
            switch style {
            case .json: regions = JSONFolding.regions(in: source)
            case .braces: regions = BraceFolding.regions(in: source)
            case .none: regions = [:]
            }
            guard !Thread.current.isCancelled else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.codeFoldStyle == style,
                      self.jsonFoldGeneration == generation else { return }
                self.jsonFoldRegions = regions
                self.foldedJSONLines = self.foldedJSONLines.filter { regions[$0] != nil }
                self.reapplyJSONFoldingAttributes()
                self.setNeedsDisplay()
            }
        }
        jsonFoldWorkItem = workItem
        if textStorage.length >= EditorPerformance.deferredProcessingUTF16Length {
            DispatchQueue.global(qos: .userInitiated).async(execute: workItem)
        } else {
            DispatchQueue.main.async(execute: workItem)
        }
    }

    func reapplyJSONFoldingAttributes() {
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        restoreJSONFoldSnapshots(in: fullRange)
        rebuildHiddenJSONLineIntervals()
        guard fullRange.length > 0 else { return }

        // Nested regions are collapsed into their outermost ranges. This is
        // important for “折叠全部” on a large JSON file: applying thousands of
        // overlapping attributes would otherwise turn an O(n) action into an
        // O(n²) relayout.
        let regions = foldedJSONLines.compactMap { line -> (Int, NSRange)? in
            guard let range = jsonFoldRegions[line] else { return nil }
            return (line, NSIntersectionRange(range, fullRange))
        }
        .filter { $0.1.length > 0 }
        .sorted { lhs, rhs in
            if lhs.1.location != rhs.1.location { return lhs.1.location < rhs.1.location }
            return lhs.1.length > rhs.1.length
        }
        var effective: [(Int, NSRange)] = []
        for region in regions {
            if let outer = effective.last, NSMaxRange(region.1) <= NSMaxRange(outer.1) { continue }
            effective.append(region)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = 0
        paragraph.maximumLineHeight = 0
        textStorage.beginEditing()
        for (_, range) in effective {
            foldedJSONSnapshots.append(FoldedJSONSnapshot(
                range: range,
                attributes: range.length <= 200_000
                    ? textStorage.attributedSubstring(from: range)
                    : nil
            ))
            textStorage.addAttributes([
                .font: UIFont.systemFont(ofSize: 0.1),
                .foregroundColor: UIColor.clear,
                .paragraphStyle: paragraph
            ], range: range)
        }
        textStorage.endEditing()
        foldedSnapshotGeneration = jsonFoldGeneration
        invalidateLineNumberCache()
        setNeedsLayout()
    }

    /// Rebuilds merged logical-line intervals hidden by collapsed regions.
    /// Fold ranges are character ranges between the opening and closing
    /// delimiters, so converting only their endpoints keeps this linear in
    /// the number of collapsed regions and avoids rescanning the text.
    private func rebuildHiddenJSONLineIntervals() {
        guard jsonFoldingEnabled, !foldedJSONLines.isEmpty, !jsonFoldRegions.isEmpty else {
            hiddenJSONLineIntervals.removeAll(keepingCapacity: true)
            return
        }
        rebuildLineNumberCacheIfNeeded()
        var intervals: [(start: Int, end: Int)] = []
        intervals.reserveCapacity(foldedJSONLines.count)
        for line in foldedJSONLines {
            guard let range = jsonFoldRegions[line], range.length > 0 else { continue }
            let startLine = logicalLineNumber(atUTF16Offset: range.location)
            let endOffset = max(range.location, NSMaxRange(range) - 1)
            let endLine = logicalLineNumber(atUTF16Offset: endOffset)
            if endLine >= startLine { intervals.append((startLine, endLine)) }
        }
        intervals.sort { lhs, rhs in
            lhs.start == rhs.start ? lhs.end < rhs.end : lhs.start < rhs.start
        }
        var merged: [(start: Int, end: Int)] = []
        for interval in intervals {
            guard let last = merged.last else {
                merged.append(interval)
                continue
            }
            if interval.start <= last.end + 1 {
                merged[merged.count - 1] = (last.start, max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        hiddenJSONLineIntervals = merged
    }

    func logicalLineNumber(atUTF16Offset offset: Int) -> Int {
        let clamped = min(max(offset, 0), textStorage.length)
        let insertion = cachedLineStarts.partitioningIndex { $0 > clamped }
        return max(1, insertion)
    }

    private func isLineHiddenByJSONFold(_ line: Int) -> Bool {
        guard !hiddenJSONLineIntervals.isEmpty else { return false }
        var low = 0
        var high = hiddenJSONLineIntervals.count
        while low < high {
            let middle = low + (high - low) / 2
            if hiddenJSONLineIntervals[middle].start <= line {
                low = middle + 1
            } else {
                high = middle
            }
        }
        let candidate = low - 1
        return candidate >= 0 && line <= hiddenJSONLineIntervals[candidate].end
    }

    private func restoreJSONFoldSnapshots(in fullRange: NSRange) {
        guard !foldedJSONSnapshots.isEmpty else { return }
        textStorage.beginEditing()
        if foldedSnapshotGeneration == jsonFoldGeneration {
            for snapshot in foldedJSONSnapshots {
                let safe = NSIntersectionRange(snapshot.range, fullRange)
                guard safe.length > 0 else { continue }
                if let attributes = snapshot.attributes {
                    attributes.enumerateAttributes(
                        in: NSRange(location: 0, length: min(attributes.length, safe.length)),
                        options: []
                    ) { attributes, range, _ in
                        let target = NSRange(location: safe.location + range.location, length: min(range.length, safe.length - range.location))
                        if target.length > 0 { self.textStorage.addAttributes(attributes, range: target) }
                    }
                } else {
                    let baseline: [NSAttributedString.Key: Any] = [
                        .font: font ?? UIFont.monospacedSystemFont(ofSize: 15, weight: .regular),
                        .foregroundColor: editorPalette.foreground,
                        .paragraphStyle: NSParagraphStyle.default
                    ]
                    textStorage.addAttributes(baseline, range: safe)
                }
            }
        } else {
            // Content changed while a region was folded. The old attributed
            // substring is no longer safe to restore, so return its old range
            // to the editor's baseline style and let the highlighter refresh.
            let baseline: [NSAttributedString.Key: Any] = [
                .font: font ?? UIFont.monospacedSystemFont(ofSize: 15, weight: .regular),
                .foregroundColor: editorPalette.foreground,
                .paragraphStyle: NSParagraphStyle.default
            ]
            for snapshot in foldedJSONSnapshots {
                let safe = NSIntersectionRange(snapshot.range, fullRange)
                if safe.length > 0 { textStorage.addAttributes(baseline, range: safe) }
            }
        }
        textStorage.endEditing()
        foldedJSONSnapshots.removeAll()
        foldedSnapshotGeneration = -1
    }

    func toggleJSONFoldFromCoordinator(at line: Int) {
        guard jsonFoldingEnabled, jsonFoldRegions[line] != nil else { return }
        if foldedJSONLines.contains(line) { foldedJSONLines.remove(line) }
        else { foldedJSONLines.insert(line) }
        reapplyJSONFoldingAttributes()
        setNeedsDisplay()
        onJSONFoldingChanged?()
    }

    /// Finds the smallest foldable JSON container containing the caret or
    /// selection. Using character ranges instead of only the current line
    /// handles nested containers and multiple delimiters on one line, which
    /// is how mature editors implement “fold current block”.
    func jsonFoldLine(containing selection: NSRange) -> Int? {
        guard jsonFoldingEnabled, !jsonFoldRegions.isEmpty else { return nil }
        let sourceLength = textStorage.length
        let location = min(max(selection.location, 0), sourceLength)
        let selectionEnd = min(max(NSMaxRange(selection), location), sourceLength)
        rebuildLineNumberCacheIfNeeded()
        let currentLine = logicalLineNumber(atUTF16Offset: location)
        let currentLineStart = (currentLine > 0 && currentLine - 1 < cachedLineStarts.count)
            ? cachedLineStarts[currentLine - 1]
            : 0
        let candidates = jsonFoldRegions.compactMap { line, range -> (line: Int, range: NSRange)? in
            let end = NSMaxRange(range)
            // The gutter/menu hit can land anywhere on the opening line (not
            // only on the delimiter itself).  Treat the whole header row as
            // that container's hit target, as Scintilla does.
            let onHeader = line == currentLine && location >= currentLineStart
            let inBody = range.location <= location && location <= end
            guard onHeader || inBody else { return nil }

            // For an actual text selection, prefer a container enclosing the
            // whole selection.  This prevents a selection beginning in an
            // outer object from accidentally choosing that outer object when
            // the pointer/menu is over a nested bracket.
            if selection.length > 0,
               !onHeader,
               !(range.location <= location && selectionEnd <= end) {
                return nil
            }
            return (line, range)
        }
        return candidates.min {
            if $0.range.length != $1.range.length { return $0.range.length < $1.range.length }
            return $0.range.location > $1.range.location
        }?.line
    }

    func isJSONFoldCollapsed(at line: Int) -> Bool {
        foldedJSONLines.contains(line)
    }

    func toggleJSONFold(at line: Int) {
        toggleJSONFoldFromCoordinator(at: line)
    }

    func setAllJSONFolds(collapsed: Bool) {
        guard jsonFoldingEnabled else { return }
        foldedJSONLines = collapsed ? Set(jsonFoldRegions.keys) : []
        reapplyJSONFoldingAttributes()
        setNeedsDisplay()
        onJSONFoldingChanged?()
    }

    func deleteJSONValue(at selection: NSRange) -> NSRange? {
        guard jsonFoldingEnabled else { return nil }
        let source = text ?? ""
        guard let range = JSONValueEditing.deletionRange(in: source, selection: selection), range.length > 0 else {
            return nil
        }
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length),
              let textRange = textRange(from: start, to: end) else { return nil }
        replace(textRange, withText: "")
        selectedRange = NSRange(location: min(range.location, (text as NSString).length), length: 0)
        return range
    }

    private func toggleJSONFoldFromGutter(at point: CGPoint) {
        guard jsonFoldingEnabled else { return }
        guard textStorage.length > 0 else { return }
        // Do not use closestPosition(to:) here.  On Catalyst it is allowed to
        // return the nearest *editable* position (and can return nil while a
        // large, non-contiguous TextKit layout is catching up), so a click on
        // a visible fold mark was silently ignored.  Resolve the hit from the
        // line fragment/glyph geometry instead.  `point` is in this
        // scroll-view's bounds coordinate system, therefore its y value already
        // includes contentOffset; subtract only the text-container inset.
        let documentPoint = CGPoint(
            x: textContainerInset.left + 1,
            y: point.y - textContainerInset.top
        )
        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else { return }
        var glyph = layoutManager.glyphIndex(for: documentPoint, in: textContainer)
        glyph = min(max(glyph, 0), glyphCount - 1)
        let character = min(
            layoutManager.characterIndexForGlyph(at: glyph),
            textStorage.length
        )
        rebuildLineNumberCacheIfNeeded()
        let line = logicalLineNumber(atUTF16Offset: character)

        // Normally the marker is on the opening line itself.  If a pointer is
        // a few pixels below the marker (common when the line is partially
        // clipped at the top of the viewport), accept the nearest enclosing
        // fold as well.  This keeps the gutter forgiving without ever falling
        // back to the root object or folding the remainder of the file.
        if jsonFoldRegions[line] != nil {
            toggleJSONFoldFromCoordinator(at: line)
            return
        }
        let containing = jsonFoldRegions.compactMap { foldLine, range -> Int? in
            let rangeEnd = NSMaxRange(range)
            let startLine = logicalLineNumber(atUTF16Offset: range.location)
            let endLine = logicalLineNumber(atUTF16Offset: max(range.location, rangeEnd - 1))
            guard foldLine < line, line >= startLine, line <= endLine else { return nil }
            return foldLine
        }.max()
        if let containing {
            toggleJSONFoldFromCoordinator(at: containing)
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Keep the dedicated gutter layer above TextKit's editing gestures.
        // Catalyst can otherwise route a click on the minus sign to the
        // UITextView and the fold action appears to do nothing.
        if let foldGutterTapView, !foldGutterTapView.isHidden {
            // `hitTest` receives a point in the view's bounds coordinate
            // space.  The overlay is pinned to `bounds.minX/minY`, so test
            // that viewport rect explicitly before converting to the overlay
            // (this remains correct even when contentOffset is non-zero).
            let gutterRect = CGRect(
                x: bounds.minX,
                y: bounds.minY,
                width: foldGutterTapView.bounds.width,
                height: bounds.height
            )
            if gutterRect.contains(point) {
                let localPoint = foldGutterTapView.convert(point, from: self)
                return foldGutterTapView.hitTest(localPoint, with: event) ?? foldGutterTapView
            }
        }
        return super.hitTest(point, with: event)
    }

    func setColumnSelection(_ selection: RectangularSelection) {
        columnSelection = selection
        setNeedsDisplay()
    }

    func clearColumnSelection() {
        guard columnSelection != nil else { return }
        columnSelection = nil
        setNeedsDisplay()
    }

    func clearMultiSelections() {
        guard !multiSelections.isEmpty else { return }
        multiSelections = []
        setNeedsDisplay()
    }

    /// Adds the next identical occurrence to the multi-caret set (VS Code /
    /// Sublime “Select Next Occurrence”). The primary `selectedRange` tracks
    /// the newest match so Go To / status bar stay coherent.
    @discardableResult
    func selectNextOccurrence() -> Bool {
        clearColumnSelection()
        clearVirtualSelection(notify: false)
        let source = text as NSString
        guard source.length > 0 else { return false }

        var seed = selectedRange
        if seed.length == 0 {
            seed = wordRange(at: seed.location) ?? seed
            guard seed.length > 0 else { return false }
            selectedRange = seed
        }
        let query = source.substring(with: seed)
        guard !query.isEmpty else { return false }

        var selections = multiSelections
        if selections.isEmpty {
            selections = [seed]
        } else if !selections.contains(where: { NSEqualRanges($0, seed) }) {
            selections.append(seed)
        }

        let searchStart = selections.map { NSMaxRange($0) }.max() ?? NSMaxRange(seed)
        let haystack = source as String
        let options: String.CompareOptions = []
        let nextRange: NSRange?
        if searchStart < source.length,
           let searchLimits = Range(NSRange(location: searchStart, length: source.length - searchStart), in: haystack),
           let found = haystack.range(of: query, options: options, range: searchLimits) {
            nextRange = NSRange(found, in: haystack)
        } else if let wrapLimits = Range(NSRange(location: 0, length: max(0, searchStart)), in: haystack),
                  let found = haystack.range(of: query, options: options, range: wrapLimits) {
            // Wrap around once, skipping ranges already selected.
            let candidate = NSRange(found, in: haystack)
            nextRange = selections.contains(where: { NSEqualRanges($0, candidate) }) ? nil : candidate
        } else {
            nextRange = nil
        }

        guard let next = nextRange else {
            multiSelections = selections
            setNeedsDisplay()
            return false
        }
        if !selections.contains(where: { NSEqualRanges($0, next) }) {
            selections.append(next)
        }
        selections.sort { $0.location < $1.location }
        multiSelections = selections
        selectedRange = next
        scrollRangeToVisible(next)
        setNeedsDisplay()
        return true
    }

    private func wordRange(at location: Int) -> NSRange? {
        let source = text as NSString
        guard source.length > 0 else { return nil }
        let probe = min(max(0, location), max(0, source.length - 1))
        let identifiers = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_$"))
        var start = probe
        while start > 0 {
            let ch = source.character(at: start - 1)
            if let scalar = Unicode.Scalar(ch), identifiers.contains(scalar) {
                start -= 1
            } else {
                break
            }
        }
        var end = probe
        while end < source.length {
            let ch = source.character(at: end)
            if let scalar = Unicode.Scalar(ch), identifiers.contains(scalar) {
                end += 1
            } else {
                break
            }
        }
        guard end > start else { return nil }
        return NSRange(location: start, length: end - start)
    }

    func replaceMultiSelections(with replacement: String) {
        guard hasMultiSelections else { return }
        let source = textStorage.string as NSString
        let totalLength = source.length
        let ordered = multiSelections.sorted { $0.location < $1.location }
        guard let first = ordered.first, let last = ordered.last else { return }
        let affectedStart = min(max(0, first.location), totalLength)
        let affectedEnd = min(max(affectedStart, NSMaxRange(last)), totalLength)
        let affectedRange = NSRange(location: affectedStart, length: affectedEnd - affectedStart)
        let replacementUTF16Length = (replacement as NSString).length

        var chunks: [String] = []
        chunks.reserveCapacity(ordered.count * 2 + 1)
        var nextCarets: [NSRange] = []
        nextCarets.reserveCapacity(ordered.count)
        var cursor = affectedStart
        var delta = 0

        for rawRange in ordered {
            let loc = min(max(cursor, rawRange.location), totalLength)
            let len = min(max(0, rawRange.length), totalLength - loc)
            if loc > cursor {
                chunks.append(source.substring(with: NSRange(location: cursor, length: loc - cursor)))
            }
            chunks.append(replacement)
            nextCarets.append(NSRange(location: loc + delta + replacementUTF16Length, length: 0))
            delta += replacementUTF16Length - len
            cursor = loc + len
        }
        if cursor < affectedEnd {
            chunks.append(source.substring(with: NSRange(location: cursor, length: affectedEnd - cursor)))
        }
        let replacementText = chunks.joined()
        applyMinimalSliceEdit(
            affectedRange: affectedRange,
            replacementText: replacementText,
            actionName: "多光标编辑"
        )
        multiSelections = nextCarets
        selectedRange = nextCarets.last ?? selectedRange
        setNeedsDisplay()
        columnTextDidChange?()
    }

    private func drawMultiSelections() {
        guard hasMultiSelections else { return }
        let visibleRange = visibleCharacterRangeForOverlay()
        guard visibleRange.length > 0 else { return }
        let visibleEnd = NSMaxRange(visibleRange)

        let fillColor = UIColor.systemTeal.withAlphaComponent(0.30)
        fillColor.setFill()
        let lineHeight = font?.lineHeight ?? 14
        let startIndex = firstIndexIntersecting(visibleRange.location, in: multiSelections)
        var idx = startIndex
        while idx < multiSelections.count {
            let range = multiSelections[idx]
            if range.location > visibleEnd { break }
            idx += 1
            if range.length > 0 {
                guard !NSEqualRanges(range, selectedRange),
                      let start = position(from: beginningOfDocument, offset: range.location),
                      let end = position(from: start, offset: range.length),
                      let textRange = textRange(from: start, to: end)
                else { continue }
                for selectionRect in selectionRects(for: textRange) where !selectionRect.rect.isNull {
                    UIRectFill(selectionRect.rect)
                }
            } else {
                guard let start = position(from: beginningOfDocument, offset: range.location) else { continue }
                let caret = caretRect(for: start)
                UIRectFill(CGRect(x: caret.minX, y: caret.minY, width: 2, height: max(caret.height, lineHeight)))
            }
        }
    }

    func selectAllFast() {
        clearColumnSelection()
        clearMultiSelections()
        // Scintilla's Editor::SelectAll stores the range (0, length) and
        // invalidates only the visible client rect. It does not lay out the
        // document and it does not scroll. Setting UITextView.selectedRange
        // to that same range forces TextKit to build a selection rect for
        // every glyph, which is the remaining Command-A hitch.
        let allRange = NSRange(location: 0, length: textStorage.length)
        isSelectingAllFast = true
        captureViewportAnchor()
        let heldOffset = contentOffset
        if textStorage.length >= EditorPerformance.virtualSelectAllUTF16Length {
            virtualSelectionRange = allRange
            onVirtualSelectionChanged?(allRange)
            setNeedsDisplay()
        } else {
            virtualSelectionRange = nil
            selectedRange = allRange
        }
        if abs(contentOffset.y - heldOffset.y) > 1 || abs(contentOffset.x - heldOffset.x) > 1 {
            applyPreservedContentOffset(heldOffset)
        }
        // Keep the guard through the remainder of the current run loop so a
        // deferred selection callback cannot start the expensive column scan.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if abs(self.contentOffset.y - heldOffset.y) > 1 || abs(self.contentOffset.x - heldOffset.x) > 1 {
                self.applyPreservedContentOffset(heldOffset)
            }
            self.isSelectingAllFast = false
        }
    }

    /// Paints the virtual whole-document selection for the visible lines only.
    /// This is the same cost model as Scintilla's `EditView::DrawLine`: the
    /// selection is two integers, and only the viewport is filled.
    private func drawVirtualSelection() {
        guard let range = virtualSelectionRange, range.length > 0, textStorage.length > 0 else { return }
        let visibleRect = CGRect(origin: contentOffset, size: bounds.size)
        let containerRect = visibleRect.offsetBy(dx: -textContainerInset.left, dy: -textContainerInset.top)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        guard glyphRange.length > 0 else { return }
        let visibleChars = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let intersection = NSIntersectionRange(range, visibleChars)
        guard intersection.length > 0 else { return }
        let paintGlyphs = layoutManager.glyphRange(forCharacterRange: intersection, actualCharacterRange: nil)
        guard paintGlyphs.length > 0 else { return }
        (tintColor ?? UIColor.systemBlue).withAlphaComponent(0.28).setFill()
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: paintGlyphs,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: textContainer
        ) { rect, _ in
            UIRectFill(rect.offsetBy(dx: self.textContainerInset.left, dy: self.textContainerInset.top))
        }
    }

    func clearVirtualSelection(notify: Bool = true) {
        guard virtualSelectionRange != nil else { return }
        virtualSelectionRange = nil
        setNeedsDisplay()
        if notify { onVirtualSelectionChanged?(nil) }
    }

    override func selectAll(_ sender: Any?) {
        selectAllFast()
    }

    override func copy(_ sender: Any?) {
        if virtualSelectionRange != nil {
            UIPasteboard.general.string = text
            return
        }
        if hasMultiSelections {
            let source = textStorage.string as NSString
            UIPasteboard.general.string = multiSelections.map { range in
                guard NSMaxRange(range) <= source.length else { return "" }
                return source.substring(with: range)
            }.joined(separator: "\n")
            return
        }
        guard let selection = columnSelection else {
            super.copy(sender)
            return
        }
        let source = textStorage.string as NSString
        UIPasteboard.general.string = selection.ranges.map { range in
            guard NSMaxRange(range) <= source.length else { return "" }
            return source.substring(with: range)
        }.joined(separator: "\n")
    }

    override func cut(_ sender: Any?) {
        if virtualSelectionRange != nil {
            copy(sender)
            replaceVirtualSelection(with: "")
            return
        }
        if hasMultiSelections {
            copy(sender)
            replaceMultiSelections(with: "")
            return
        }
        if hasColumnSelection {
            copy(sender)
            replaceColumnSelections(with: "")
            return
        }
        super.cut(sender)
    }

    override func paste(_ sender: Any?) {
        if virtualSelectionRange != nil {
            replaceVirtualSelection(with: UIPasteboard.general.string ?? "")
            return
        }
        if hasMultiSelections {
            replaceMultiSelections(with: UIPasteboard.general.string ?? "")
            return
        }
        if hasColumnSelection {
            replaceColumnSelections(with: UIPasteboard.general.string ?? "")
            return
        }
        super.paste(sender)
    }

    override func deleteBackward() {
        if virtualSelectionRange != nil {
            replaceVirtualSelection(with: "")
            return
        }
        if hasMultiSelections {
            // Empty carets delete one character before each caret; ranges
            // delete their contents — same model as multi-cursor editors.
            let adjusted = multiSelections.map { range -> NSRange in
                if range.length > 0 { return range }
                let location = max(0, range.location - 1)
                return NSRange(location: location, length: range.location - location)
            }
            multiSelections = adjusted
            replaceMultiSelections(with: "")
            return
        }
        if hasColumnSelection {
            replaceColumnSelections(with: "")
            return
        }
        super.deleteBackward()
    }

    override func insertText(_ text: String) {
        if virtualSelectionRange != nil {
            replaceVirtualSelection(with: text)
            return
        }
        if hasMultiSelections {
            replaceMultiSelections(with: text)
            return
        }
        super.insertText(text)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if virtualSelectionRange != nil || hasColumnSelection || hasMultiSelections {
            if action == #selector(copy(_:))
                || action == #selector(cut(_:))
                || action == #selector(deleteBackward)
                || action == #selector(paste(_:)) {
                return true
            }
        }
        return super.canPerformAction(action, withSender: sender)
    }

    private func replaceVirtualSelection(with replacement: String) {
        guard let range = virtualSelectionRange else { return }
        let sourceLength = textStorage.length
        guard range.location == 0, range.length == sourceLength else {
            clearVirtualSelection()
            return
        }
        let replacementLength = (replacement as NSString).length
        // Always bypass `UITextView.replace(_:withText:)` for large buffers:
        // its smart-punctuation pass stalls the main thread for tens of seconds.
        if sourceLength + replacementLength >= LargeFilePolicy.largeReplacementUTF16Threshold {
            clearVirtualSelection(notify: false)
            _ = replaceLargeRange(
                range,
                with: replacement,
                selectsResult: false,
                actionName: replacement.isEmpty ? "删除" : "替换"
            )
            let finalCaret = NSRange(location: replacementLength, length: 0)
            selectedRange = finalCaret
            onVirtualSelectionChanged?(finalCaret)
            return
        }
        guard let start = position(from: beginningOfDocument, offset: 0),
              let end = position(from: start, offset: sourceLength),
              let textRange = textRange(from: start, to: end)
        else { return }
        replace(textRange, withText: replacement)
        clearVirtualSelection()
        selectedRange = NSRange(location: replacementLength, length: 0)
    }

    func replaceColumnSelections(with replacement: String) {
        guard let selection = columnSelection, !selection.ranges.isEmpty else { return }
        rebuildLineNumberCacheIfNeeded()
        guard let plan = RectangularSelectionEngine.planReplacement(
            in: textStorage.string as NSString,
            lineStarts: cachedLineStarts,
            selection: selection,
            with: replacement
        ) else { return }

        applyMinimalSliceEdit(
            affectedRange: plan.affectedRange,
            replacementText: plan.replacementText,
            actionName: "列编辑"
        )
        selectedRange = NSRange(location: min(plan.caretLocation, textStorage.length), length: 0)
        if let next = plan.nextSelection {
            setColumnSelection(next)
        } else {
            clearColumnSelection()
        }
        columnTextDidChange?()
    }

    /// Replaces only `affectedRange` in `textStorage` and records only that
    /// minimal slice in the undo manager (instead of retaining full-document
    /// copies on every column/multi-cursor keystroke).
    private func applyMinimalSliceEdit(
        affectedRange: NSRange,
        replacementText: String,
        actionName: String
    ) {
        let source = textStorage.string as NSString
        let safeRange = NSIntersectionRange(affectedRange, NSRange(location: 0, length: source.length))
        let previousSlice = source.substring(with: safeRange)
        let replacementLen = (replacementText as NSString).length
        let newRange = NSRange(location: safeRange.location, length: replacementLen)

        undoManager?.registerUndo(withTarget: self) { target in
            target.restoreSliceForUndo(range: newRange, restoredText: previousSlice, actionName: actionName)
        }
        undoManager?.setActionName(actionName)

        let baselineAttrs: [NSAttributedString.Key: Any] = [
            .font: font ?? UIFont.monospacedSystemFont(ofSize: 15, weight: .regular),
            .foregroundColor: editorPalette.foreground
        ]
        textStorage.beginEditing()
        textStorage.replaceCharacters(in: safeRange, with: NSAttributedString(string: replacementText, attributes: baselineAttrs))
        textStorage.endEditing()
        invalidateLineNumberCache()
    }

    private func restoreSliceForUndo(range: NSRange, restoredText: String, actionName: String) {
        let source = textStorage.string as NSString
        let safeRange = NSIntersectionRange(range, NSRange(location: 0, length: source.length))
        let currentSlice = source.substring(with: safeRange)
        let restoredLen = (restoredText as NSString).length
        let redoRange = NSRange(location: safeRange.location, length: restoredLen)

        undoManager?.registerUndo(withTarget: self) { target in
            target.restoreSliceForUndo(range: redoRange, restoredText: currentSlice, actionName: actionName)
        }
        undoManager?.setActionName(actionName)

        let baselineAttrs: [NSAttributedString.Key: Any] = [
            .font: font ?? UIFont.monospacedSystemFont(ofSize: 15, weight: .regular),
            .foregroundColor: editorPalette.foreground
        ]
        textStorage.beginEditing()
        textStorage.replaceCharacters(in: safeRange, with: NSAttributedString(string: restoredText, attributes: baselineAttrs))
        textStorage.endEditing()
        invalidateLineNumberCache()
        selectedRange = NSRange(location: min(safeRange.location, textStorage.length), length: 0)
        clearColumnSelection()
        clearMultiSelections()
        columnTextDidChange?()
    }

    /// Replaces `range` with `replacement` for edits that touch megabytes of text.
    ///
    /// `UITextView.replace(_:withText:)` runs the keyboard's smart-punctuation
    /// check even when smart quotes/dashes are off, and that check tokenises the
    /// text around the edit. Formatting a 27 MB single-line JSON spent more than
    /// a minute in it with the UI frozen. Rebuilding the string and assigning it
    /// (the path search/replace already uses) keeps one undo step and avoids it.
    ///
    /// A selected result is only restored natively while it is small; a huge
    /// native selection would make TextKit lay out every glyph, so a result that
    /// covers the whole buffer is re-selected as the cheap virtual selection and
    /// anything else collapses to a caret.
    func replaceLargeRange(
        _ range: NSRange,
        with replacement: String,
        selectsResult: Bool,
        actionName: String
    ) -> Bool {
        let current = (text ?? "") as NSString
        guard range.location >= 0, NSMaxRange(range) <= current.length else { return false }
        let replacementLength = (replacement as NSString).length
        let coversWholeText = range.location == 0 && range.length == current.length
        let newText = coversWholeText
            ? replacement
            : current.replacingCharacters(in: range, with: replacement)
        let nativeSelectionLimit = 4_096
        let keepsNativeSelection = selectsResult && replacementLength <= nativeSelectionLimit
        applySearchReplacement(
            newText,
            selection: NSRange(location: range.location, length: keepsNativeSelection ? replacementLength : 0)
        )
        undoManager?.setActionName(actionName)
        if selectsResult, !keepsNativeSelection, coversWholeText {
            selectAllFast()
        }
        return true
    }

    /// Keep one search operation in the editor's native undo/redo stack.
    func applySearchReplacement(_ newText: String, selection: NSRange) {
        let previousText = text ?? ""
        let previousSelection = virtualSelectionRange ?? selectedRange
        undoManager?.registerUndo(withTarget: self) { target in
            target.applySearchReplacement(previousText, selection: previousSelection)
        }
        undoManager?.setActionName("替换")
        let savedDelegate = delegate
        delegate = nil
        clearVirtualSelection(notify: false)
        clearColumnSelection()
        text = newText
        let length = (newText as NSString).length
        let start = min(max(0, selection.location), length)
        selectedRange = NSRange(location: start, length: min(max(0, selection.length), length - start))
        delegate = savedDelegate
        columnTextDidChange?()
    }

    private func restoreTextForColumnUndo(_ restoredText: String) {
        let currentText = text ?? ""
        undoManager?.registerUndo(withTarget: self) { target in
            target.restoreTextForColumnUndo(currentText)
        }
        text = restoredText
        invalidateLineNumberCache()
        selectedRange = NSRange(location: min(selectedRange.location, (restoredText as NSString).length), length: 0)
        clearColumnSelection()
        columnTextDidChange?()
    }

    private func visibleCharacterRangeForOverlay() -> NSRange {
        guard textStorage.length > 0 else { return NSRange(location: 0, length: 0) }
        let visibleRect = CGRect(origin: contentOffset, size: bounds.size)
        let containerRect = visibleRect.offsetBy(dx: -textContainerInset.left, dy: -textContainerInset.top)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        guard glyphRange.length > 0 else { return NSRange(location: 0, length: 0) }
        return layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
    }

    private func firstIndexIntersecting(_ location: Int, in ranges: [NSRange]) -> Int {
        var low = 0
        var high = ranges.count
        while low < high {
            let mid = low + (high - low) / 2
            if NSMaxRange(ranges[mid]) < location {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    private func drawColumnSelection() {
        guard let selection = columnSelection, !selection.ranges.isEmpty else { return }
        let visibleRange = visibleCharacterRangeForOverlay()
        guard visibleRange.length > 0 else { return }
        let visibleEnd = NSMaxRange(visibleRange)

        let fillColor = UIColor.systemGreen.withAlphaComponent(0.28)
        fillColor.setFill()
        let lineHeight = font?.lineHeight ?? 14

        let startIndex = firstIndexIntersecting(visibleRange.location, in: selection.ranges)
        var idx = startIndex
        while idx < selection.ranges.count {
            let range = selection.ranges[idx]
            if range.location > visibleEnd { break }
            idx += 1
            guard
                let start = position(from: beginningOfDocument, offset: range.location),
                let end = position(from: start, offset: range.length),
                let textRange = textRange(from: start, to: end)
            else { continue }

            if range.length == 0 {
                let caret = caretRect(for: start)
                UIRectFill(CGRect(x: caret.minX, y: caret.minY, width: 2, height: max(caret.height, lineHeight)))
            } else {
                for selectionRect in selectionRects(for: textRange) where !selectionRect.rect.isNull {
                    UIRectFill(selectionRect.rect)
                }
            }
        }
    }

    func invalidateLineNumberCache() {
        lineNumberCacheIsValid = false
        setNeedsDisplay()
    }

    private func lineVerticalSpan(forZeroBasedLine lineIndex: Int) -> (minY: CGFloat, maxY: CGFloat) {
        let totalLength = textStorage.length
        guard totalLength > 0, cachedLineStarts.indices.contains(lineIndex) else {
            return (0, uniformLineHeight())
        }
        let start = cachedLineStarts[lineIndex]
        let nextLineStart = lineIndex + 1 < cachedLineStarts.count ? cachedLineStarts[lineIndex + 1] : totalLength
        let rawLength = max(0, nextLineStart - start)
        // Exclude trailing newline when the line has content so TextKit does not
        // include an empty extra line fragment below wrapped text.
        var measuredLength = rawLength
        if measuredLength > 1, isNewline(at: start + measuredLength - 1) {
            measuredLength -= 1
            if measuredLength > 1, isNewline(at: start + measuredLength - 1) {
                measuredLength -= 1
            }
        }
        let charRange = NSRange(location: min(start, max(0, totalLength - 1)), length: max(1, min(measuredLength, totalLength - min(start, max(0, totalLength - 1)))))
        layoutManager.ensureLayout(forCharacterRange: charRange)
        let glyphRange = layoutManager.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphRange.length > 0, glyphRange.location < glyphCount else {
            let fallbackY = CGFloat(lineIndex) * uniformLineHeight()
            return (fallbackY, fallbackY + uniformLineHeight())
        }
        let firstGlyph = glyphRange.location
        let lastGlyph = min(glyphCount - 1, NSMaxRange(glyphRange) - 1)
        let firstRect = layoutManager.lineFragmentRect(forGlyphAt: firstGlyph, effectiveRange: nil)
        let lastRect = firstGlyph == lastGlyph
            ? firstRect
            : layoutManager.lineFragmentRect(forGlyphAt: lastGlyph, effectiveRange: nil)
        let minY = min(firstRect.minY, lastRect.minY)
        let maxY = max(firstRect.maxY, lastRect.maxY, minY + 1)
        return (minY, maxY)
    }

    func markdownViewportPosition() -> MarkdownScrollPosition {
        rebuildLineNumberCacheIfNeeded()
        let totalLength = textStorage.length
        guard totalLength > 0 else { return MarkdownScrollPosition() }
        let totalLines = max(1, cachedLineStarts.count)
        let inset = adjustedContentInset
        let minOffsetY = -inset.top
        let visibleHeight = max(1, bounds.height - inset.top - inset.bottom)
        let contentHeight = max(visibleHeight, contentSize.height)
        let extent = max(0, contentHeight - visibleHeight)
        let clampedOffset = min(extent, max(0, contentOffset.y - minOffsetY))
        let progress = extent > 0 ? Double(clampedOffset / extent) : 0

        if progress <= 0.0005 {
            return MarkdownScrollPosition(sourceLine: 1, progress: 0)
        }
        if progress >= 0.9995 {
            return MarkdownScrollPosition(sourceLine: Double(totalLines) + 1.0, progress: 1)
        }

        // Proportional viewport anchor: matches MarkdownPreviewBridge's
        // `anchorY = y + progress * innerH`, so top aligns at top, center at
        // center, and bottom at bottom even when rendered heights differ.
        let anchorContentY = clampedOffset + CGFloat(progress) * visibleHeight
        let containerY = max(0, anchorContentY - textContainerInset.top)
        let probeRect = CGRect(
            x: 0,
            y: max(0, containerY - uniformLineHeight() * 2),
            width: max(bounds.width, 1),
            height: uniformLineHeight() * 4
        )
        layoutManager.ensureLayout(forBoundingRect: probeRect, in: textContainer)
        let glyphCount = layoutManager.numberOfGlyphs
        guard glyphCount > 0 else {
            return MarkdownScrollPosition(sourceLine: 1 + progress * Double(totalLines), progress: progress)
        }
        let glyph = min(
            layoutManager.glyphIndex(for: CGPoint(x: textContainer.lineFragmentPadding, y: containerY), in: textContainer),
            glyphCount - 1
        )
        let character = min(totalLength - 1, layoutManager.characterIndexForGlyph(at: glyph))
        let line = logicalLineNumber(atUTF16Offset: character)
        let span = lineVerticalSpan(forZeroBasedLine: max(0, line - 1))
        let fraction = min(1, max(0, (containerY - span.minY) / max(1, span.maxY - span.minY)))
        return MarkdownScrollPosition(sourceLine: Double(line) + Double(fraction), progress: progress)
    }

    func scrollToMarkdownPosition(_ position: MarkdownScrollPosition) {
        rebuildLineNumberCacheIfNeeded()
        let totalLines = max(1, cachedLineStarts.count)
        let inset = adjustedContentInset
        let minOffsetY = -inset.top
        let visibleHeight = max(1, bounds.height - inset.top - inset.bottom)
        let contentHeight = max(visibleHeight, contentSize.height)
        let extent = max(0, contentHeight - visibleHeight)
        guard extent > 0 else { return }

        if position.sourceLine <= 1.001 || position.progress <= 0.0005 {
            setContentOffset(CGPoint(x: contentOffset.x, y: minOffsetY), animated: false)
            return
        }
        if position.sourceLine >= Double(totalLines) + 0.999 || position.progress >= 0.9995 {
            setContentOffset(CGPoint(x: contentOffset.x, y: minOffsetY + extent), animated: false)
            return
        }

        let zeroBased = min(totalLines - 1, max(0, Int(floor(position.sourceLine)) - 1))
        let frac = min(1, max(0, position.sourceLine - floor(position.sourceLine)))
        let span = lineVerticalSpan(forZeroBasedLine: zeroBased)
        let anchorContentY = textContainerInset.top + span.minY + CGFloat(frac) * max(1, span.maxY - span.minY)
        // Exact inverse of `anchorContentY = clampedOffset * (contentHeight / extent)`
        let targetOffset = min(extent, max(0, anchorContentY * (extent / contentHeight)))
        setContentOffset(CGPoint(x: contentOffset.x, y: minOffsetY + targetOffset), animated: false)
    }

    private func rebuildLineNumberCacheIfNeeded() {
        guard !lineNumberCacheIsValid else { return }
        // Scan the storage in place: `text` copies the whole document into a
        // new String on every access, and this runs after each edit.
        let source = textStorage.string as NSString
        let length = source.length
        var starts = [0]
        starts.reserveCapacity(max(1, length / 40))
        let chunk = 8_192
        var buffer = [unichar](repeating: 0, count: chunk)
        var location = 0
        while location < length {
            let count = min(chunk, length - location)
            source.getCharacters(&buffer, range: NSRange(location: location, length: count))
            for offset in 0..<count where buffer[offset] == 10 {
                starts.append(location + offset + 1)
            }
            location += count
        }
        cachedLineStarts = starts
        lineNumberCacheIsValid = true
    }
}

/// Transparent control layered over the line-number gutter.  A plain
/// `UITapGestureRecognizer` on a clear UIView is unreliable on Mac Catalyst:
/// UIScrollView/UITextView's editing recognizers can win the hit-test and the
/// visible fold mark then appears inert.  UIControl's touch-up-inside path is
/// dispatched by UIKit before those editing gestures, so it remains reliable
/// for mouse clicks on large documents as well.
private final class FoldGutterTapView: UIControl {
    var onTap: ((CGPoint) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        guard let touch else { return }
        onTap?(touch.location(in: self))
    }
}

/// Lightweight viewport-sized overlay view that renders paint-only editor
/// layers (virtual Select All, column selection, multi-carets, whitespace) so
/// scrolling never triggers `UITextView.setNeedsDisplay()`.
private final class EditorOverlayView: UIView {
    weak var owner: LineNumberTextView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let owner, owner.hasScrollingOverlays, let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        context.translateBy(x: -frame.minX, y: -frame.minY)
        owner.drawOverlays(in: frame)
        context.restoreGState()
    }
}

/// Paints search matches beneath the text canvas for its owning text view.
private final class SearchHighlightUnderlayView: UIView {
    weak var owner: LineNumberTextView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let owner, let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        context.translateBy(x: -frame.minX, y: -frame.minY)
        owner.isDrawingSearchUnderlay = true
        owner.drawSearchUnderlay(in: frame)
        owner.isDrawingSearchUnderlay = false
        context.restoreGState()
    }
}

/// Paints the line-number gutter for its owning text view. Pinned to the
/// visible bounds; clicks pass through to the editor.
private final class LineNumberGutterView: UIView {
    weak var owner: LineNumberTextView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let owner, let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        context.translateBy(x: -frame.minX, y: -frame.minY)
        owner.isDrawingGutter = true
        owner.drawGutter(in: frame)
        owner.isDrawingGutter = false
        context.restoreGState()
    }
}

private final class GutterLayoutObserver: NSObject, NSLayoutManagerDelegate {
    weak var owner: LineNumberTextView?

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        didCompleteLayoutFor textContainer: NSTextContainer?,
        atEnd layoutFinishedFlag: Bool
    ) {
        owner?.textLayoutDidChange()
    }
}

private extension Array where Element == Int {
    func partitioningIndex(where belongsInSecondPartition: (Int) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = low + (high - low) / 2
            if belongsInSecondPartition(self[middle]) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}

struct MarkdownScrollRequest {
    let documentID: UUID
    let position: MarkdownScrollPosition
}

extension Notification.Name {
    static let markdownEditorDidScroll = Self("NotepadPlus.markdownEditorDidScroll")
    static let markdownPreviewDidScroll = Self("NotepadPlus.markdownPreviewDidScroll")
    static let markdownCopyRequested = Self("NotepadPlus.markdownCopyRequested")
}
