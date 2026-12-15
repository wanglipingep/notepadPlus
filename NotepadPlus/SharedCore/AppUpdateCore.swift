import Foundation

/// A dotted marketing version plus an optional build number, ordered
/// numerically (`2.10.0` > `2.9.8`; `2.9.8` == `2.9.8.0`).
public struct AppVersion: Comparable, CustomStringConvertible {
    public let components: [Int]
    public let build: Int?

    public init?(_ version: String, build: Int? = nil) {
        let parts = version.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard !numbers.isEmpty, numbers.count == parts.count else { return nil }
        components = numbers
        self.build = build
    }

    public var description: String {
        let version = components.map(String.init).joined(separator: ".")
        return build.map { "\(version) (Build \($0))" } ?? version
    }

    /// Builds only break ties between equal versions, and only when both
    /// sides know theirs.
    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        if let left = lhs.build, let right = rhs.build { return left < right }
        return false
    }

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }
}

/// When automatic update checks run and when they may interrupt the user.
public enum AppUpdateTiming {
    /// Automatic reminders never come closer together than this, whatever
    /// the user answered last time (“稍后提醒” included).
    public static let minimumPromptInterval: TimeInterval = 24 * 60 * 60
    public static let checkInterval: TimeInterval = 24 * 60 * 60
    /// Offline or server trouble: try again later, silently.
    public static let failureRetryInterval: TimeInterval = 6 * 60 * 60

    public static func isCheckDue(nextCheck: Date?, now: Date) -> Bool {
        guard let nextCheck else { return true }
        return now >= nextCheck
    }

    public static func nextCheck(after now: Date, succeeded: Bool) -> Date {
        now.addingTimeInterval(succeeded ? checkInterval : failureRetryInterval)
    }

    public static func mayPromptAutomatically(lastPrompt: Date?, now: Date) -> Bool {
        guard let lastPrompt else { return true }
        // A slightly fast clock earlier still waits; a stamp more than a day
        // in the future is bogus and must not block reminders until then.
        guard lastPrompt <= now else {
            return lastPrompt.timeIntervalSince(now) > minimumPromptInterval
        }
        return now.timeIntervalSince(lastPrompt) >= minimumPromptInterval
    }
}

public struct AppUpdateDownloadCandidate: Equatable {
    public enum Source: String, Equatable {
        case official = "官网"
        case github = "GitHub 备用源"
    }

    public let source: Source
    public let url: URL

    public init(source: Source, url: URL) {
        self.source = source
        self.url = url
    }
}

/// The release currently offered on the download page.
public struct AppUpdateRelease: Equatable {
    public let version: String
    public let build: Int?
    public let downloadURL: URL?
    public let pageURL: URL
    public let notes: String?
    public let releaseDate: String?
    public let sha256: String?
    public let githubURL: URL?

    public init(
        version: String,
        build: Int?,
        downloadURL: URL?,
        pageURL: URL,
        notes: String?,
        releaseDate: String? = nil,
        sha256: String? = nil,
        githubURL: URL? = nil
    ) {
        self.version = version
        self.build = build
        self.downloadURL = downloadURL
        self.pageURL = pageURL
        self.notes = notes
        self.releaseDate = releaseDate
        self.sha256 = sha256
        self.githubURL = githubURL
    }

    /// What "跳过此版本" remembers. A rebuild of the same version under a new
    /// build number is a different release and prompts again.
    public var identifier: String {
        build.map { "\(version)+\($0)" } ?? version
    }

    public var appVersion: AppVersion? { AppVersion(version, build: build) }

    public var displayVersion: String {
        build.map { "\(version)（Build \($0)）" } ?? version
    }

    public var resolvedGitHubURL: URL {
        if let githubURL { return githubURL }
        return URL(string: "https://github.com/wanglipingep/notepadPlus/releases/tag/NotepadPlus-\(version)")
            ?? URL(string: "https://github.com/wanglipingep/notepadPlus/releases")!
    }

