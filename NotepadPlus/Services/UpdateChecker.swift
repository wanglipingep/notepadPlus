import Combine
import CryptoKit
import Foundation
import UIKit
#if targetEnvironment(macCatalyst)
import Darwin
#endif

/// Checks for newer NotepadPlus releases (`wanglp.cn` primary, GitHub Releases
/// fallback), drives the top-bar update pill & update modal, and downloads +
/// verifies the Universal DMG with streaming SHA-256 checking.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let manifestURL = URL(string: "https://wanglp.cn:8081/notepadplus/latest.json")!
    static let downloadPageURL = URL(string: "https://wanglp.cn:8081/notepadplus/download/")!
    static let githubLatestAPIURL = URL(string: "https://api.github.com/repos/wanglipingep/notepadPlus/releases/latest")!
    static let githubReleasesURL = URL(string: "https://github.com/wanglipingep/notepadPlus/releases")!
    /// Same key as `EditorPreferences.autoCheckUpdates`.
    static let automaticChecksKey = "app.autoCheckUpdates"

    enum CheckState: Equatable {
        case idle
        case checking
        case available(AppUpdateRelease)
        case upToDate(current: String)
        case failed(String)
    }

    enum DownloadState: Equatable {
        case idle
        case downloading(
            source: AppUpdateDownloadCandidate.Source,
            progress: Double,
            receivedBytes: Int64,
            totalBytes: Int64,
            fallbackNotice: String?
        )
        case verifying(source: AppUpdateDownloadCandidate.Source)
        case readyToInstall(dmgURL: URL, source: AppUpdateDownloadCandidate.Source)
        case failed(String)

        var isActive: Bool {
            switch self {
            case .downloading, .verifying: true
            default: false
            }
        }
    }

    @Published var isPanelPresented = false
    /// Kept visible as the top-bar `(↑) vX.Y.Z` pill until skipped or updated.
    @Published private(set) var availableRelease: AppUpdateRelease?
    @Published private(set) var checkState: CheckState = .idle
    @Published private(set) var downloadState: DownloadState = .idle
    @Published private(set) var isChecking = false

    private let skippedKey = "notepad-plus.update.skipped-release.v1"
    private let nextCheckKey = "notepad-plus.update.next-check.v1"
    private let lastPromptKey = "notepad-plus.update.last-prompt.v1"
    private let launchDelay: TimeInterval = 8
    private let defaults: UserDefaults
    private var activitySubscription: AnyCancellable?
    private var activeDownloadCoordinator: UpdateDownloadCoordinator?

    /// Short timeouts and no waiting for connectivity: an offline Mac fails
    /// fast and quietly instead of holding a request open.
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var currentBuild: Int? {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init)
    }

    var currentDisplayVersion: String {
        currentBuild.map { "\(currentVersion)（Build \($0)）" } ?? currentVersion
    }

    private var automaticChecksEnabled: Bool {
        defaults.object(forKey: Self.automaticChecksKey) as? Bool ?? true
    }

    func startAutomaticChecks() {
        guard activitySubscription == nil else { return }
        activitySubscription = AppActivity.shared.$isActive
            .removeDuplicates()
            .filter { $0 }
            // Give launch, session restore and other first-run alerts room.
            .delay(for: .seconds(launchDelay), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, AppActivity.shared.isActive else { return }
                self.checkIfDue()
            }
    }

    func checkNow(showPanel: Bool = true) {
        if showPanel {
            isPanelPresented = true
        }
        Task { await check(userInitiated: true) }
    }

    func presentAvailableUpdate() {
        if let release = availableRelease {
            checkState = .available(release)
        }
        isPanelPresented = true
    }

    func dismissPanel() {
        isPanelPresented = false
    }

    func skip(_ release: AppUpdateRelease) {
        cancelDownload()
        defaults.set(release.identifier, forKey: skippedKey)
        availableRelease = nil
        checkState = .idle
        downloadState = .idle
        isPanelPresented = false
    }

    func openDownloadPage(for release: AppUpdateRelease) {
        UIApplication.shared.open(release.pageURL)
    }

    func openGitHub(for release: AppUpdateRelease?) {
        let target = release?.resolvedGitHubURL ?? Self.githubReleasesURL
        UIApplication.shared.open(target)
    }

    func downloadAndInstall(_ release: AppUpdateRelease) {
        guard !downloadState.isActive else { return }
        let candidates = release.downloadCandidates
        guard !candidates.isEmpty else {
            openDownloadPage(for: release)
            return
        }
        startDownload(
            release: release,
            candidates: candidates,
            candidateIndex: 0,
            fallbackNotice: nil,
            previousFailure: nil
        )
    }

    private func startDownload(
        release: AppUpdateRelease,
        candidates: [AppUpdateDownloadCandidate],
        candidateIndex: Int,
        fallbackNotice: String?,
        previousFailure: String?
    ) {
        guard candidates.indices.contains(candidateIndex) else {
            downloadState = .failed(previousFailure ?? "更新包下载失败，请重试或前往 GitHub 手动下载。")
            return
        }
        let candidate = candidates[candidateIndex]
        downloadState = .downloading(
            source: candidate.source,
            progress: 0,
            receivedBytes: 0,
            totalBytes: 0,
            fallbackNotice: fallbackNotice
        )

        let coordinator = UpdateDownloadCoordinator(
            url: candidate.url,
            userAgent: "NotepadPlus/\(currentVersion)",
            onProgress: { [weak self] received, total in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let ratio = total > 0 ? min(1, max(0, Double(received) / Double(total))) : 0
                    self.downloadState = .downloading(
                        source: candidate.source,
                        progress: ratio,
                        receivedBytes: received,
                        totalBytes: total,
                        fallbackNotice: fallbackNotice
                    )
                }
            },
            onFinished: { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.activeDownloadCoordinator = nil
                    switch result {
                    case .success(let tempFileURL):
                        await self.verifyAndStageDownloadedDMG(
                            at: tempFileURL,
                            release: release,
                            candidates: candidates,
                            candidateIndex: candidateIndex,
                            previousFailure: previousFailure
                        )
                    case .failure(let error):
                        if (error as NSError).code == NSURLErrorCancelled {
                            self.downloadState = .idle
                        } else {
                            let reason = "\(candidate.source.rawValue)下载失败（\(error.localizedDescription)）"
                            self.fallbackOrFail(
                                release: release,
                                candidates: candidates,
                                failedIndex: candidateIndex,
                                reason: reason,
                                previousFailure: previousFailure
                            )
                        }
                    }
                }
            }
        )
        activeDownloadCoordinator = coordinator
        coordinator.start()
    }

    private func fallbackOrFail(
        release: AppUpdateRelease,
        candidates: [AppUpdateDownloadCandidate],
        failedIndex: Int,
        reason: String,
        previousFailure: String?
    ) {
        let nextIndex = failedIndex + 1
        if candidates.indices.contains(nextIndex) {
            let nextSource = candidates[nextIndex].source
            startDownload(
                release: release,
                candidates: candidates,
                candidateIndex: nextIndex,
                fallbackNotice: "\(reason)，已自动切换至 \(nextSource.rawValue)…",
                previousFailure: reason
            )
        } else {
            let combined = previousFailure.map { "\($0)；\(reason)" } ?? reason
            downloadState = .failed("\(combined)。请点击重试，或通过右侧 GitHub 按钮手动下载。")
        }
    }

    func cancelDownload() {
        activeDownloadCoordinator?.cancel()
        activeDownloadCoordinator = nil
        if downloadState.isActive {
            downloadState = .idle
        }
    }

    func openLocalDMG(_ url: URL) {
        #if targetEnvironment(macCatalyst)
        if !CatalystWorkspaceOpener.open(url) {
            UIApplication.shared.open(url)
        }
        #else
        UIApplication.shared.open(url)
        #endif
    }

    // MARK: - Check Flow

    private func checkIfDue() {
        let now = Date()
        guard automaticChecksEnabled, !isChecking,
              AppUpdateTiming.isCheckDue(nextCheck: defaults.object(forKey: nextCheckKey) as? Date, now: now)
        else { return }
        Task { await check(userInitiated: false) }
    }

    private func check(userInitiated: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        if userInitiated {
            checkState = .checking
            if case .failed = downloadState { downloadState = .idle }
        }
        defer { isChecking = false }

        guard let release = await fetchLatestRelease() else {
            if !userInitiated {
                defaults.set(AppUpdateTiming.nextCheck(after: Date(), succeeded: false), forKey: nextCheckKey)
            } else {
                checkState = .failed("无法连接到更新服务器（wanglp.cn / GitHub），请检查网络后重试。")
            }
            return
        }
        defaults.set(AppUpdateTiming.nextCheck(after: Date(), succeeded: true), forKey: nextCheckKey)

        // A manual check still offers a release the user skipped earlier.
        let skipped = userInitiated ? nil : defaults.string(forKey: skippedKey)
        if AppUpdateCore.shouldPrompt(
            for: release,
            currentVersion: currentVersion,
            currentBuild: currentBuild,
            skippedIdentifier: skipped
        ) {
            availableRelease = release
            checkState = .available(release)
            let now = Date()
            if userInitiated || AppUpdateTiming.mayPromptAutomatically(
                lastPrompt: defaults.object(forKey: lastPromptKey) as? Date,
                now: now
            ) {
                defaults.set(now, forKey: lastPromptKey)
                isPanelPresented = true
            }
        } else {
            availableRelease = nil
            if userInitiated {
                checkState = .upToDate(current: currentDisplayVersion)
            }
        }
    }

    private func fetchLatestRelease() async -> AppUpdateRelease? {
        if let data = await fetch(Self.manifestURL),
           let release = AppUpdateCore.parseManifest(data, defaultPageURL: Self.downloadPageURL) {
            return release
        }
        if let data = await fetch(Self.githubLatestAPIURL, accept: "application/vnd.github+json"),
           let release = AppUpdateCore.parseGitHubRelease(data, defaultPageURL: Self.downloadPageURL) {
            return release
        }
        guard let data = await fetch(Self.downloadPageURL),
              let html = String(data: data, encoding: .utf8)
        else { return nil }
        return AppUpdateCore.parseDownloadPage(html, pageURL: Self.downloadPageURL)
    }

    private func fetch(_ url: URL, accept: String? = nil) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue("NotepadPlus/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        if let accept {
            request.setValue(accept, forHTTPHeaderField: "Accept")
        }
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode)
        else { return nil }
        return data
    }

    // MARK: - Verification & Staging

    private func verifyAndStageDownloadedDMG(
        at tempURL: URL,
        release: AppUpdateRelease,
        candidates: [AppUpdateDownloadCandidate],
        candidateIndex: Int,
        previousFailure: String?
    ) async {
        let candidate = candidates[candidateIndex]
        downloadState = .verifying(source: candidate.source)
        let expectedSHA256 = release.sha256
        let filename = "NotepadPlus-\(release.version)-universal.dmg"

        let outcome: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
            Result {
                let fm = FileManager.default
                defer { try? fm.removeItem(at: tempURL) }

                let attrs = try fm.attributesOfItem(atPath: tempURL.path)
                let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                guard fileSize >= 100_000 else {
                    throw NSError(
                        domain: "NotepadPlus.Update",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "下载的安装包内容异常（文件过小）"]
                    )
                }

                if let expected = expectedSHA256, !expected.isEmpty {
                    let actual = try Self.computeSHA256(of: tempURL)
                    guard actual == expected.lowercased() else {
                        throw NSError(
                            domain: "NotepadPlus.Update",
                            code: 2,
                            userInfo: [NSLocalizedDescriptionKey: "安装包 SHA-256 校验失败"]
                        )
                    }
                }

                let targetDir = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? fm.temporaryDirectory
                try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
                let destination = targetDir.appendingPathComponent(filename)
                if fm.fileExists(atPath: destination.path) {
                    try? fm.removeItem(at: destination)
                }
                do {
                    try fm.moveItem(at: tempURL, to: destination)
                    return destination
                } catch {
                    let fallback = fm.temporaryDirectory.appendingPathComponent(filename)
                    if fm.fileExists(atPath: fallback.path) { try? fm.removeItem(at: fallback) }
                    try fm.copyItem(at: tempURL, to: fallback)
                    return fallback
                }
            }
        }.value

        switch outcome {
        case .success(let stagedURL):
            downloadState = .readyToInstall(dmgURL: stagedURL, source: candidate.source)
            openLocalDMG(stagedURL)
        case .failure(let error):
            let reason = "\(candidate.source.rawValue)\(error.localizedDescription)"
            fallbackOrFail(
                release: release,
                candidates: candidates,
                failedIndex: candidateIndex,
                reason: reason,
                previousFailure: previousFailure
            )
        }
    }

    private nonisolated static func computeSHA256(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = (try? handle.read(upToCount: 256 * 1024)) ?? nil
            guard let chunk, !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Streaming Download Delegate

private final class UpdateDownloadCoordinator: NSObject, URLSessionDownloadDelegate {
    private let url: URL
    private let userAgent: String
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let onFinished: @Sendable (Result<URL, Error>) -> Void
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var completed = false

    init(
        url: URL,
        userAgent: String,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void,
        onFinished: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.url = url
        self.userAgent = userAgent
        self.onProgress = onProgress
        self.onFinished = onFinished
    }

    func start() {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: request)
        self.task = task
        task.resume()
    }

    func cancel() {
        task?.cancel()
        session?.invalidateAndCancel()
        session = nil
        task = nil
    }

    private func deliver(_ result: Result<URL, Error>) {
        guard !completed else { return }
        completed = true
        session?.finishTasksAndInvalidate()
        session = nil
        task = nil
        onFinished(result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200..<300).contains(http.statusCode) {
            deliver(.failure(NSError(
                domain: "NotepadPlus.Update",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "服务器返回 HTTP \(http.statusCode)"]
            )))
            return
        }
        // Move out of URLSession's ephemeral location before this delegate returns.
        let copied = FileManager.default.temporaryDirectory
            .appendingPathComponent("notepadplus-dl-\(UUID().uuidString).dmg")
        do {
            try FileManager.default.moveItem(at: location, to: copied)
            deliver(.success(copied))
        } catch {
            deliver(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            deliver(.failure(error))
        }
    }
}

#if targetEnvironment(macCatalyst)
/// Opens a local `.dmg` file directly via AppKit's `NSWorkspace.openURL:` so
/// macOS mounts the disk image in Finder immediately.
private enum CatalystWorkspaceOpener {
    private static let appKitHandle: UnsafeMutableRawPointer? = {
        dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_NOW)
    }()

    static func open(_ url: URL) -> Bool {
        guard appKitHandle != nil,
              let workspaceClass = NSClassFromString("NSWorkspace") as? NSObject.Type
        else { return false }
        let sharedSel = NSSelectorFromString("sharedWorkspace")
        guard workspaceClass.responds(to: sharedSel),
              let shared = workspaceClass.perform(sharedSel)?.takeUnretainedValue()
        else { return false }
        let openSel = NSSelectorFromString("openURL:")
        guard let method = class_getInstanceMethod(object_getClass(shared), openSel) else { return false }
        typealias OpenIMP = @convention(c) (AnyObject, Selector, NSURL) -> Bool
        let fn = unsafeBitCast(method_getImplementation(method), to: OpenIMP.self)
        return fn(shared, openSel, url as NSURL)
    }
}
#endif
