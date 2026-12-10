import AppKit
import NVControlCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var viewModel: AppViewModel

    private var l: L10n { viewModel.l10n }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(NVTheme.hairline)
                .frame(width: 1)
            detailArea
        }
        .background(NVTheme.canvasBg)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $viewModel.showReviewSheet) {
            ReviewApplySheet(viewModel: viewModel)
        }
    }

    // MARK: - Minimal Studio Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text("NVControl")
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(l.t("Điều khiển GPU", "GPU Control"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(NVTheme.textTertiary)
                }
                Spacer()
            }
            .padding(.top, 38)
            .padding(.horizontal, 16)
            .padding(.bottom, 18)

            VStack(spacing: 3) {
                ForEach(SidebarTab.allCases) { tab in
                    sidebarRow(tab)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Compact Live GPU Summary
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(viewModel.smi.available || viewModel.kernel.wiredPages > 0 ? NVTheme.accent : NVTheme.warning)
                        .frame(width: 6.5, height: 6.5)
                    Text(viewModel.gpuInfo.shortDisplayName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NVTheme.textPrimary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    Text(viewModel.smi.temperatureC.map { String(format: "%.0f°C", $0) } ?? "—")
                    Text("·").foregroundStyle(NVTheme.textTertiary)
                    if let power = viewModel.smi.powerW {
                        Text(String(format: "%.0fW", power))
                    } else if let util = viewModel.smi.gpuUtilPct {
                        Text("\(util)%")
                    } else {
                        Text("—")
                    }
                    Text("·").foregroundStyle(NVTheme.textTertiary)
                    if let ps = viewModel.smi.pstate {
                        Text(ps)
                    } else if viewModel.smi.powerW != nil, let util = viewModel.smi.gpuUtilPct {
                        Text("\(util)%")
                    } else if let mem = viewModel.smi.memoryUtilPct {
                        Text("M \(mem)%")
                    } else {
                        Text("—")
                    }
                }
                .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(NVTheme.textSecondary)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            // Bottom utility bar: Language VI/EN + Menu Bar toggle
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(AppLanguage.allCases) { lang in
                        let active = viewModel.language == lang
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                viewModel.language = lang
                            }
                        } label: {
                            Text(lang.shortLabel)
                                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? NVTheme.textPrimary : NVTheme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(active ? NVTheme.controlActive : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(NVTheme.canvasBg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))

                Spacer()

                Button {
                    viewModel.showMenuBarTemp.toggle()
                } label: {
                    Image(systemName: viewModel.showMenuBarTemp ? "menubar.dock.rectangle.badge.record" : "menubar.rectangle")
                        .font(.system(size: 12))
                        .foregroundStyle(viewModel.showMenuBarTemp ? NVTheme.textPrimary : NVTheme.textTertiary)
                        .frame(width: 28, height: 24)
                        .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help(l.t("Hiện chỉ số GPU trên thanh Menu Bar", "Show live GPU stats in macOS Menu Bar"))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
        }
        .frame(width: 218)
        .background(NVTheme.sidebarBg)
    }

    private func sidebarRow(_ tab: SidebarTab) -> some View {
        let selected = viewModel.selectedTab == tab
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                viewModel.selectedTab = tab
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? NVTheme.accent : NVTheme.textSecondary)
                    .frame(width: 18)
                Text(l.tabTitle(tab))
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? NVTheme.textPrimary : NVTheme.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.075) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Main Workspace

    private var detailArea: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.tabTitle(viewModel.selectedTab))
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .foregroundStyle(NVTheme.textPrimary)
                        Text(l.tabSubtitle(viewModel.selectedTab))
                            .font(.system(size: 11.5))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    Spacer()
                    Button {
                        Task { await viewModel.reloadConfigAndSystem() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .medium))
                            Text(l.t("Làm mới", "Refresh"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(NVTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 20)
                .padding(.horizontal, 24)
                .padding(.bottom, 14)

                Rectangle()
                    .fill(NVTheme.hairline)
                    .frame(height: 1)

                if let release = viewModel.availableUpdate, !viewModel.updateBannerDismissed {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(NVTheme.accent)
                            .frame(width: 7, height: 7)
                        Text(l.t("Có bản cập nhật mới: NVControl v\(release.version.description)",
                                 "Update available: NVControl v\(release.version.description)"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(NVTheme.textPrimary)
                        Spacer()
                        Button {
                            viewModel.openUpdateReleaseNotes()
                        } label: {
                            Text(l.t("Xem thay đổi", "Release Notes"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(NVTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.openUpdateDownload()
                        } label: {
                            Text(release.dmgDownloadURL != nil
                                 ? l.t("Tải bộ cài (.dmg)", "Download .dmg")
                                 : l.t("Tải bản mới", "Download"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 4)
                                .background(NVTheme.accent, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.updateBannerDismissed = true
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(NVTheme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 8)
                    .background(NVTheme.surface)
                    Rectangle().fill(NVTheme.hairline).frame(height: 1)
                }

                if let msg = viewModel.bannerMessage {
                    HStack(spacing: 9) {
                        Image(systemName: viewModel.bannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(viewModel.bannerIsError ? NVTheme.danger : NVTheme.accent)
                        Text(msg)
                            .font(.system(size: 12.5))
                            .foregroundStyle(NVTheme.textPrimary)
                        Spacer()
                        Button {
                            viewModel.bannerMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(NVTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 9)
                    .background(NVTheme.surface)
                    Rectangle().fill(NVTheme.hairline).frame(height: 1)
                }

                Group {
                    switch viewModel.selectedTab {
                    case .dashboard:
                        DashboardView(viewModel: viewModel)
                    case .display:
                        DisplayView(viewModel: viewModel)
                    case .performance:
                        PerformanceView(viewModel: viewModel)
                    case .programs:
                        ProgramsView(viewModel: viewModel)
                    case .system:
                        SystemView(viewModel: viewModel)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if viewModel.hasPendingChanges {
                HStack(spacing: 14) {
                    Circle()
                        .fill(NVTheme.accent)
                        .frame(width: 7, height: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.t("\(viewModel.pendingChanges.count) thay đổi chưa lưu", "\(viewModel.pendingChanges.count) unsaved change(s)"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(NVTheme.textPrimary)
                        if let plan = viewModel.currentPlan {
                            Text(plan.needsReboot
                                 ? l.t("Có thay đổi boot-args — cần khởi động lại sau khi lưu.", "Includes boot-args — reboot required after applying.")
                                 : plan.needsRelogin
                                 ? l.t("Cập nhật nvrm610.conf — mở lại app hoặc đăng xuất lại.", "Updates nvrm610.conf — relaunch apps or log out.")
                                 : l.t("Cập nhật nvrm610.conf — mở lại app để áp dụng.", "Updates nvrm610.conf — relaunch apps to take effect."))
                                .font(.system(size: 11))
                                .foregroundStyle(NVTheme.textSecondary)
                        }
                    }
                    Spacer()
                    Button {
                        viewModel.discardChanges()
                    } label: {
                        Text(l.t("Hủy bỏ", "Discard"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(NVTheme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        viewModel.showReviewSheet = true
                    } label: {
                        Text(l.t("Xem & Áp dụng…", "Review & Apply…"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(NVTheme.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(NVTheme.topRim, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.45), radius: 16, x: 0, y: 6)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

struct ReviewApplySheet: View {
    @Bindable var viewModel: AppViewModel
    private var l: L10n { viewModel.l10n }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(NVTheme.textPrimary)
                    .frame(width: 38, height: 38)
                    .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.t("Xác nhận thay đổi cấu hình", "Review Configuration Changes"))
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(l.t("NVControl tự tạo bản sao lưu trước khi ghi. macOS sẽ hỏi mật khẩu quản trị.", "An automatic backup is saved before writing. macOS will request administrator privileges."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer()
            }

            Rectangle().fill(NVTheme.hairline).frame(height: 1)

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(viewModel.pendingChanges) { change in
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.settingTitle(change.descriptor))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(NVTheme.textPrimary)
                                Text(change.descriptor.key)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(NVTheme.textTertiary)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Text(change.oldValue ?? l.t("mặc định", "default"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(NVTheme.textTertiary)
                                    .strikethrough()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 9))
                                    .foregroundStyle(NVTheme.textTertiary)
                                Text(change.newValue ?? l.t("mặc định", "default"))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(NVTheme.textPrimary)
                            }
                            EffectTag(effect: change.descriptor.effect, l10n: l)
                        }
                        .padding(10)
                        .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                }
            }
            .frame(maxHeight: 280)

            if let plan = viewModel.currentPlan, plan.needsReboot {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(NVTheme.warning)
                    Text(l.t("Có thay đổi NVRAM boot-args — sẽ có hiệu lực sau khi khởi động lại máy.", "Updates NVRAM boot-args — takes effect after rebooting macOS."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NVTheme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack {
                Button(l.t("Đóng", "Cancel")) {
                    viewModel.showReviewSheet = false
                }
                .buttonStyle(.bordered)
                Spacer()
                Button {
                    Task { await viewModel.commitPendingChanges() }
                } label: {
                    if viewModel.isApplying {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(l.t("Áp dụng với mật khẩu Admin", "Apply with Admin Password"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(NVTheme.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isApplying)
            }
        }
        .padding(20)
        .frame(width: 570)
        .background(NVTheme.canvasBg)
        .preferredColorScheme(.dark)
    }
}
