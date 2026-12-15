import XCTest
@testable import NotepadPlusCore

final class AppUpdateTests: XCTestCase {
    private let pageURL = URL(string: "https://wanglp.cn:8081/notepadplus/download/")!

    private let downloadPage = """
    <section class="page-hero">
      <div class="eyebrow"><i></i> 下载</div>
      <h1>安装 NotepadPlus</h1>
      <p>当前分发版本：2.9.8（Build 29，universal DMG）。需要 macOS 14+。本版优化耗电：后台 CPU 由约 25% 降至 0%。</p>
      <div class="hero-actions">
        <a class="btn btn-primary" href="/notepadplus/download/NotepadPlus-2.9.8-universal.dmg">下载 2.9.8 DMG</a>
        <a class="btn btn-ghost" href="/notepadplus/changelog/">更新日志</a>
      </div>
    </section>
    <p>下载并打开 <code>NotepadPlus-2.9.8-universal.dmg</code>。</p>
    """

    func testParsesVersionBuildLinkAndNotes() throws {
        let release = try XCTUnwrap(AppUpdateCore.parseDownloadPage(downloadPage, pageURL: pageURL))
        XCTAssertEqual(release.version, "2.9.8")
        XCTAssertEqual(release.build, 29)
        XCTAssertEqual(
            release.downloadURL?.absoluteString,
            "https://wanglp.cn:8081/notepadplus/download/NotepadPlus-2.9.8-universal.dmg"
        )
        XCTAssertEqual(release.identifier, "2.9.8+29")
        XCTAssertEqual(release.notes?.hasPrefix("当前分发版本：2.9.8（Build 29"), true)
    }

    func testPicksNewestDMGWhenSeveralAreLinked() throws {
        let html = """
        <a href="NotepadPlus-2.9.10-universal.dmg">新</a>
        <a href="https://example.com/old/NotepadPlus-2.9.8-universal.dmg">旧</a>
        """
        let release = try XCTUnwrap(AppUpdateCore.parseDownloadPage(html, pageURL: pageURL))
        XCTAssertEqual(release.version, "2.9.10")
        XCTAssertNil(release.build)
        XCTAssertNil(release.notes)
        XCTAssertEqual(release.downloadURL?.absoluteString, pageURL.absoluteString + "NotepadPlus-2.9.10-universal.dmg")
    }

    func testPageWithoutDMGLinkYieldsNothing() {
        XCTAssertNil(AppUpdateCore.parseDownloadPage("<html><body>维护中</body></html>", pageURL: pageURL))
    }

    func testVersionOrderingIsNumeric() throws {
        XCTAssertLessThan(try XCTUnwrap(AppVersion("2.9.8")), try XCTUnwrap(AppVersion("2.10.0")))
        XCTAssertEqual(AppVersion("2.9.8"), AppVersion("2.9.8.0"))
        XCTAssertLessThan(try XCTUnwrap(AppVersion("2.9.8", build: 29)), try XCTUnwrap(AppVersion("2.9.8", build: 30)))
        XCTAssertEqual(AppVersion("2.9.8", build: 29), AppVersion("2.9.8"))
        XCTAssertNil(AppVersion("2.9.x"))
        XCTAssertNil(AppVersion(""))
    }

    func testPromptsOnlyForNewerUnskippedRelease() {
        let release = AppUpdateRelease(version: "2.9.9", build: 30, downloadURL: nil, pageURL: pageURL, notes: nil)
        XCTAssertTrue(AppUpdateCore.shouldPrompt(for: release, currentVersion: "2.9.8", currentBuild: 29, skippedIdentifier: nil))
        XCTAssertFalse(AppUpdateCore.shouldPrompt(for: release, currentVersion: "2.9.8", currentBuild: 29, skippedIdentifier: "2.9.9+30"))
        XCTAssertFalse(AppUpdateCore.shouldPrompt(for: release, currentVersion: "2.9.9", currentBuild: 30, skippedIdentifier: nil))
        XCTAssertFalse(AppUpdateCore.shouldPrompt(for: release, currentVersion: "3.0", currentBuild: 1, skippedIdentifier: nil))
    }

    func testParsesManifest() throws {
        let json = """
        {"version": "2.9.9", "build": 30, "releaseDate": "2026-12-05",
         "pageURL": "https://wanglp.cn:8081/notepadplus/download/",
         "downloadURL": "NotepadPlus-2.9.9-universal.dmg",
         "sha256": "abc", "notes": "  新增版本更新提醒。  "}
        """
        let release = try XCTUnwrap(AppUpdateCore.parseManifest(Data(json.utf8), defaultPageURL: pageURL))
        XCTAssertEqual(release.identifier, "2.9.9+30")
        XCTAssertEqual(release.downloadURL?.absoluteString, pageURL.absoluteString + "NotepadPlus-2.9.9-universal.dmg")
        XCTAssertEqual(release.notes, "新增版本更新提醒。")
    }

