import AppKit
import NVControlCore
import SwiftUI

struct SystemView: View {
    @Bindable var viewModel: AppViewModel
    @State private var rollbackConfirmEntry: BackupEntry? = nil
    @State private var showRawConfig: Bool = false

    private var l: L10n { viewModel.l10n }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                appPreferencesSection
                profileTransferCard
                diagnosticsCard
                kextsSection
                binariesSection
                backupsSection
                rawConfigSection
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, viewModel.hasPendingChanges ? 84 : 24)
        }
        .alert(
            l.t("恢复此备份？", "Restore Backup?"),
            isPresented: Binding(
                get: { rollbackConfirmEntry != nil },
                set: { if !$0 { rollbackConfirmEntry = nil } }
            ),
            presenting: rollbackConfirmEntry
        ) { entry in
            Button(l.t("取消", "Cancel"), role: .cancel) {}
            Button(l.t("运行回滚脚本", "Run Rollback Script"), role: .destructive) {
                Task { await viewModel.runRollback(entry) }
            }
        } message: { entry in
            Text(l.t(
                "系统将以管理员权限运行 \(entry.rollbackScriptPath ?? "")，恢复“\(entry.name)”。",
                "This will run \(entry.rollbackScriptPath ?? "") with administrator privileges to restore \"\(entry.name)\"."
            ))
        }
    }

    private var appPreferencesSection: some View {
        ProGroupCard(title: l.t("NVControl 应用设置", "NVControl App Preferences"), icon: "app.badge") {
            VStack(spacing: 0) {
                // Install to /Applications row
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.t("应用安装位置", "Application Installation"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                        Text(viewModel.isRunningFromApplications
                             ? l.t("正在直接从 /Applications/NVControl.app 运行。", "Running from /Applications/NVControl.app.")
                             : l.t("将 NVControl.app 复制到 /Applications，以便通过 Spotlight 快速打开并启用登录时启动。", "Copy NVControl.app to /Applications for Spotlight and Launch at Login."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer()
                    if viewModel.isRunningFromApplications {
                        StatusPill(text: "/Applications", tone: .positive, icon: "checkmark.circle.fill")
                    } else {
                        Button {
                            Task { await viewModel.installToApplications() }
                        } label: {
                            Text(l.t("安装到 /Applications", "Install to /Applications"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(NVTheme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.isApplying)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)

                // Launch at Login row
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.t("登录时自动启动", "Launch at Login"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                        Text(l.t("登录 macOS 后自动在菜单栏启动 NVControl（SMAppService）。", "Automatically start NVControl in the menu bar at macOS login."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { viewModel.launchAtLoginEnabled },
                        set: { viewModel.setLaunchAtLogin($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(NVTheme.accent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)

                // Menu Bar Display Style
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.t("菜单栏显示内容", "Menu Bar Readout"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                        Text(l.t("选择“仅图标”后，关闭窗口时会完全停止后台轮询（0% CPU）。", "Choosing 'Icon Only' pauses background polling completely (0% CPU) when closed."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer()
                    ProPillSelector(
                        options: [
                            (MenuBarDisplayMode.tempAndUtil.rawValue, l.t("温度 + %", "Temp + %")),
                            (MenuBarDisplayMode.tempAndPower.rawValue, l.t("温度 + W", "Temp + W")),
                            (MenuBarDisplayMode.tempOnly.rawValue, l.t("仅温度", "Temp")),
                            (MenuBarDisplayMode.iconOnly.rawValue, l.t("仅图标", "Icon"))
                        ],
                        selection: Binding(
                            get: { viewModel.menuBarMode.rawValue },
                            set: { viewModel.menuBarMode = MenuBarDisplayMode(rawValue: $0) ?? .tempAndUtil }
                        )
                    )
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)

                // Adaptive Telemetry Poll Rate
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.t("遥测刷新周期（自适应节能）", "Telemetry Poll Rate (Adaptive)"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                        Text(l.t("窗口隐藏后自动放慢刷新；选择“按需”或“仅图标”可在游戏时完全停止 nvmtl-smi 开销。", "Halves poll rate in background; choose 'On Demand' or 'Icon' for zero nvmtl-smi overhead while gaming."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer()
                    ProPillSelector(
                        options: [
                            (TelemetryPollMode.fast.rawValue, l.t("快速（2 秒）", "Fast (2s)")),
                            (TelemetryPollMode.balanced.rawValue, l.t("均衡（4 秒）", "Balanced (4s)")),
                            (TelemetryPollMode.eco.rawValue, l.t("节能（8 秒）", "Eco (8s)")),
                            (TelemetryPollMode.onDemand.rawValue, l.t("按需", "On Demand"))
                        ],
                        selection: Binding(
                            get: { viewModel.pollMode.rawValue },
                            set: { viewModel.pollMode = TelemetryPollMode(rawValue: $0) ?? .balanced }
                        )
                    )
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)

                // Software Updates (Auto-Check + Manual Check + Direct .dmg download)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(l.t("NVControl 更新", "Software Updates"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(NVTheme.textPrimary)
                            StatusPill(text: "v\(viewModel.currentVersionString)", tone: .neutral)
                            if let rel = viewModel.availableUpdate {
                                StatusPill(text: l.t("新版本：v\(rel.version.description)", "New: v\(rel.version.description)"), tone: .positive)
                            }
                        }
                        Text(viewModel.updateStatusMessage ?? l.t(
                            "自动检查 GitHub Releases（GeekAudio/NVControl），打开应用时最多每 12 小时检查一次。",
                            "Checks GitHub Releases (GeekAudio/NVControl) at most once every 12h on launch."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer()

                    if viewModel.availableUpdate != nil {
                        Button {
                            viewModel.openUpdateDownload()
                        } label: {
                            Text(l.t("下载 .dmg", "Download .dmg"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(NVTheme.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Task { await viewModel.checkForUpdates(manual: true) }
                    } label: {
                        HStack(spacing: 5) {
                            if viewModel.isCheckingUpdates {
                                ProgressView().controlSize(.mini)
                            }
                            Text(l.t("立即检查", "Check Now"))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(NVTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isCheckingUpdates)

                    Toggle("", isOn: Binding(
                        get: { viewModel.autoCheckUpdates },
                        set: { viewModel.autoCheckUpdates = $0 }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(NVTheme.accent)
                    .help(l.t("打开 NVControl 时自动检查更新", "Automatically check for updates on launch"))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private var profileTransferCard: some View {
        ProCard(padding: 16) {
            HStack(spacing: 14) {
                Image(systemName: "arrow.up.arrow.down.circle")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(NVTheme.textPrimary)
                    .frame(width: 38, height: 38)
                    .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.t("导出与导入配置方案（.json）", "Export & Import Tuning Profiles (.json)"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(l.t("分享你的调优方案，或在重装 macOS 前备份（应用前会校验每个配置键）。", "Share your tuning setup or back it up before reinstalling macOS (every key is validated before staging)."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        viewModel.importProfile()
                    } label: {
                        Text(l.t("导入配置…", "Import…"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        viewModel.exportProfile()
                    } label: {
                        Text(l.t("导出配置…", "Export…"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var diagnosticsCard: some View {
        ProCard(padding: 16) {
            HStack(spacing: 14) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(NVTheme.textPrimary)
                    .frame(width: 38, height: 38)
                    .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.t("导出脱敏诊断报告", "Sanitized Community Diagnostics Report"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(l.t("汇总 GPU 信息、遥测、Kext UUID、sysctl 与配置，并自动移除用户名和本地 IP。", "Exports GPU info, telemetry, kext UUIDs, sysctl counters, and config with usernames & local IPs automatically stripped."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer()
                Button {
                    Task { await viewModel.exportDiagnostics() }
                } label: {
                    Text(l.t("导出报告…", "Export Report…"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(NVTheme.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var kextsSection: some View {
        ProGroupCard(title: l.t("已加载的内核扩展（com.nullmoth.*）", "Loaded Kernel Extensions"), icon: "shippingbox") {
            if viewModel.loadedKexts.isEmpty {
                Text(l.t("当前内核集合中未检测到 com.nullmoth.* Kext。", "No com.nullmoth.* kexts detected in current kernel collection."))
                    .font(.system(size: 12))
                    .foregroundStyle(NVTheme.textSecondary)
                    .padding(16)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.loadedKexts.enumerated()), id: \.element.id) { idx, k in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(NVTheme.accent)
                                .frame(width: 6, height: 6)
                            Text(k.bundleId)
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(NVTheme.textPrimary)
                            StatusPill(text: "v\(k.version)", tone: .neutral)
                            Spacer()
                            Text(k.uuid)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(NVTheme.textSecondary)
                                .textSelection(.enabled)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(k.uuid, forType: .string)
                                viewModel.showToast(l.t("已复制 \(k.bundleId) 的 UUID。", "Copied UUID for \(k.bundleId)."), isError: false)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11))
                                    .foregroundStyle(NVTheme.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        if idx < viewModel.loadedKexts.count - 1 {
                            Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                    }
                }
            }
        }
    }

    private var binariesSection: some View {
        ProGroupCard(title: l.t("本机已安装的驱动文件", "Installed Driver Binaries"), icon: "doc.badge.gearshape") {
            VStack(spacing: 0) {
                ForEach(Array(viewModel.binaries.enumerated()), id: \.element.id) { idx, bin in
                    HStack(spacing: 10) {
                        Image(systemName: bin.exists ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(bin.exists ? NVTheme.accent : NVTheme.warning)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bin.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(NVTheme.textPrimary)
                            Text(bin.path)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(NVTheme.textTertiary)
                        }
                        Spacer()
                        if bin.exists {
                            Text(ByteCountFormatter.string(fromByteCount: bin.sizeBytes, countStyle: .file))
                                .font(.system(size: 11.5, design: .rounded).monospacedDigit())
                                .foregroundStyle(NVTheme.textSecondary)
                            StatusPill(text: bin.sha256Short, tone: .neutral)
                        } else {
                            StatusPill(text: l.t("缺失", "Missing"), tone: .warning)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    if idx < viewModel.binaries.count - 1 {
                        Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                    }
                }
            }
        }
    }

    private var backupsSection: some View {
        ProGroupCard(title: l.t("备份与回滚", "Backups & Rollback"), icon: "clock.arrow.circlepath") {
            if viewModel.backups.isEmpty {
                Text(l.t("暂无备份快照。NVControl 会在每次更改前自动备份。", "No backup snapshots found yet. NVControl creates an automatic backup before every change."))
                    .font(.system(size: 12))
                    .foregroundStyle(NVTheme.textSecondary)
                    .padding(16)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.backups.prefix(8).enumerated()), id: \.element.id) { idx, entry in
                        HStack(spacing: 10) {
                            Image(systemName: "archivebox")
                                .font(.system(size: 12))
                                .foregroundStyle(NVTheme.textSecondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name)
                                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(NVTheme.textPrimary)
                                if let dt = entry.modifiedAt {
                                    Text(dt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(NVTheme.textTertiary)
                                }
                            }
                            Spacer()
                            if entry.rollbackScriptPath != nil {
                                Button {
                                    rollbackConfirmEntry = entry
                                } label: {
                                    Text(l.t("回滚…", "Rollback…"))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(NVTheme.textPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            } else {
                                StatusPill(text: l.t("配置快照", "Config Snapshot"), tone: .neutral)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        if idx < min(viewModel.backups.count, 8) - 1 {
                            Rectangle().fill(NVTheme.hairline).frame(height: 1).padding(.leading, 16)
                        }
                    }
                }
            }
        }
    }

    private var rawConfigSection: some View {
        ProCard(padding: 15) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        showRawConfig.toggle()
                    }
                } label: {
                    HStack {
                        Image(systemName: "terminal")
                            .font(.system(size: 12))
                            .foregroundStyle(NVTheme.textSecondary)
                        Text(l.t("查看原始配置（nvrm610.conf 与 boot-args）", "Inspect Raw Configuration (nvrm610.conf & boot-args)"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                        Spacer()
                        Image(systemName: showRawConfig ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showRawConfig {
                    Rectangle().fill(NVTheme.hairline).frame(height: 1)

                    Text(DriverCatalog.confPath)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(viewModel.rawConfText.isEmpty ? l.t("（文件不存在）", "(file not found)") : viewModel.rawConfText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(NVTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(NVTheme.canvasBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Text("nvram boot-args")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(viewModel.rawBootArgs.isEmpty ? l.t("（空）", "(empty)") : viewModel.rawBootArgs)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(NVTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(NVTheme.canvasBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
    }
}