    /// Ordered download sources: always try `https://wanglp.cn:8081/notepadplus/download/`
    /// first, then automatically fall back to the GitHub Release DMG asset.
    public var downloadCandidates: [AppUpdateDownloadCandidate] {
        let dmgFilename = "NotepadPlus-\(version)-universal.dmg"
        let defaultOfficialBase = URL(string: "https://wanglp.cn:8081/notepadplus/download/")!
        let defaultOfficialDMG = defaultOfficialBase.appendingPathComponent(dmgFilename)
        let defaultGitHubDMG = URL(
            string: "https://github.com/wanglipingep/notepadPlus/releases/download/NotepadPlus-\(version)/\(dmgFilename)"
        )

        var candidates: [AppUpdateDownloadCandidate] = []
        func appendUnique(_ source: AppUpdateDownloadCandidate.Source, _ url: URL?) {
            guard let url, !candidates.contains(where: { $0.url == url }) else { return }
            candidates.append(AppUpdateDownloadCandidate(source: source, url: url))
        }

        // 1. Primary: always prefer wanglp.cn:8081/notepadplus/download/
        if let downloadURL, downloadURL.host?.lowercased() == "wanglp.cn" {
            appendUnique(.official, downloadURL)
        } else {
            appendUnique(.official, defaultOfficialDMG)
        }

        // 2. Fallback: GitHub Releases DMG asset
        if let downloadURL, downloadURL.host?.lowercased() != "wanglp.cn" {
            appendUnique(.github, downloadURL)
        }
        appendUnique(.github, defaultGitHubDMG)

        return candidates
    }
}

public enum AppUpdateNoteSegment: Equatable {
    case text(String)
    case bold(String)
    case code(String)
}

public enum AppUpdateNoteItem: Equatable, Identifiable {
    case section(id: Int, title: String)
    case bullet(id: Int, title: String?, body: String)

    public var id: Int {
        switch self {
        case .section(let id, _), .bullet(let id, _, _): id
        }
    }
}