    func testManifestNeedsOnlyAVersion() throws {
        let release = try XCTUnwrap(AppUpdateCore.parseManifest(Data(#"{"version":"3.0"}"#.utf8), defaultPageURL: pageURL))
        XCTAssertEqual(release.version, "3.0")
        XCTAssertNil(release.build)
        XCTAssertEqual(release.pageURL, pageURL)
    }

    func testHTMLFallbackPageIsNotAManifest() {
        // nginx answers a missing latest.json with the site's HTML page.
        XCTAssertNil(AppUpdateCore.parseManifest(Data(downloadPage.utf8), defaultPageURL: pageURL))
        XCTAssertNil(AppUpdateCore.parseManifest(Data(#"{"version":"latest"}"#.utf8), defaultPageURL: pageURL))
        XCTAssertNil(AppUpdateCore.parseManifest(Data(), defaultPageURL: pageURL))
    }

    func testAutomaticRemindersAreAtLeastADayApart() {
        let prompted = Date(timeIntervalSinceReferenceDate: 800_000_000)
        XCTAssertTrue(AppUpdateTiming.mayPromptAutomatically(lastPrompt: nil, now: prompted))
        XCTAssertFalse(AppUpdateTiming.mayPromptAutomatically(lastPrompt: prompted, now: prompted.addingTimeInterval(23 * 3600)))
        XCTAssertTrue(AppUpdateTiming.mayPromptAutomatically(lastPrompt: prompted, now: prompted.addingTimeInterval(24 * 3600)))
        // Clock skew: slightly in the future still waits, wildly in the future does not block forever.
        XCTAssertFalse(AppUpdateTiming.mayPromptAutomatically(lastPrompt: prompted.addingTimeInterval(3600), now: prompted))
        XCTAssertTrue(AppUpdateTiming.mayPromptAutomatically(lastPrompt: prompted.addingTimeInterval(400 * 24 * 3600), now: prompted))
    }

    func testFailedChecksRetryQuietlyLaterThanSuccessfulOnes() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        XCTAssertTrue(AppUpdateTiming.isCheckDue(nextCheck: nil, now: now))
        let afterSuccess = AppUpdateTiming.nextCheck(after: now, succeeded: true)
        let afterFailure = AppUpdateTiming.nextCheck(after: now, succeeded: false)
        XCTAssertEqual(afterSuccess.timeIntervalSince(now), 24 * 3600)
        XCTAssertEqual(afterFailure.timeIntervalSince(now), 6 * 3600)
        XCTAssertFalse(AppUpdateTiming.isCheckDue(nextCheck: afterFailure, now: now.addingTimeInterval(3600)))
        XCTAssertTrue(AppUpdateTiming.isCheckDue(nextCheck: afterFailure, now: afterFailure))
    }

    func testSkippingOneReleaseDoesNotHideTheNext() {
        let skipped = "2.9.9+30"
        let next = AppUpdateRelease(version: "2.9.10", build: 31, downloadURL: nil, pageURL: pageURL, notes: nil)
        let rebuild = AppUpdateRelease(version: "2.9.9", build: 31, downloadURL: nil, pageURL: pageURL, notes: nil)
        XCTAssertTrue(AppUpdateCore.shouldPrompt(for: next, currentVersion: "2.9.8", currentBuild: 29, skippedIdentifier: skipped))
        XCTAssertTrue(AppUpdateCore.shouldPrompt(for: rebuild, currentVersion: "2.9.8", currentBuild: 29, skippedIdentifier: skipped))
    }

    func testParsesManifestMetadataDateAndSHA256() throws {
        let validHash = String(repeating: "a1", count: 32)
        let json = """
        {"version": "2.9.14", "build": 35, "releaseDate": "2026-12-15",
         "pageURL": "https://wanglp.cn:8081/notepadplus/download/",
         "downloadURL": "NotepadPlus-2.9.14-universal.dmg",
         "sha256": "\(validHash)",
         "notes": "新增 **更新弹窗**：支持 `SHA-256` 校验。"}
        """
        let release = try XCTUnwrap(AppUpdateCore.parseManifest(Data(json.utf8), defaultPageURL: pageURL))
        XCTAssertEqual(release.releaseDate, "2026-12-15")
        XCTAssertEqual(release.sha256, validHash)
        XCTAssertEqual(
            release.resolvedGitHubURL.absoluteString,
            "https://github.com/wanglipingep/notepadPlus/releases/tag/NotepadPlus-2.9.14"
        )
    }

    func testParsesGitHubReleaseFallback() throws {
        let validHash = String(repeating: "ef", count: 32)
        let json = """
        {
          "tag_name": "NotepadPlus-2.9.14",
          "name": "NotepadPlus 2.9.14 (Build 35)",
          "html_url": "https://github.com/wanglipingep/notepadPlus/releases/tag/NotepadPlus-2.9.14",
          "published_at": "2026-12-15T13:40:00Z",
          "body": "### 新特性\\n- **自动更新卡片**：支持进度条与 `SHA-256` 校验。\\n\\n### 安装包校验\\n- SHA-256：`\(validHash)`",
          "assets": [
            {"name": "latest.json", "browser_download_url": "https://example.com/latest.json"},
            {"name": "NotepadPlus-2.9.14-universal.dmg", "browser_download_url": "https://example.com/NotepadPlus-2.9.14-universal.dmg"}
          ]
        }
        """
        let release = try XCTUnwrap(AppUpdateCore.parseGitHubRelease(Data(json.utf8), defaultPageURL: pageURL))
        XCTAssertEqual(release.version, "2.9.14")
        XCTAssertEqual(release.build, 35)
        XCTAssertEqual(release.releaseDate, "2026-12-15")
        XCTAssertEqual(release.sha256, validHash)
        XCTAssertEqual(release.downloadURL?.absoluteString, "https://example.com/NotepadPlus-2.9.14-universal.dmg")
        XCTAssertEqual(release.githubURL?.absoluteString, "https://github.com/wanglipingep/notepadPlus/releases/tag/NotepadPlus-2.9.14")
    }

    func testParsesReleaseNoteItemsAndInlineCodeSegments() {
        let notes = """
        ### 核心优化
        - **任务日志守护**：通过 `task_log_guard` 与 `am log-guard` 监控日志。
        - 修复 `UITextView` 滚动回跳问题。
        ### 安装包校验
        - SHA-256: abcdef
        """
        let items = AppUpdateCore.parseReleaseNoteItems(from: notes)
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[0], .section(id: 0, title: "核心优化"))
        XCTAssertEqual(items[1], .bullet(id: 1, title: "任务日志守护", body: "通过 `task_log_guard` 与 `am log-guard` 监控日志。"))
        XCTAssertEqual(items[2], .bullet(id: 2, title: nil, body: "修复 `UITextView` 滚动回跳问题。"))

        let segments = AppUpdateCore.parseInlineSegments("通过 `task_log_guard` 支持 **自动校验** 功能")
        XCTAssertEqual(segments, [
            .text("通过 "),
            .code("task_log_guard"),
            .text(" 支持 "),
            .bold("自动校验"),
            .text(" 功能")
        ])
    }

    func testDownloadCandidatesPreferOfficialWanglpThenFallbackToGitHub() {
        // Even when metadata came from GitHub Release API, official wanglp.cn/download/ is tried first.
        let fromGitHub = AppUpdateRelease(
            version: "2.9.13",
            build: 34,
            downloadURL: URL(string: "https://github.com/wanglipingep/notepadPlus/releases/download/NotepadPlus-2.9.13/NotepadPlus-2.9.13-universal.dmg"),
            pageURL: pageURL,
            notes: nil
        )
        let candidates = fromGitHub.downloadCandidates
        XCTAssertEqual(candidates.count, 2)
        XCTAssertEqual(candidates[0].source, .official)
        XCTAssertEqual(
            candidates[0].url.absoluteString,
            "https://wanglp.cn:8081/notepadplus/download/NotepadPlus-2.9.13-universal.dmg"
        )
        XCTAssertEqual(candidates[1].source, .github)
        XCTAssertEqual(
            candidates[1].url.absoluteString,
            "https://github.com/wanglipingep/notepadPlus/releases/download/NotepadPlus-2.9.13/NotepadPlus-2.9.13-universal.dmg"
        )

        // When metadata came from wanglp.cn latest.json, official URL stays first and GitHub DMG is synthesized as fallback.
        let fromOfficial = AppUpdateRelease(
            version: "2.9.13",
            build: 34,
            downloadURL: URL(string: "https://wanglp.cn:8081/notepadplus/download/NotepadPlus-2.9.13-universal.dmg"),
            pageURL: pageURL,
            notes: nil
        )
        XCTAssertEqual(fromOfficial.downloadCandidates, candidates)
    }
}
