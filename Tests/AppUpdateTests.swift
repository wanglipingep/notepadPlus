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
}
