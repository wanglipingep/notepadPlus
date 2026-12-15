import SwiftUI
import UIKit

/// Compact coral-red update badge placed in the top command bar whenever a
/// newer NotepadPlus release is available (mirrors modern macOS update pills).
struct UpdateToolbarPill: View {
    @ObservedObject var updateChecker: UpdateChecker
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    private var accentColor: Color {
        colorScheme == .dark
            ? Color(red: 1.0, green: 0.43, blue: 0.47)
            : Color(red: 0.80, green: 0.16, blue: 0.22)
    }

    var body: some View {
        if let release = updateChecker.availableRelease {
            Button {
                updateChecker.presentAvailableUpdate()
            } label: {
                HStack(spacing: 5) {
                    switch updateChecker.downloadState {
                    case .downloading(_, let progress, _, _, _):
                        ProgressView()
                            .controlSize(.mini)
                            .tint(accentColor)
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    case .verifying:
                        ProgressView()
                            .controlSize(.mini)
                            .tint(accentColor)
                        Text("校验中")
                            .font(.system(size: 12, weight: .semibold))
                    case .readyToInstall:
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.green)
                        Text("v\(release.version)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.green)
                    default:
                        Image(systemName: "arrow.up.circle")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("v\(release.version)")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    }
                }
                .foregroundStyle(accentColor)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    Capsule(style: .continuous)
                        .fill(accentColor.opacity(isHovered ? (colorScheme == .dark ? 0.24 : 0.16) : (colorScheme == .dark ? 0.14 : 0.10)))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(accentColor.opacity(colorScheme == .dark ? 0.45 : 0.35), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .accessibilityLabel("发现新版本 v\(release.version)")
            .help("发现新版本 v\(release.version)，点击查看更新日志并下载")
        }
    }
}

/// Rich floating update dialog: version diff header (`vOld → vNew + date`),
/// inline error / download / SHA-256 verification banner, formatted release
/// notes card with code pills, and prominent primary action + GitHub link.
struct UpdateModalView: View {
    @ObservedObject var updateChecker: UpdateChecker
    @Environment(\.colorScheme) private var colorScheme

    private var activeRelease: AppUpdateRelease? {
        if case .available(let release) = updateChecker.checkState {
            return release
        }
        return updateChecker.availableRelease
    }

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.115, green: 0.122, blue: 0.145)
            : Color(uiColor: .systemBackground)
    }

