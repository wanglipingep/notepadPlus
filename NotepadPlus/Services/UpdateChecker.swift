import Combine
import Foundation
import UIKit

/// Looks for a newer NotepadPlus on wanglp.cn.
///
/// Reads `/notepadplus/latest.json` and falls back to parsing the download
/// page. Automatic checks piggyback on the app becoming frontmost (no timer,
/// nothing in the background), never delay launch, and stay silent when the
/// network or server is unavailable. Automatic reminders are at least
/// `AppUpdateTiming.minimumPromptInterval` apart.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let manifestURL = URL(string: "https://wanglp.cn:8081/notepadplus/latest.json")!
    static let downloadPageURL = URL(string: "https://wanglp.cn:8081/notepadplus/download/")!
    /// Same key as `EditorPreferences.autoCheckUpdates`.
    static let automaticChecksKey = "app.autoCheckUpdates"

    enum Prompt: Identifiable {
        case available(AppUpdateRelease)
        case upToDate(current: String)
        case unavailable

        var id: String {
            switch self {
            case .available(let release): "available-\(release.identifier)"
            case .upToDate: "up-to-date"
            case .unavailable: "unavailable"
            }
        }
    }

    @Published var prompt: Prompt?
    @Published private(set) var isChecking = false

    private let skippedKey = "notepad-plus.update.skipped-release.v1"
    private let nextCheckKey = "notepad-plus.update.next-check.v1"
    private let lastPromptKey = "notepad-plus.update.last-prompt.v1"
    private let launchDelay: TimeInterval = 8
    private let defaults: UserDefaults
    private var activitySubscription: AnyCancellable?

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

    func checkNow() {
        Task { await check(userInitiated: true) }
    }

    func skip(_ release: AppUpdateRelease) {
        defaults.set(release.identifier, forKey: skippedKey)
        prompt = nil
    }

    func openDownloadPage(for release: AppUpdateRelease) {
        UIApplication.shared.open(release.pageURL)
        prompt = nil
    }

    private func checkIfDue() {
        let now = Date()
        guard automaticChecksEnabled, !isChecking, prompt == nil,
              AppUpdateTiming.isCheckDue(nextCheck: defaults.object(forKey: nextCheckKey) as? Date, now: now),
              AppUpdateTiming.mayPromptAutomatically(lastPrompt: defaults.object(forKey: lastPromptKey) as? Date, now: now)
        else { return }
        Task { await check(userInitiated: false) }
    }

    private func check(userInitiated: Bool) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        guard let release = await fetchLatestRelease() else {
            if !userInitiated {
                defaults.set(AppUpdateTiming.nextCheck(after: Date(), succeeded: false), forKey: nextCheckKey)
            } else {
                prompt = .unavailable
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
            defaults.set(Date(), forKey: lastPromptKey)
            prompt = .available(release)
        } else if userInitiated {
            prompt = .upToDate(current: currentDisplayVersion)
        }
    }

    private var currentDisplayVersion: String {
        currentBuild.map { "\(currentVersion)（Build \($0)）" } ?? currentVersion
    }

    /// nil for any network, HTTP or format problem; callers treat that as
    /// "no information", never as an error the user has to deal with.
    private func fetchLatestRelease() async -> AppUpdateRelease? {
        if let data = await fetch(Self.manifestURL),
           let release = AppUpdateCore.parseManifest(data, defaultPageURL: Self.downloadPageURL) {
            return release
        }
        guard let data = await fetch(Self.downloadPageURL),
              let html = String(data: data, encoding: .utf8)
        else { return nil }
        return AppUpdateCore.parseDownloadPage(html, pageURL: Self.downloadPageURL)
    }

    private func fetch(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue("NotepadPlus/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode)
        else { return nil }
        return data
    }
}
