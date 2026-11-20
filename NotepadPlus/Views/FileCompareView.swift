import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Side-by-side text comparison between two open documents or files on disk.
///
/// The heavy lifting lives in `TextDiffEngine` (SharedCore); this view only
/// picks the two sides, runs the diff off the main thread and renders rows
/// lazily so very large comparisons stay responsive.
struct FileCompareView: View {
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var preferences: EditorPreferences
    let dismiss: () -> Void

    // MARK: Sources

    private struct LoadedFile: Identifiable, Equatable {
        let id: String
        let name: String
        let path: String
        let text: String
    }

    private enum Side { case left, right }

    @State private var leftID: String = ""
    @State private var rightID: String = ""
    @State private var loadedFiles: [LoadedFile] = []
    @State private var importTarget: Side = .left
    @State private var isImporterPresented = false
    @State private var loadingMessage: String?
    @State private var errorMessage: String?

    // MARK: Options & result

    @State private var whitespace: TextDiffOptions.Whitespace = .exact
    @State private var ignoreCase = false
    @State private var showsOnlyDifferences = false
    @State private var result: TextDiffResult?
    @State private var resultTitles: (left: String, right: String) = ("", "")
    @State private var items: [DisplayItem] = []
    @State private var expandedFolds: Set<Int> = []
    @State private var isComputing = false
    @State private var generation = 0
    @State private var currentHunk: Int?
    @State private var scrollTarget: ScrollTarget?
    @State private var didSetDefaults = false

    private struct ScrollTarget: Equatable {
        let rowID: Int
        let token: Int
    }

    private static let contextLines = 3
    private static let documentPrefix = "doc:"
    private static let filePrefix = "file:"

    // MARK: Display model

