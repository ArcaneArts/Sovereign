//
//  WalletSwitcherSectionViews.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct ArchivedSectionView: View {
    let sections: [WalletSelectionStore.GroupSection]
    @Bindable var store: WalletSelectionStore
    let handlers: WalletSwitcherHandlers

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Archived")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            ForEach(sections) { section in
                GroupSectionView(
                    section: section,
                    store: store,
                    isArchivedSection: true,
                    handlers: handlers
                )
            }
        }
    }
}

struct GroupSectionView: View {
    let section: WalletSelectionStore.GroupSection
    @Bindable var store: WalletSelectionStore
    let isArchivedSection: Bool
    let handlers: WalletSwitcherHandlers

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if section.wallets.isEmpty {
                Text("No wallets in this group.")
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.secondaryText)
                    .padding(.top, 4)
            } else {
                VStack(spacing: 10) {
                    ForEach(section.wallets) { wallet in
                        WalletRowContainer(
                            wallet: wallet,
                            group: section.group,
                            store: store,
                            onRenameWallet: handlers.onRenameWallet,
                            onConfirmArchiveWallet: handlers.onConfirmArchiveWallet,
                            onRestoreWallet: handlers.onRestoreWallet,
                            onConfirmDeleteWallet: handlers.onConfirmDeleteWallet
                        )
                    }
                }
            }
        }
        .padding(16)
        .walletSectionCard(fillOpacity: 0.08)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    Label(section.group.name, systemImage: section.group.kind.systemImage)
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)

                    Text(section.group.kind.label)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(WalletTheme.glassFill, in: Capsule())

                    BackupStatusBadge(state: store.displayBackupState(for: section.group))
                }

                HStack(spacing: 8) {
                    if let detailLabel = section.group.detailLabel {
                        Text(detailLabel)
                            .font(.caption)
                            .foregroundStyle(WalletTheme.secondaryText)
                    }

                    if section.group.isArchived {
                        Text("Archived")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WalletTheme.warning)
                    }
                }
            }

            Spacer()

            Menu {
                Button("Rename Group") {
                    handlers.onRenameGroup(section.group)
                }

                if section.group.kind != .hardware {
                    Label("Backup: \(store.backupStatusLabel(for: section.group))", systemImage: "icloud")
                        .disabled(true)

                    if store.shouldOfferBackupRetry(for: section.group) {
                        Button("Retry Backup") {
                            handlers.onRetryBackup(section.group)
                        }
                    }

                    Button("Open Backup & Restore") {
                        store.presentBackupRestore()
                    }
                }

                if section.group.isArchived {
                    Button("Restore Group") {
                        handlers.onRestoreGroup(section.group)
                    }

                    Button("Delete Group", role: .destructive) {
                        handlers.onConfirmDeleteGroup(section.group)
                    }
                } else {
                    Button("Archive Group", role: .destructive) {
                        handlers.onConfirmArchiveGroup(section.group)
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(WalletTheme.secondaryText)
            }
            .buttonStyle(.plain)
        }
    }
}

struct WalletRowContainer: View {
    let wallet: WalletEntryRecord
    let group: CustodyGroupRecord
    @Bindable var store: WalletSelectionStore
    let onRenameWallet: (WalletEntryRecord) -> Void
    let onConfirmArchiveWallet: (WalletEntryRecord) -> Void
    let onRestoreWallet: (WalletEntryRecord) -> Void
    let onConfirmDeleteWallet: (WalletEntryRecord) -> Void

    var body: some View {
        Group {
            if wallet.isArchived {
                WalletRowView(
                    wallet: wallet,
                    groupKind: group.kind,
                    statusText: "Archived",
                    isSelected: false
                )
            } else {
                Button {
                    store.selectWallet(id: wallet.id)
                } label: {
                    WalletRowView(
                        wallet: wallet,
                        groupKind: group.kind,
                        statusText: store.quickStatusText(for: wallet),
                        isSelected: store.isSelected(walletID: wallet.id)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wallet-row-\(wallet.id.uuidString)")
            }
        }
        .contextMenu {
            if wallet.isArchived {
                Button("Restore Wallet") {
                    onRestoreWallet(wallet)
                }

                Button("Delete Wallet", role: .destructive) {
                    onConfirmDeleteWallet(wallet)
                }
            } else {
                Button("Rename Wallet") {
                    onRenameWallet(wallet)
                }

                Button("Archive Wallet", role: .destructive) {
                    onConfirmArchiveWallet(wallet)
                }
            }
        }
    }
}

struct WalletRowView: View {
    let wallet: WalletEntryRecord
    let groupKind: CustodyGroupKind
    let statusText: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(wallet.name)
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)

                    chainTag
                    if wallet.network == .testnet {
                        Text(wallet.network.badgeLabel)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(WalletTheme.accent.opacity(0.16), in: Capsule())
                    }
                }

                HStack(spacing: 8) {
                    Text(statusText)
                        .font(.subheadline)
                        .foregroundStyle(WalletTheme.primaryText)
                    Text(wallet.capabilityLabel)
                        .font(.caption)
                        .foregroundStyle(WalletTheme.secondaryText)
                }
            }

            Spacer()

            Image(systemName: isSelected ? "checkmark.circle.fill" : "chevron.right.circle.fill")
                .foregroundStyle(isSelected ? WalletTheme.accent : WalletTheme.secondaryText)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(isSelected ? WalletTheme.cardFillSelected : WalletTheme.cardFill)
        )
    }

    private var chainTag: some View {
        HStack(spacing: 4) {
            Image(systemName: wallet.chain.systemImage)
                .font(.caption)
            Text(wallet.chain.shortLabel)
                .font(.caption.weight(.bold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(WalletTheme.glassFill.opacity(groupKind == .hardware ? 1.0 : 0.9), in: Capsule())
    }
}

struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(WalletTheme.secondaryText)

            TextField(
                "",
                text: $text,
                prompt: Text("Search groups and wallets")
                    .foregroundStyle(WalletTheme.secondaryText)
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .foregroundStyle(WalletTheme.primaryText)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(WalletTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(searchBackground)
    }

    @ViewBuilder
    private var searchBackground: some View {
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(WalletTheme.glassFill)
                .glassEffect(.regular.interactive(), in: .capsule)
                .shadow(color: WalletTheme.primaryText.opacity(0.08), radius: 16, y: 10)
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .stroke(WalletTheme.glassStroke, lineWidth: 1)
                )
        }
    }
}