    private var innerCardBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.085, green: 0.092, blue: 0.112)
            : Color(uiColor: .secondarySystemBackground)
    }

    private var coralColor: Color {
        colorScheme == .dark
            ? Color(red: 1.0, green: 0.44, blue: 0.48)
            : Color(red: 0.80, green: 0.16, blue: 0.22)
    }

    private var emeraldColor: Color {
        colorScheme == .dark
            ? Color(red: 0.26, green: 0.85, blue: 0.54)
            : Color(red: 0.10, green: 0.58, blue: 0.32)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(colorScheme == .dark ? 0.54 : 0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    updateChecker.dismissPanel()
                }

            VStack(alignment: .leading, spacing: 14) {
                headerRow
                statusBanner
                notesCard
                footerActions
            }
            .padding(20)
            .frame(width: 500)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.13 : 0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.55 : 0.22), radius: 28, y: 14)
            .onKeyPress(.escape) {
                updateChecker.dismissPanel()
                return .handled
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }

    // MARK: - Header

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            headerIcon

            VStack(alignment: .leading, spacing: 3) {
                Text(headerTitle)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.primary)

                headerSubtitle
            }

            Spacer(minLength: 8)

            Button {
                updateChecker.dismissPanel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭更新窗口")
        }
    }

    @ViewBuilder
    private var headerIcon: some View {
        let tint: Color = {
            switch updateChecker.checkState {
            case .checking: return .blue
            case .upToDate: return emeraldColor
            case .failed: return coralColor
            case .available, .idle:
                if case .readyToInstall = updateChecker.downloadState { return emeraldColor }
                return coralColor
            }
        }()
        ZStack {
            Circle()
                .fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.12))
                .frame(width: 38, height: 38)
            Circle()
                .stroke(tint.opacity(0.35), lineWidth: 1)
                .frame(width: 38, height: 38)
            if case .checking = updateChecker.checkState {
                ProgressView()
                    .controlSize(.small)
                    .tint(tint)
            } else {
                let symbol: String = {
                    switch updateChecker.checkState {
                    case .upToDate: return "checkmark.circle"
                    case .failed: return "exclamationmark.triangle"
                    default:
                        if case .readyToInstall = updateChecker.downloadState {
                            return "checkmark.circle"
                        }
                        return "arrow.up.circle"
                    }
                }()
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
            }
        }
    }

    private var headerTitle: String {
        switch updateChecker.checkState {
        case .checking: return "正在检查更新…"
        case .upToDate: return "已是最新版本"
        case .failed: return "检查更新失败"
        case .available, .idle:
            if case .readyToInstall = updateChecker.downloadState {
                return "安装包已就绪"
            }
            return "发现新版本"
        }
    }

    @ViewBuilder
    private var headerSubtitle: some View {
        if let release = activeRelease {
            HStack(spacing: 6) {
                Text("v\(updateChecker.currentVersion)")
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text("v\(release.version)")
                    .foregroundStyle(emeraldColor)
                    .fontWeight(.semibold)
                if let build = release.build {
                    Text("Build \(build)")
                        .foregroundStyle(.tertiary)
                }
                if let date = release.releaseDate {
                    Text(date)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 2)
                }
            }
            .font(.system(size: 12.5, design: .monospaced))
        } else {
            Text("当前版本 v\(updateChecker.currentDisplayVersion)")
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Status / Error / Progress Banner

    @ViewBuilder
    private var statusBanner: some View {
        if case .failed(let message) = updateChecker.downloadState {
            errorBanner(message)
        } else if case .failed(let message) = updateChecker.checkState {
            errorBanner(message)
        } else if case .downloading(let source, let progress, let received, let total, let fallbackNotice) = updateChecker.downloadState {
            VStack(alignment: .leading, spacing: 8) {
                if let fallbackNotice {
                    Text(fallbackNotice)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                }
                HStack {
                    Text(total > 0
                         ? "正在从\(source.rawValue)下载…  \(formatBytes(received)) / \(formatBytes(total))"
                         : "正在从\(source.rawValue)下载…  \(formatBytes(received))")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer()
                    if total > 0 {
                        Text("\(Int((progress * 100).rounded()))%")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.blue)
                    }
                    Button("取消") {
                        updateChecker.cancelDownload()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 6)
                }
                if total > 0 {
                    ProgressView(value: progress)
                        .tint(Color(red: 0.22, green: 0.51, blue: 0.98))
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.blue.opacity(colorScheme == .dark ? 0.13 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.blue.opacity(0.32), lineWidth: 1)
            )
        } else if case .verifying(let source) = updateChecker.downloadState {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("\(source.rawValue)下载完成，正在进行 SHA-256 完整性校验…")
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.blue.opacity(colorScheme == .dark ? 0.13 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.blue.opacity(0.32), lineWidth: 1)
            )
        } else if case .readyToInstall(let dmgURL, let source) = updateChecker.downloadState {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.shield.fill")
                    .foregroundStyle(emeraldColor)
                    .font(.system(size: 15))
                VStack(alignment: .leading, spacing: 2) {
                    Text("安装包已通过校验（来源：\(source.rawValue)）")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(emeraldColor)
                    Text("已保存至「下载」并自动打开 \(dmgURL.lastPathComponent)，拖入「应用程序」即可完成升级。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(emeraldColor.opacity(colorScheme == .dark ? 0.13 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(emeraldColor.opacity(0.35), lineWidth: 1)
            )
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(colorScheme == .dark
                    ? Color(red: 1.0, green: 0.62, blue: 0.65)
                    : Color(red: 0.72, green: 0.14, blue: 0.18))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 0.88, green: 0.22, blue: 0.28).opacity(colorScheme == .dark ? 0.15 : 0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(red: 0.92, green: 0.28, blue: 0.34).opacity(colorScheme == .dark ? 0.38 : 0.32), lineWidth: 1)
        )
    }

    // MARK: - Release Notes Card

    @ViewBuilder
    private var notesCard: some View {
        if let release = activeRelease {
            let items = AppUpdateCore.parseReleaseNoteItems(from: release.notes ?? "")
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("v\(release.version) 更新日志")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    if release.sha256 != nil {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.shield")
                                .font(.system(size: 10.5))
                            Text("SHA-256")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        }
                        .foregroundStyle(emeraldColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(emeraldColor.opacity(0.14)))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                Divider()
                    .opacity(0.55)

                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if items.isEmpty {
                            Text("包含性能优化与问题修复，详见 GitHub Release 说明。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(items) { item in
                                switch item {
                                case .section(_, let heading):
                                    Text(heading)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 4)
                                case .bullet(_, let title, let body):
                                    HStack(alignment: .top, spacing: 9) {
                                        Circle()
                                            .fill(Color(red: 0.30, green: 0.60, blue: 1.0))
                                            .frame(width: 5.5, height: 5.5)
                                            .padding(.top, 6)
                                        VStack(alignment: .leading, spacing: 3) {
                                            if let title {
                                                Text(title)
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(.primary)
                                            }
                                            richInlineText(body)
                                                .font(.system(size: 12.5))
                                                .lineSpacing(3)
                                                .foregroundStyle(title != nil ? Color.primary.opacity(0.78) : Color.primary.opacity(0.88))
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 110, maxHeight: 260)
            }
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(innerCardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.10), lineWidth: 1)
            )
        } else if case .upToDate(let current) = updateChecker.checkState {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .foregroundStyle(emeraldColor)
                Text("NotepadPlus \(current) 已经是最新版本，无需更新。")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(innerCardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 1)
            )
        } else if case .checking = updateChecker.checkState {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("正在从 wanglp.cn 与 GitHub 查询最新版本信息…")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(innerCardBackground)
            )
        }
    }

    private func richInlineText(_ raw: String) -> Text {
        let segments = AppUpdateCore.parseInlineSegments(raw)
        var attributed = AttributedString()
        let codeBG = colorScheme == .dark
            ? UIColor.white.withAlphaComponent(0.11)
            : UIColor.black.withAlphaComponent(0.07)
        let codeFG = colorScheme == .dark
            ? UIColor(white: 0.92, alpha: 1)
            : UIColor(white: 0.14, alpha: 1)

        for segment in segments {
            switch segment {
            case .text(let value):
                attributed.append(AttributedString(value))
            case .bold(let value):
                var part = AttributedString(value)
                part.inlinePresentationIntent = .stronglyEmphasized
                attributed.append(part)
            case .code(let value):
                var part = AttributedString(" \(value) ")
                part.font = .system(size: 11.5, weight: .medium, design: .monospaced)
                part.backgroundColor = codeBG
                part.foregroundColor = codeFG
                attributed.append(part)
            }
        }
        return Text(attributed)
    }

    // MARK: - Footer Actions

    private var footerActions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                primaryButton
                Button {
                    updateChecker.openGitHub(for: activeRelease)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 13, weight: .medium))
                        Text("GitHub")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.primary.opacity(colorScheme == .dark ? 0.15 : 0.14), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            if let release = activeRelease {
                HStack(spacing: 14) {
                    Button("前往官网下载页") {
                        updateChecker.openDownloadPage(for: release)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)

                    Text("·")
                        .foregroundStyle(.quaternary)

                    Button("跳过此版本") {
                        updateChecker.skip(release)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Button("重新检查") {
                        updateChecker.checkNow(showPanel: true)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .disabled(updateChecker.isChecking || updateChecker.downloadState.isActive)
                }
                .font(.system(size: 12))
                .padding(.horizontal, 2)
            }
        }
    }

    @ViewBuilder
    private var primaryButton: some View {
        let primaryBlue = Color(red: 0.17, green: 0.45, blue: 0.96)
        switch (updateChecker.checkState, updateChecker.downloadState) {
        case (.available(let release), .failed):
            actionButton(title: "重试", icon: "arrow.clockwise", fill: primaryBlue) {
                updateChecker.downloadAndInstall(release)
            }
        case (.available, .readyToInstall(let dmgURL, _)):
            actionButton(title: "打开安装包 DMG", icon: "shippingbox.fill", fill: emeraldColor) {
                updateChecker.openLocalDMG(dmgURL)
            }
        case (.available, .downloading):
            actionButton(title: "正在下载…", icon: "arrow.down.circle", fill: primaryBlue.opacity(0.55), disabled: true) {}
        case (.available, .verifying):
            actionButton(title: "正在校验…", icon: "checkmark.shield", fill: primaryBlue.opacity(0.55), disabled: true) {}
        case (.available(let release), .idle):
            actionButton(title: "立即下载更新", icon: "arrow.down.circle.fill", fill: primaryBlue) {
                updateChecker.downloadAndInstall(release)
            }
        case (.failed, _):
            actionButton(title: "重试", icon: "arrow.clockwise", fill: primaryBlue) {
                updateChecker.checkNow(showPanel: true)
            }
        case (.checking, _):
            actionButton(title: "正在检查…", icon: "arrow.triangle.2.circlepath", fill: primaryBlue.opacity(0.55), disabled: true) {}
        default:
            actionButton(title: "完成", icon: "checkmark", fill: primaryBlue) {
                updateChecker.dismissPanel()
            }
        }
    }

    private func actionButton(
        title: String,
        icon: String,
        fill: Color,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(fill))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