    struct DisplayItem: Identifiable, Equatable {
        /// Row id for rows; `-1 - firstRowIndex` for a folded run.
        let id: Int
        let row: TextDiffRow?
        let foldedCount: Int
        var foldStart: Int { -1 - id }
    }

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                header
                Divider()
                content
            }
            .onChange(of: scrollTarget) { _, target in
                guard let target else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(target.rowID, anchor: .center)
                }
            }
        }
        .background(Color(uiColor: .systemBackground))
        .onAppear(perform: applyDefaultsIfNeeded)
        .onChange(of: leftID) { _, _ in recompute() }
        .onChange(of: rightID) { _, _ in recompute() }
        .onChange(of: whitespace) { _, _ in recompute() }
        .onChange(of: ignoreCase) { _, _ in recompute() }
        .onChange(of: showsOnlyDifferences) { _, _ in
            expandedFolds.removeAll()
            rebuildItems()
        }
        .onChange(of: workspace.documents.map(\.id)) { _, _ in validateSelection() }
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { outcome in
            switch outcome {
            case .success(let urls):
                if let url = urls.first { load(url, into: importTarget) }
            case .failure(let error):
                errorMessage = "选择文件失败：\(error.localizedDescription)"
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                sourcePicker(title: "左侧", selection: $leftID, side: .left)
                Button {
                    swap(&leftID, &rightID)
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .help("交换左右两侧")
                .disabled(leftID.isEmpty && rightID.isEmpty)
                sourcePicker(title: "右侧", selection: $rightID, side: .right)
            }

            HStack(spacing: 10) {
                Menu {
                    Picker("空白字符", selection: $whitespace) {
                        Text("区分空白").tag(TextDiffOptions.Whitespace.exact)
                        Text("忽略行尾空白").tag(TextDiffOptions.Whitespace.ignoreTrailing)
                        Text("忽略所有空白").tag(TextDiffOptions.Whitespace.ignoreAll)
                    }
                } label: {
                    Label(whitespaceTitle, systemImage: "space")
                }
                Toggle("忽略大小写", isOn: $ignoreCase)
                    .toggleStyle(.button)
                Toggle("仅显示差异", isOn: $showsOnlyDifferences)
                    .toggleStyle(.button)

                Spacer(minLength: 8)

                if isComputing {
                    ProgressView().controlSize(.small)
                    Text("正在比对…").font(.caption).foregroundStyle(.secondary)
                } else if let loadingMessage {
                    ProgressView().controlSize(.small)
                    Text(loadingMessage).font(.caption).foregroundStyle(.secondary)
                } else if let result {
                    summary(result)
                }

                Button { step(-1) } label: { Image(systemName: "chevron.up") }
                    .help("上一处差异（⌘[）")
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled((result?.hunks.isEmpty ?? true))
                Button { step(1) } label: { Image(systemName: "chevron.down") }
                    .help("下一处差异（⌘]）")
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled((result?.hunks.isEmpty ?? true))

                Menu {
                    Button("复制为统一差异格式（diff -u）", action: copyPatch)
                        .disabled(result?.isIdentical ?? true)
                    Button("重新比对", action: recompute)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help("更多")

                Button("关闭") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var whitespaceTitle: String {
        switch whitespace {
        case .exact: "区分空白"
        case .ignoreTrailing: "忽略行尾空白"
        case .ignoreAll: "忽略所有空白"
        }
    }

    private func summary(_ result: TextDiffResult) -> some View {
        HStack(spacing: 8) {
            if result.isIdentical {
                Label("内容相同", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Text("\(currentHunkLabel(result)) 处差异")
                Text("+\(result.addedLines)").foregroundStyle(.green)
                Text("−\(result.removedLines)").foregroundStyle(.red)
                Text("~\(result.changedLines)").foregroundStyle(.orange)
                if result.isSimplified {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help("两侧差异过大，部分区域已简化为整块替换")
                }
            }
        }
        .font(.caption.monospacedDigit())
    }

    private func currentHunkLabel(_ result: TextDiffResult) -> String {
        if let currentHunk { return "\(currentHunk + 1)/\(result.hunks.count)" }
        return "\(result.hunks.count)"
    }

    private func sourcePicker(title: String, selection: Binding<String>, side: Side) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker(title, selection: selection) {
                if selection.wrappedValue.isEmpty {
                    Text("请选择…").tag("")
                }
                Section("已打开的文档") {
                    ForEach(workspace.documents) { document in
                        Text(documentLabel(document)).tag(Self.documentPrefix + document.id.uuidString)
                    }
                }
                if !loadedFiles.isEmpty {
                    Section("磁盘文件") {
                        ForEach(loadedFiles) { file in
                            Text(file.name).tag(file.id)
                        }
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity)

            Button {
                importTarget = side
                isImporterPresented = true
            } label: {
                Image(systemName: "folder")
            }
            .help("选择磁盘上的文件…")
        }
        .frame(maxWidth: .infinity)
    }

    private func documentLabel(_ document: EditorDocument) -> String {
        document.isDirty ? "\(document.title) •" : document.title
    }

    // MARK: Body content

    @ViewBuilder
    private var content: some View {
        if leftID.isEmpty || rightID.isEmpty {
            ContentUnavailableView(
                "选择要比对的两个文件",
                systemImage: "rectangle.split.2x1",
                description: Text("可从已打开的文档中选择，或点击文件夹按钮选择磁盘上的文件。")
            )
        } else if let result {
            if result.isIdentical {
                ContentUnavailableView(
                    "两侧内容相同",
                    systemImage: "checkmark.circle",
                    description: Text(identicalDescription(result))
                )
            } else {
                diffList
            }
        } else {
            Spacer()
            ProgressView("正在比对…")
            Spacer()
        }
    }

    private func identicalDescription(_ result: TextDiffResult) -> String {
        var parts = ["共 \(result.leftLineCount) 行"]
        if whitespace != .exact { parts.append(whitespaceTitle) }
        if ignoreCase { parts.append("忽略大小写") }
        return parts.joined(separator: " · ")
    }

    private var diffList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                columnTitle(resultTitles.left)
                Divider()
                columnTitle(resultTitles.right)
            }
            .frame(height: 24)
            .background(Color(uiColor: .secondarySystemBackground))
            Divider()
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        if let row = item.row {
                            DiffRowView(
                                row: row,
                                isCurrent: isInCurrentHunk(row.id),
                                onOpenLeft: { open(.left, line: row.leftLine) },
                                onOpenRight: { open(.right, line: row.rightLine) }
                            )
                            .id(row.id)
                        } else {
                            foldRow(item)
                                .id(item.id)
                        }
                    }
                }
            }
        }
    }

    private func columnTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func foldRow(_ item: DisplayItem) -> some View {
        Button {
            expandedFolds.insert(item.foldStart)
            rebuildItems()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.up.chevron.down")
                Text("展开 \(item.foldedCount) 行相同内容")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.08))
        }
        .buttonStyle(.plain)
    }

    private func isInCurrentHunk(_ rowID: Int) -> Bool {
        guard let currentHunk, let hunks = result?.hunks, hunks.indices.contains(currentHunk) else { return false }
        return hunks[currentHunk].contains(rowID)
    }

    // MARK: Actions

    private func step(_ direction: Int) {
        guard let result, !result.hunks.isEmpty else { return }
        let count = result.hunks.count
        let next: Int
        if let currentHunk {
            next = ((currentHunk + direction) % count + count) % count
        } else {
            next = direction > 0 ? 0 : count - 1
        }
        currentHunk = next
        let target = result.hunks[next].lowerBound
        scrollTarget = ScrollTarget(rowID: target, token: (scrollTarget?.token ?? 0) + 1)
    }

    private func open(_ side: Side, line: Int?) {
        guard let line else { return }
        let id = side == .left ? leftID : rightID
        guard id.hasPrefix(Self.documentPrefix),
              let uuid = UUID(uuidString: String(id.dropFirst(Self.documentPrefix.count))),
              let document = workspace.documents.first(where: { $0.id == uuid })
        else { return }
        workspace.activate(document)
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            document.goToLine(line)
        }
    }

    private func copyPatch() {
        guard let result else { return }
        UIPasteboard.general.string = TextDiffEngine.unifiedPatch(
            result,
            leftName: resultTitles.left,
            rightName: resultTitles.right
        )
    }

    // MARK: Source resolution

    private func resolve(_ id: String) -> (title: String, text: String)? {
        if id.hasPrefix(Self.documentPrefix) {
            guard let uuid = UUID(uuidString: String(id.dropFirst(Self.documentPrefix.count))),
                  let document = workspace.documents.first(where: { $0.id == uuid })
            else { return nil }
            return (document.title, document.content)
        }
        if let file = loadedFiles.first(where: { $0.id == id }) {
            return (file.name, file.text)
        }
        return nil
    }

    private func applyDefaultsIfNeeded() {
        guard !didSetDefaults else { return }
        didSetDefaults = true
        guard let active = workspace.activeDocument else { return }
        leftID = Self.documentPrefix + active.id.uuidString
        // Prefer another tab that looks like a version of the same file.
        let others = workspace.documents.filter { $0.id != active.id }
        let sameName = others.first { $0.title == active.title }
        if let partner = sameName ?? others.first {
            rightID = Self.documentPrefix + partner.id.uuidString
        }
    }

    private func validateSelection() {
        if !leftID.isEmpty, resolve(leftID) == nil { leftID = "" }
        if !rightID.isEmpty, resolve(rightID) == nil { rightID = "" }
    }

    private func load(_ url: URL, into side: Side) {
        errorMessage = nil
        loadingMessage = "正在读取 \(url.lastPathComponent)…"
        let granted = url.startAccessingSecurityScopedResource()
        Task {
            let outcome: Result<EditorDocument.DecodedFile, Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                    if let size = attributes[.size] as? Int, size > 200 * 1024 * 1024 {
                        throw CompareFileError.tooLarge
                    }
                    let data = try Data(contentsOf: url, options: [.mappedIfSafe])
                    if data.prefix(8_192).contains(0) {
                        // UTF-16 text has NULs too; only reject when it is not valid UTF-16 text.
                        let bom = data.prefix(2)
                        let looksUTF16 = bom == Data([0xFF, 0xFE]) || bom == Data([0xFE, 0xFF])
                        if !looksUTF16 { throw CompareFileError.binary }
                    }
                    return try EditorDocument.decode(data)
                }
            }.value
            if granted { url.stopAccessingSecurityScopedResource() }
            loadingMessage = nil
            switch outcome {
            case .success(let decoded):
                let id = Self.filePrefix + url.standardizedFileURL.path
                let file = LoadedFile(id: id, name: url.lastPathComponent, path: url.path, text: decoded.text)
                if let index = loadedFiles.firstIndex(where: { $0.id == id }) {
                    loadedFiles[index] = file
                } else {
                    loadedFiles.append(file)
                }
                if side == .left { leftID = id } else { rightID = id }
                // Re-selecting the same id after a reload must still refresh.
                recompute()
            case .failure(let error):
                errorMessage = "无法读取 \(url.lastPathComponent)：\(error.localizedDescription)"
            }
        }
    }

    // MARK: Diff

    private func recompute() {
        generation += 1
        let token = generation
        currentHunk = nil
        expandedFolds.removeAll()
        guard let left = resolve(leftID), let right = resolve(rightID) else {
            result = nil
            items = []
            isComputing = false
            return
        }
        isComputing = true
        let options = TextDiffOptions(whitespace: whitespace, ignoreCase: ignoreCase)
        Task.detached(priority: .userInitiated) {
            let computed = TextDiffEngine.diff(left: left.text, right: right.text, options: options)
            await MainActor.run {
                guard token == generation else { return }
                result = computed
                resultTitles = (left.title, right.title)
                isComputing = false
                rebuildItems()
                // Land on the first difference so the result is useful at once.
                if !computed.hunks.isEmpty { step(1) }
            }
        }
    }

    private func rebuildItems() {
        guard let result else {
            items = []
            return
        }
        let rows = result.rows
        guard showsOnlyDifferences, !result.hunks.isEmpty else {
            items = rows.map { DisplayItem(id: $0.id, row: $0, foldedCount: 0) }
            return
        }
        // Keep `contextLines` around each hunk; fold the rest.
        var keep = [Bool](repeating: false, count: rows.count)
        for hunk in result.hunks {
            let lo = max(0, hunk.lowerBound - Self.contextLines)
            let hi = min(rows.count, hunk.upperBound + Self.contextLines)
            for index in lo..<hi { keep[index] = true }
        }
        var built: [DisplayItem] = []
        var index = 0
        while index < rows.count {
            if keep[index] || expandedFolds.contains(index) {
                built.append(DisplayItem(id: rows[index].id, row: rows[index], foldedCount: 0))
                index += 1
                continue
            }
            let start = index
            while index < rows.count, !keep[index] { index += 1 }
            if expandedFolds.contains(start) {
                for expanded in start..<index {
                    built.append(DisplayItem(id: rows[expanded].id, row: rows[expanded], foldedCount: 0))
                }
            } else {
                built.append(DisplayItem(id: -1 - start, row: nil, foldedCount: index - start))
            }
        }
        items = built
    }
}

