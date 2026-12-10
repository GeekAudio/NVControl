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
            VStack(alignment: .leading, spacing: 18) {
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
            l.t("Khôi phục bản sao lưu?", "Restore Backup?"),
            isPresented: Binding(
                get: { rollbackConfirmEntry != nil },
                set: { if !$0 { rollbackConfirmEntry = nil } }
            ),
            presenting: rollbackConfirmEntry
        ) { entry in
            Button(l.t("Hủy", "Cancel"), role: .cancel) {}
            Button(l.t("Chạy script Rollback", "Run Rollback Script"), role: .destructive) {
                Task { await viewModel.runRollback(entry) }
            }
        } message: { entry in
            Text(l.t(
                "Hệ thống sẽ chạy \(entry.rollbackScriptPath ?? "") với quyền quản trị để khôi phục \"\(entry.name)\".",
                "This will run \(entry.rollbackScriptPath ?? "") with administrator privileges to restore \"\(entry.name)\"."
            ))
        }
    }

    private var diagnosticsCard: some View {
        ProCard(padding: 18, highlightColor: NVTheme.emerald) {
            HStack(spacing: 14) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(NVTheme.emeraldBright)
                    .frame(width: 42, height: 42)
                    .background(NVTheme.emeraldSoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(l.t("Xuất báo cáo chẩn đoán sạch (Sanitized Report)", "Sanitized Community Diagnostics Report"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(NVTheme.textPrimary)
                    Text(l.t("Gom thông số GPU, telemetry, UUID kext, sysctl và cấu hình — tự động xóa tên người dùng & IP nội bộ.", "Exports GPU info, telemetry, kext UUIDs, sysctl counters, and config with usernames & local IPs automatically stripped."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(NVTheme.textSecondary)
                }
                Spacer()
                Button {
                    viewModel.exportDiagnostics()
                } label: {
                    Text(l.t("Xuất báo cáo…", "Export Report…"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(NVTheme.emeraldBright, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var kextsSection: some View {
        ProGroupCard(title: l.t("Kernel Extensions đang chạy (com.nullmoth.*)", "Loaded Kernel Extensions"), icon: "shippingbox.fill", accent: NVTheme.emeraldBright) {
            if viewModel.loadedKexts.isEmpty {
                Text(l.t("Chưa phát hiện kext com.nullmoth.* trong kernel hiện tại.", "No com.nullmoth.* kexts detected in current kernel collection."))
                    .font(.system(size: 12))
                    .foregroundStyle(NVTheme.textSecondary)
                    .padding(16)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.loadedKexts.enumerated()), id: \.element.id) { idx, k in
                        HStack(spacing: 10) {
                            Circle()
                                .fill(NVTheme.emeraldBright)
                                .frame(width: 7, height: 7)
                            Text(k.bundleId)
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(NVTheme.textPrimary)
                            StatusPill(text: "v\(k.version)", color: NVTheme.textSecondary)
                            Spacer()
                            Text(k.uuid)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(NVTheme.textSecondary)
                                .textSelection(.enabled)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(k.uuid, forType: .string)
                                viewModel.showToast(l.t("Đã chép UUID \(k.bundleId).", "Copied UUID for \(k.bundleId)."), isError: false)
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
        ProGroupCard(title: l.t("Các tệp Driver đã cài trên máy", "Installed Driver Binaries"), icon: "doc.badge.gearshape", accent: NVTheme.cyan) {
            VStack(spacing: 0) {
                ForEach(Array(viewModel.binaries.enumerated()), id: \.element.id) { idx, bin in
                    HStack(spacing: 10) {
                        Image(systemName: bin.exists ? "checkmark.seal.fill" : "xmark.circle.fill")
                            .foregroundStyle(bin.exists ? NVTheme.emeraldBright : NVTheme.amber)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bin.name)
                                .font(.system(size: 12.5, weight: .semibold))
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
                            StatusPill(text: bin.sha256Short, color: NVTheme.cyan)
                        } else {
                            StatusPill(text: l.t("Thiếu", "Missing"), color: NVTheme.amber)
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
        ProGroupCard(title: l.t("Sao lưu & Khôi phục (Rollback)", "Backups & Rollback"), icon: "clock.arrow.circlepath", accent: NVTheme.violet) {
            if viewModel.backups.isEmpty {
                Text(l.t("Chưa có bản sao lưu nào. NVControl sẽ tự động sao lưu trước mỗi lần áp dụng.", "No backup snapshots found yet. NVControl creates an automatic backup before every change."))
                    .font(.system(size: 12))
                    .foregroundStyle(NVTheme.textSecondary)
                    .padding(16)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.backups.prefix(8).enumerated()), id: \.element.id) { idx, entry in
                        HStack(spacing: 10) {
                            Image(systemName: "archivebox.fill")
                                .foregroundStyle(NVTheme.violet)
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
                                    Text(l.t("Khôi phục…", "Rollback…"))
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(NVTheme.textPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(NVTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(NVTheme.hairline, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            } else {
                                StatusPill(text: l.t("Bản lưu cấu hình", "Config Snapshot"), color: NVTheme.textSecondary)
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
        ProCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showRawConfig.toggle()
                    }
                } label: {
                    HStack {
                        Image(systemName: "terminal.fill")
                            .foregroundStyle(NVTheme.textSecondary)
                        Text(l.t("Xem tệp cấu hình thô (nvrm610.conf & boot-args)", "Inspect Raw Configuration (nvrm610.conf & boot-args)"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NVTheme.textPrimary)
                        Spacer()
                        Image(systemName: showRawConfig ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NVTheme.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showRawConfig {
                    Rectangle().fill(NVTheme.hairline).frame(height: 1)

                    Text(DriverCatalog.confPath)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(NVTheme.emeraldBright)
                    Text(viewModel.rawConfText.isEmpty ? l.t("(chưa có tệp)", "(file not found)") : viewModel.rawConfText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(NVTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(NVTheme.canvasBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

                    Text("nvram boot-args")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(NVTheme.cyan)
                    Text(viewModel.rawBootArgs.isEmpty ? l.t("(trống)", "(empty)") : viewModel.rawBootArgs)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(NVTheme.textSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(NVTheme.canvasBg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
    }
}