public enum AppUpdateCore {
    /// Reads `/notepadplus/latest.json`, written by `Distribution/package-dmg.sh`:
    ///
    ///     {"version": "2.9.8", "build": 29, "pageURL": "…/download/",
    ///      "downloadURL": "…/NotepadPlus-2.9.8-universal.dmg", "notes": "…"}
    ///
    /// Only `version` is required. Anything that is not such a JSON object —
    /// including the HTML page nginx serves for a missing file — yields nil so
    /// the caller can fall back to the download page.
    public static func parseManifest(_ data: Data, defaultPageURL: URL) -> AppUpdateRelease? {
        struct Manifest: Decodable {
            let version: String
            let build: Int?
            let releaseDate: String?
            let pageURL: String?
            let downloadURL: String?
            let sha256: String?
            let githubURL: String?
            let notes: String?
        }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              AppVersion(manifest.version) != nil
        else { return nil }
        let pageURL = manifest.pageURL.flatMap { URL(string: $0, relativeTo: defaultPageURL)?.absoluteURL } ?? defaultPageURL
        let notes = manifest.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        let releaseDate = manifest.releaseDate?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sha256 = manifest.sha256?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let validSHA256 = sha256.flatMap { $0.count == 64 && $0.allSatisfy(\.isHexDigit) ? $0 : nil }
        return AppUpdateRelease(
            version: manifest.version.trimmingCharacters(in: .whitespaces),
            build: manifest.build,
            downloadURL: manifest.downloadURL.flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteURL },
            pageURL: pageURL,
            notes: notes?.isEmpty == false ? notes : nil,
            releaseDate: releaseDate?.isEmpty == false ? releaseDate : nil,
            sha256: validSHA256,
            githubURL: manifest.githubURL.flatMap { URL(string: $0) }
        )
    }

    /// Parses GitHub Releases API `/releases/latest` JSON as a resilient fallback
    /// when `wanglp.cn` is unreachable or behind a local firewall.
    public static func parseGitHubRelease(_ data: Data, defaultPageURL: URL) -> AppUpdateRelease? {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        struct GHRelease: Decodable {
            let tag_name: String
            let name: String?
            let html_url: String?
            let published_at: String?
            let body: String?
            let assets: [Asset]?
        }
        guard let gh = try? JSONDecoder().decode(GHRelease.self, from: data) else { return nil }
        guard let versionMatch = matches(of: #"(\d+(?:\.\d+)+)"#, in: gh.tag_name).first,
              versionMatch.count >= 2,
              AppVersion(versionMatch[1]) != nil
        else { return nil }
        let version = versionMatch[1]

        let combinedMeta = [gh.name ?? "", gh.body ?? ""].joined(separator: "\n")
        let build = matches(of: #"Build\s*(\d+)"#, in: combinedMeta)
            .first.flatMap { $0.count == 2 ? Int($0[1]) : nil }

        let sha256 = matches(of: #"SHA-?256[：:\s`]*([0-9a-fA-F]{64})"#, in: gh.body ?? "")
            .first.flatMap { $0.count == 2 ? $0[1].lowercased() : nil }

        let releaseDate: String? = gh.published_at.flatMap { raw in
            let prefix = String(raw.prefix(10))
            return prefix.count == 10 ? prefix : nil
        }

        let dmgAsset = gh.assets?.first(where: { $0.name.lowercased().hasSuffix("-universal.dmg") })
            ?? gh.assets?.first(where: { $0.name.lowercased().hasSuffix(".dmg") })
        let downloadURL = dmgAsset.flatMap { URL(string: $0.browser_download_url) }
        let githubURL = gh.html_url.flatMap { URL(string: $0) }
        let trimmedBody = gh.body?.trimmingCharacters(in: .whitespacesAndNewlines)

        return AppUpdateRelease(
            version: version,
            build: build,
            downloadURL: downloadURL,
            pageURL: githubURL ?? defaultPageURL,
            notes: trimmedBody?.isEmpty == false ? trimmedBody : nil,
            releaseDate: releaseDate,
            sha256: sha256,
            githubURL: githubURL
        )
    }

    /// Parses newline-separated changelog notes (either `latest.json` plain bullets
    /// or GitHub Release Markdown) into structured sections and bullet items.
    public static func parseReleaseNoteItems(from notes: String) -> [AppUpdateNoteItem] {
        var items: [AppUpdateNoteItem] = []
        var nextID = 0
        for rawLine in notes.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("## ") { continue }
            if trimmed.hasPrefix("### ") {
                let heading = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                if heading.contains("安装包校验") || heading.contains("发布记录") {
                    break
                }
                if !heading.isEmpty {
                    items.append(.section(id: nextID, title: heading))
                    nextID += 1
                }
                continue
            }
            let content: String
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                content = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            } else {
                content = trimmed
            }
            guard !content.isEmpty else { continue }
            // Split leading `**Title**：body` or `**Title**: body` into a headline + detail.
            if content.hasPrefix("**"),
               let closeRange = content.range(of: "**", range: content.index(content.startIndex, offsetBy: 2)..<content.endIndex) {
                let title = String(content[content.index(content.startIndex, offsetBy: 2)..<closeRange.lowerBound])
                    .trimmingCharacters(in: .whitespaces)
                var remainder = String(content[closeRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                if remainder.hasPrefix("：") || remainder.hasPrefix(":") {
                    remainder = String(remainder.dropFirst()).trimmingCharacters(in: .whitespaces)
                    if !title.isEmpty && !remainder.isEmpty {
                        items.append(.bullet(id: nextID, title: title, body: remainder))
                        nextID += 1
                        continue
                    }
                }
            }
            items.append(.bullet(id: nextID, title: nil, body: content))
            nextID += 1
        }
        return items
    }

    /// Splits inline Markdown `**bold**` and `` `code` `` spans for rich badge rendering.
    public static func parseInlineSegments(_ text: String) -> [AppUpdateNoteSegment] {
        var result: [AppUpdateNoteSegment] = []
        var buffer = ""
        var index = text.startIndex
        let end = text.endIndex

        func flushBuffer() {
            if !buffer.isEmpty {
                result.append(.text(buffer))
                buffer = ""
            }
        }

        while index < end {
            if text[index] == "`" {
                let next = text.index(after: index)
                if next < end, let close = text[next..<end].firstIndex(of: "`") {
                    let codeText = String(text[next..<close])
                    if !codeText.isEmpty {
                        flushBuffer()
                        result.append(.code(codeText))
                        index = text.index(after: close)
                        continue
                    }
                }
            } else if text[index] == "*" {
                let next = text.index(after: index)
                if next < end, text[next] == "*" {
                    let bodyStart = text.index(after: next)
                    if bodyStart < end, let close = text.range(of: "**", range: bodyStart..<end) {
                        let boldText = String(text[bodyStart..<close.lowerBound])
                        if !boldText.isEmpty {
                            flushBuffer()
                            result.append(.bold(boldText))
                            index = close.upperBound
                            continue
                        }
                    }
                }
            }
            buffer.append(text[index])
            index = text.index(after: index)
        }
        flushBuffer()
        return result
    }

    /// Reads the download page (`/notepadplus/download/`). The DMG link
    /// (`NotepadPlus-<version>-universal.dmg`) is the source of truth for the
    /// version; `<version>（Build N）` supplies the build and the paragraph
    /// containing “当前分发版本” the release notes.
    public static func parseDownloadPage(_ html: String, pageURL: URL) -> AppUpdateRelease? {
        let dmgPattern = #"href\s*=\s*["']([^"']*NotepadPlus-(\d+(?:\.\d+)*)-universal\.dmg)["']"#
        let candidates: [(href: String, version: String)] = matches(of: dmgPattern, in: html).compactMap { groups in
            guard groups.count == 3 else { return nil }
            return (groups[1], groups[2])
        }
        guard let newest = candidates.max(by: { (AppVersion($0.version) ?? AppVersion("0")!) < (AppVersion($1.version) ?? AppVersion("0")!) })
        else { return nil }

        let escapedVersion = NSRegularExpression.escapedPattern(for: newest.version)
        let build = matches(of: escapedVersion + #"\s*[（(]\s*Build\s*(\d+)"#, in: html)
            .first.flatMap { $0.count == 2 ? Int($0[1]) : nil }

        let notes = matches(of: #"<p[^>]*>((?:(?!</p>)[\s\S])*当前分发版本(?:(?!</p>)[\s\S])*)</p>"#, in: html)
            .first.flatMap { $0.count == 2 ? plainText(fromHTML: $0[1]) : nil }

        return AppUpdateRelease(
            version: newest.version,
            build: build,
            downloadURL: URL(string: newest.href, relativeTo: pageURL)?.absoluteURL,
            pageURL: pageURL,
            notes: notes?.isEmpty == false ? notes : nil
        )
    }

    /// Prompt only for a release newer than the running app that the user has
    /// not chosen to skip. An older page (a local build ahead of the site)
    /// never asks to "update" backwards.
    public static func shouldPrompt(
        for release: AppUpdateRelease,
        currentVersion: String,
        currentBuild: Int?,
        skippedIdentifier: String?
    ) -> Bool {
        guard release.identifier != skippedIdentifier,
              let offered = release.appVersion,
              let current = AppVersion(currentVersion, build: currentBuild)
        else { return false }
        return current < offered
    }

    private static func matches(of pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            (0..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
        }
    }

    private static func plainText(fromHTML html: String) -> String {
        var text = html.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        for (entity, character) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