private enum CompareFileError: LocalizedError {
    case tooLarge
    case binary

    var errorDescription: String? {
        switch self {
        case .tooLarge: "文件超过 200 MB，无法比对。"
        case .binary: "看起来是二进制文件，无法按文本比对。"
        }
    }
}

// MARK: - Row

private struct DiffRowView: View {
    let row: TextDiffRow
    let isCurrent: Bool
    let onOpenLeft: () -> Void
    let onOpenRight: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            side(
                line: row.leftLine, text: row.leftText, highlights: row.leftHighlights,
                isLeft: true, onOpen: onOpenLeft
            )
            Divider()
            side(
                line: row.rightLine, text: row.rightText, highlights: row.rightHighlights,
                isLeft: false, onOpen: onOpenRight
            )
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .leading) {
            if isCurrent {
                Rectangle().fill(Color.accentColor).frame(width: 3)
            }
        }
    }

    private func side(
        line: Int?,
        text: String,
        highlights: [NSRange],
        isLeft: Bool,
        onOpen: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(line.map(String.init) ?? "")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
                .padding(.top, 1)
            Text(attributed(text, highlights: highlights, isLeft: isLeft))
                .font(.system(size: 12, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(background(isLeft: isLeft))
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onOpen)
    }

    private func background(isLeft: Bool) -> Color {
        switch row.kind {
        case .equal: return .clear
        case .removed: return isLeft ? Color.red.opacity(0.16) : Color.secondary.opacity(0.07)
        case .added: return isLeft ? Color.secondary.opacity(0.07) : Color.green.opacity(0.16)
        case .changed: return Color.orange.opacity(0.14)
        }
    }

    private func attributed(_ text: String, highlights: [NSRange], isLeft: Bool) -> AttributedString {
        var result = AttributedString(text.isEmpty ? " " : text)
        guard !text.isEmpty, !highlights.isEmpty else { return result }
        let color = isLeft ? Color.red.opacity(0.38) : Color.green.opacity(0.38)
        for range in highlights {
            guard let swiftRange = Range(range, in: text) else { continue }
            let lowerOffset = text.distance(from: text.startIndex, to: swiftRange.lowerBound)
            let length = text.distance(from: swiftRange.lowerBound, to: swiftRange.upperBound)
            let lower = result.index(result.startIndex, offsetByCharacters: lowerOffset)
            let upper = result.index(lower, offsetByCharacters: length)
            result[lower..<upper].backgroundColor = color
        }
        return result
    }
}
