import NVControlCore
import SwiftUI

struct SystemView: View {
    @Bindable var viewModel: AppViewModel
    @State private var rollbackConfirmEntry: BackupEntry? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                diagnosticsCard
                kextsSection
                binariesSection
                backupsSection
                rawConfigSection
            }
            .padding(20)
        }
        .alert(
            "Restore Backup?",
            isPresented: Binding(
                get: { rollbackConfirmEntry != nil },
                set: { if !$0 { rollbackConfirmEntry = nil } }
            ),
            presenting: rollbackConfirmEntry
        ) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Run Rollback Script", role: .destructive) {
                Task { await viewModel.runRollback(entry) }
            }
        } message: { entry in
            Text("This will run \(entry.rollbackScriptPath ?? "") with administrator privileges to restore \"\(entry.name)\".")
        }
    }

    private var diagnosticsCard: some View {
        NVCard {
            HStack(spacing: 14) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(NVTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sanitized Community Bug Report")
                        .font(.callout.weight(.semibold))
                    Text("Exports GPU info, live telemetry, kext UUIDs, sysctl counters, and config with usernames & local IPs automatically stripped.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Export Report…") {
                    viewModel.exportDiagnostics()
                }
                .buttonStyle(.borderedProminent)
                .tint(NVTheme.accent)
            }
        }
    }

    private var kextsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Loaded Kernel Extensions",
                subtitle: "Active `com.nullmoth.*` extensions reported by kmutil",
                icon: "shippingbox.fill"
            )

            NVCard {
                if viewModel.loadedKexts.isEmpty {
                    Text("No com.nullmoth.* kexts detected in current kernel collection.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 8) {
                        ForEach(viewModel.loadedKexts) { k in
                            HStack {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(NVTheme.accent)
                                Text(k.bundleId)
                                    .font(.callout.monospaced().weight(.medium))
                                StatusPill(text: "v\(k.version)", color: .secondary)
                                Spacer()
                                Text(k.uuid)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
    }

    private var binariesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Installed Driver Binaries",
                subtitle: "Live on-disk SHA-256 prefixes and file sizes under /Library/GPUBundles & /Library/Extensions",
                icon: "doc.badge.gearshape"
            )

            NVCard {
                VStack(spacing: 8) {
                    ForEach(viewModel.binaries) { bin in
                        HStack {
                            Image(systemName: bin.exists ? "checkmark.seal.fill" : "xmark.circle.fill")
                                .foregroundStyle(bin.exists ? NVTheme.accent : .orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(bin.name)
                                    .font(.callout.weight(.medium))
                                Text(bin.path)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if bin.exists {
                                Text(ByteCountFormatter.string(fromByteCount: bin.sizeBytes, countStyle: .file))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                StatusPill(text: bin.sha256Short, color: NVTheme.cyan)
                            } else {
                                StatusPill(text: "Missing", color: .orange)
                            }
                        }
                    }
                }
            }
        }
    }

    private var backupsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Backups & Rollback",
                subtitle: "Snapshots stored in /Library/GPUBundles/nvmtl/backups",
                icon: "clock.arrow.circlepath"
            )

            NVCard {
                if viewModel.backups.isEmpty {
                    Text("No backup snapshots found yet. NVControl creates an automatic backup before every change.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 8) {
                        ForEach(viewModel.backups.prefix(8)) { entry in
                            HStack {
                                Image(systemName: "archivebox.fill")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(entry.name)
                                        .font(.callout.monospaced())
                                    if let dt = entry.modifiedAt {
                                        Text(dt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if entry.rollbackScriptPath != nil {
                                    Button("Rollback…") {
                                        rollbackConfirmEntry = entry
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                } else {
                                    StatusPill(text: "Config Backup", color: .secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var rawConfigSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderView(
                title: "Current Configuration Files",
                subtitle: "Read-only preview of live nvrm610.conf and NVRAM boot-args",
                icon: "terminal.fill"
            )

            NVCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(DriverCatalog.confPath)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(NVTheme.accent)
                    Text(viewModel.rawConfText.isEmpty ? "(file not found)" : viewModel.rawConfText)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

                    Text("nvram boot-args")
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(NVTheme.cyan)
                    Text(viewModel.rawBootArgs.isEmpty ? "(empty)" : viewModel.rawBootArgs)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }
}
