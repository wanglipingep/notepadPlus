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

/// The release currently offered on the download page.
public struct AppUpdateRelease: Equatable {
    public let version: String
    public let build: Int?
    public let downloadURL: URL?
    public let pageURL: URL
    public let notes: String?

    public init(version: String, build: Int?, downloadURL: URL?, pageURL: URL, notes: String?) {
        self.version = version
        self.build = build
        self.downloadURL = downloadURL
        self.pageURL = pageURL
        self.notes = notes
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
            let pageURL: String?
            let downloadURL: String?
            let notes: String?
        }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              AppVersion(manifest.version) != nil
        else { return nil }
        let pageURL = manifest.pageURL.flatMap { URL(string: $0, relativeTo: defaultPageURL)?.absoluteURL } ?? defaultPageURL
        let notes = manifest.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppUpdateRelease(
            version: manifest.version.trimmingCharacters(in: .whitespaces),
            build: manifest.build,
            downloadURL: manifest.downloadURL.flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteURL },
            pageURL: pageURL,
            notes: notes?.isEmpty == false ? notes : nil
        )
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
