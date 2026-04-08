//
//  BackupRestoreView.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct BackupRestoreView: View {
    @Bindable var store: WalletSelectionStore
    let onDone: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                cloudStatusCard
                explanationCard
                groupsCard(title: "Groups", groups: activeGroups)

                if archivedGroups.isEmpty == false {
                    groupsCard(title: "Archived", groups: archivedGroups)
                }
            }
        }
        .walletScrollContentLayout()
        .background(WalletTheme.shellGradient.ignoresSafeArea())
        .navigationTitle("Backup & Restore")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onDone {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done", action: onDone)
                }
            }
        }
    }

    private var cloudStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: store.cloudBackupAvailability.status == .available ? "icloud.fill" : "icloud.slash")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(store.cloudBackupAvailability.status == .available ? WalletTheme.positive : WalletTheme.warning)

                Text(store.cloudBackupAvailability.status == .available ? "iCloud backup is available" : "iCloud backup unavailable")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(WalletTheme.primaryText)
            }

            Text(store.cloudBackupAvailability.message)
                .font(.subheadline)
                .foregroundStyle(WalletTheme.secondaryText)

            if let recoveryHint = store.cloudBackupAvailability.recoveryHint {
                Text(recoveryHint)
                    .font(.caption)
                    .foregroundStyle(WalletTheme.secondaryText)
            }

            Button {
                Task {
                    await store.restoreFromICloud()
                }
            } label: {
                HStack {
                    if store.isRestoringFromBackup {
                        ProgressView()
                            .tint(WalletTheme.primaryText)
                    }
                    Label("Restore from iCloud", systemImage: "arrow.clockwise.icloud")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.glassProminent)
            .disabled(store.cloudBackupAvailability.status != .available || store.isRestoringFromBackup)
        }
        .walletHeroSurface()
    }

    private var explanationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What gets backed up")
                .font(.headline)
                .foregroundStyle(WalletTheme.primaryText)

            Text("Internal recovery phrases and imported private keys are encrypted and backed up to your private iCloud database. Hardware groups keep watch-only metadata only and are never backed up as secrets.")
                .font(.subheadline)
                .foregroundStyle(WalletTheme.secondaryText)
        }
        .walletSectionCard()
    }

    private func groupsCard(title: String, groups: [CustodyGroupRecord]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            if groups.isEmpty {
                Text("No groups available.")
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.secondaryText)
            } else {
                ForEach(groups) { group in
                    BackupGroupRow(
                        group: group,
                        state: store.displayBackupState(for: group),
                        shouldOfferRetry: store.shouldOfferBackupRetry(for: group),
                        onRetry: {
                            Task {
                                await store.retryBackup(for: group.id)
                            }
                        }
                    )
                }
            }
        }
        .walletSectionCard()
    }

    private var activeGroups: [CustodyGroupRecord] {
        store.groups
            .filter { !$0.isArchived }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private var archivedGroups: [CustodyGroupRecord] {
        store.groups
            .filter(\.isArchived)
            .sorted { ($0.archivedAt ?? $0.createdAt) > ($1.archivedAt ?? $1.createdAt) }
    }
}

private struct BackupGroupRow: View {
    let group: CustodyGroupRecord
    let state: GroupBackupState
    let shouldOfferRetry: Bool
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Label(group.name, systemImage: group.kind.systemImage)
                    .font(.headline)
                    .foregroundStyle(WalletTheme.primaryText)

                Text(group.kind.label)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(WalletTheme.glassFill, in: Capsule())

                Spacer()

                BackupStatusBadge(state: state)
            }

            if let detailLabel = group.detailLabel {
                Text(detailLabel)
                    .font(.caption)
                    .foregroundStyle(WalletTheme.secondaryText)
            }

            if let message = state.message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.secondaryText)
            }

            if let lastSuccessfulAt = state.lastSuccessfulAt {
                Text("Last successful backup: \(lastSuccessfulAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(WalletTheme.secondaryText)
            } else if let lastAttemptedAt = state.lastAttemptedAt {
                Text("Last attempted backup: \(lastAttemptedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(WalletTheme.secondaryText)
            }

            if let recoveryHint = state.recoveryHint {
                Text(recoveryHint)
                    .font(.caption)
                    .foregroundStyle(WalletTheme.secondaryText)
            }

            if shouldOfferRetry {
                Button("Retry Backup", action: onRetry)
                    .buttonStyle(.glass)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(WalletTheme.cardFill)
        )
    }
}
