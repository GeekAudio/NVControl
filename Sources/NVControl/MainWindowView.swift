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

    // MARK: - Studio Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Brand header (clears traffic lights cleanly)
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: NVTheme.emerald.opacity(0.28), radius: 6, x: 0, y: 2)

                VStack(alignment: .leading, spacing: 1) {
                    Text("NVControl")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(l.t("Bảng điều khiển GPU", "GPU Control Panel"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer()
            }
            .padding(.top, 38)
            .padding(.horizontal, 16)
            .padding(.bottom, 18)

            // Navigation items
            VStack(spacing: 4) {
                ForEach(SidebarTab.allCases) { tab in
                    sidebarRow(tab)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Live Mini GPU Card
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(viewModel.smi.available || viewModel.kernel.wiredPages > 0 ? NVTheme.emeraldBright : NVTheme.amber)
                        .frame(width: 7, height: 7)
                        .shadow(color: NVTheme.emeraldBright.opacity(0.8), radius: 4)
                    Text(viewModel.gpuInfo.name.replacingOccurrences(of: "NVIDIA GeForce ", with: ""))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)
                        .lineLimit(1)
                }

                HStack(spacing: 8) {
                    miniStat(viewModel.smi.temperatureC.map { String(format: "%.0f°C", $0) } ?? "—", NVTheme.emeraldBright)
                    miniStat(viewModel.smi.powerW.map { String(format: "%.0fW", $0) } ?? "—", NVTheme.cyan)
                    miniStat(viewModel.smi.pstate ?? "—", NVTheme.violet)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            // Bottom utility controls: Language switcher + Menu Bar toggle
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(AppLanguage.allCases) { lang in
                        let active = viewModel.language == lang
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) {
                                viewModel.language = lang
                            }
                        } label: {
                            Text(lang.shortLabel)
                                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? Color.black : NVTheme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(active ? NVTheme.emeraldBright : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(NVTheme.canvasBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))

                Spacer()

                Button {
                    viewModel.showMenuBarTemp.toggle()
                } label: {
                    Image(systemName: viewModel.showMenuBarTemp ? "menubar.dock.rectangle.badge.record" : "menubar.rectangle")
                        .font(.system(size: 12))
                        .foregroundStyle(viewModel.showMenuBarTemp ? NVTheme.emeraldBright : NVTheme.textSecondary)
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
        .frame(width: 222)
        .background(NVTheme.sidebarBg)
    }

    private func sidebarRow(_ tab: SidebarTab) -> some View {
        let selected = viewModel.selectedTab == tab
        return Button {
            withAnimation(.easeOut(duration: 0.16)) {
                viewModel.selectedTab = tab
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? NVTheme.emeraldBright : NVTheme.textSecondary)
                    .frame(width: 20)
                Text(l.tabTitle(tab))
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? NVTheme.textPrimary : NVTheme.textSecondary)
                Spacer()
                if selected {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(NVTheme.emeraldBright)
                        .frame(width: 3, height: 14)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? NVTheme.emerald.opacity(0.15) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(selected ? NVTheme.emerald.opacity(0.32) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func miniStat(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    // MARK: - Detail Workspace

    private var detailArea: some View {
        ZStack(alignment: .bottom) {
            // Subtle top-right emerald studio light
            RadialGradient(
                colors: [NVTheme.emerald.opacity(0.08), Color.clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 520
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Sleek header bar
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.tabTitle(viewModel.selectedTab))
                            .font(.system(size: 20, weight: .bold, design: .rounded))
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
                                .font(.system(size: 11, weight: .semibold))
                            Text(l.t("Làm mới", "Refresh"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(NVTheme.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 20)
                .padding(.horizontal, 24)
                .padding(.bottom, 14)

                Rectangle()
                    .fill(NVTheme.hairline)
                    .frame(height: 1)

                if let msg = viewModel.bannerMessage {
                    HStack(spacing: 9) {
                        Image(systemName: viewModel.bannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(viewModel.bannerIsError ? NVTheme.danger : NVTheme.emeraldBright)
                        Text(msg)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(NVTheme.textPrimary)
                        Spacer()
                        Button {
                            viewModel.bannerMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(NVTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background((viewModel.bannerIsError ? NVTheme.danger : NVTheme.emerald).opacity(0.14))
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

            // Floating glass Apply dock
            if viewModel.hasPendingChanges {
                HStack(spacing: 14) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(NVTheme.emeraldBright)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(l.t("\(viewModel.pendingChanges.count) thay đổi chưa lưu", "\(viewModel.pendingChanges.count) unsaved change(s)"))
                            .font(.system(size: 13, weight: .semibold))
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
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        viewModel.showReviewSheet = true
                    } label: {
                        Text(l.t("Xem & Áp dụng…", "Review & Apply…"))
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(NVTheme.emeraldBright, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(NVTheme.emerald.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 8)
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
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(NVTheme.emeraldBright)
                    .frame(width: 42, height: 42)
                    .background(NVTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.t("Xác nhận thay đổi cấu hình", "Review Configuration Changes"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(l.t("NVControl tự tạo bản sao lưu trước khi ghi. macOS sẽ hỏi mật khẩu quản trị.", "An automatic backup is saved before writing. macOS will request administrator privileges."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer()
            }

            Rectangle().fill(NVTheme.hairline).frame(height: 1)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(viewModel.pendingChanges) { change in
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.settingTitle(change.descriptor))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(NVTheme.textPrimary)
                                Text(change.descriptor.key)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(NVTheme.textTertiary)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Text(change.oldValue ?? l.t("mặc định", "default"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(NVTheme.textSecondary)
                                    .strikethrough()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 9))
                                    .foregroundStyle(NVTheme.textTertiary)
                                Text(change.newValue ?? l.t("mặc định", "default"))
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(NVTheme.emeraldBright)
                            }
                            EffectTag(effect: change.descriptor.effect, l10n: l)
                        }
                        .padding(11)
                        .background(NVTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                    }
                }
            }
            .frame(maxHeight: 280)

            if let plan = viewModel.currentPlan, plan.needsReboot {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .foregroundStyle(NVTheme.amber)
                    Text(l.t("Có thay đổi NVRAM boot-args — sẽ có hiệu lực sau khi khởi động lại máy.", "Updates NVRAM boot-args — takes effect after rebooting macOS."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NVTheme.amber.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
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
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(NVTheme.emeraldBright, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isApplying)
            }
        }
        .padding(22)
        .frame(width: 580)
        .background(NVTheme.canvasBg)
        .preferredColorScheme(.dark)
    }
}
