import NVControlCore
import SwiftUI

struct MainWindowView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(SidebarTab.allCases, selection: $viewModel.selectedTab) { tab in
                    Label(tab.rawValue, systemImage: tab.icon)
                        .tag(tab)
                }
                .listStyle(.sidebar)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(viewModel.smi.available || viewModel.kernel.wiredPages > 0 ? NVTheme.accent : .orange)
                            .frame(width: 8, height: 8)
                        Text(viewModel.gpuInfo.name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    HStack(spacing: 8) {
                        if let t = viewModel.smi.temperatureC {
                            Text(String(format: "%.0f°C", t))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if let w = viewModel.smi.powerW {
                            Text(String(format: "%.1fW", w))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if let p = viewModel.smi.pstate {
                            Text(p)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(NVTheme.accent)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationSplitViewColumnWidth(min: 195, ideal: 215, max: 250)
        } detail: {
            VStack(spacing: 0) {
                if let msg = viewModel.bannerMessage {
                    HStack(spacing: 8) {
                        Image(systemName: viewModel.bannerIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(viewModel.bannerIsError ? NVTheme.danger : NVTheme.accent)
                        Text(msg)
                            .font(.callout)
                        Spacer()
                        Button {
                            viewModel.bannerMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background((viewModel.bannerIsError ? NVTheme.danger : NVTheme.accent).opacity(0.12))
                    Divider()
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

                if viewModel.hasPendingChanges {
                    Divider()
                    HStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(NVTheme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(viewModel.pendingChanges.count) pending change(s)")
                                .font(.callout.weight(.semibold))
                            if let plan = viewModel.currentPlan {
                                Text(plan.needsReboot
                                     ? "Includes boot-args changes (reboot required after applying)."
                                     : plan.needsRelogin
                                     ? "Updates nvrm610.conf (relaunch apps or log out for WindowServer)."
                                     : "Updates nvrm610.conf (relaunch apps to take effect).")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Discard") {
                            viewModel.discardChanges()
                        }
                        Button("Review & Apply…") {
                            viewModel.showReviewSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(NVTheme.accent)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.bar)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Toggle(isOn: $viewModel.showMenuBarTemp) {
                        Label("Menu Bar Stats", systemImage: "menubar.rectangle")
                    }
                    .toggleStyle(.button)
                    .help("Show live GPU stats in the macOS menu bar")

                    Button {
                        Task { await viewModel.reloadConfigAndSystem() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .help("Reload driver configuration, kexts, and displays")
                }
            }
        }
        .sheet(isPresented: $viewModel.showReviewSheet) {
            ReviewApplySheet(viewModel: viewModel)
        }
    }
}

struct ReviewApplySheet: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "lock.shield.fill")
                    .font(.title2)
                    .foregroundStyle(NVTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review Configuration Changes")
                        .font(.headline)
                    Text("An automatic backup is saved before writing. macOS will request administrator authorization.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(viewModel.pendingChanges) { change in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(change.descriptor.title)
                                    .font(.callout.weight(.medium))
                                Text(change.descriptor.key)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Text(change.oldValue ?? "default")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .strikethrough()
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(change.newValue ?? "default")
                                    .font(.caption.monospaced().weight(.semibold))
                                    .foregroundStyle(NVTheme.accent)
                            }
                            EffectBadge(effect: change.descriptor.effect)
                        }
                        .padding(10)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            .frame(maxHeight: 280)

            if let plan = viewModel.currentPlan, plan.needsReboot {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .foregroundStyle(.orange)
                    Text("One or more changes update NVRAM boot-args and take effect after reboot.")
                        .font(.caption)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                Button("Cancel") {
                    viewModel.showReviewSheet = false
                }
                Spacer()
                Button {
                    Task { await viewModel.commitPendingChanges() }
                } label: {
                    if viewModel.isApplying {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Apply with Admin Password")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(NVTheme.accent)
                .disabled(viewModel.isApplying)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}
