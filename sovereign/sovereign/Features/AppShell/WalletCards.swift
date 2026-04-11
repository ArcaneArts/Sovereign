//
//  WalletCards.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct WalletHeroCard: View {
    @Bindable var store: WalletSelectionStore
    let wallet: WalletEntryRecord
    let group: CustodyGroupRecord
    let runtimeState: WalletRuntimeStateRecord?
    let isSyncing: Bool
    let onShowQRCode: (String) -> Void

    var body: some View {
        let backupState = store.displayBackupState(for: group)
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(wallet.name)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(WalletTheme.primaryText)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            Label(group.name, systemImage: group.kind.systemImage)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)

                            chainBadge
                            custodyBadge
                            BackupStatusBadge(state: backupState)
                                .fixedSize(horizontal: true, vertical: false)

                            if wallet.network == .testnet {
                                networkBadge
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.secondaryText)
                }

                Spacer()
            }

            if wallet.isLiveProvisioned {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center) {
                        Text(store.formattedPrimaryBalance(for: wallet, runtimeState: runtimeState))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(WalletTheme.primaryText)

                        if isSyncing {
                            ProgressView()
                                .tint(WalletTheme.accent)
                                .padding(.leading, 10)
                                .accessibilityIdentifier("selected-wallet-loading")
                        }
                    }

                    if let pending = store.formattedPendingBalance(for: wallet, runtimeState: runtimeState) {
                        Text("Pending: \(pending)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(WalletTheme.warning)
                    }

                    Text(syncStatusText)
                        .font(.subheadline)
                        .foregroundStyle(WalletTheme.secondaryText)

                    if group.kind == .hardware {
                        Text("Watch-only hardware import. Receive and sync are live now; PSBT signing support ships in the next hardware block.")
                            .font(.footnote)
                            .foregroundStyle(WalletTheme.secondaryText)
                    }

                    actionRow
                }
            } else {
                Text("This wallet type is not provisioned in this build.")
                    .font(.headline)
                    .foregroundStyle(WalletTheme.primaryText)
            }
        }
        .walletHeroSurface()
    }

    private var syncStatusText: String {
        if let lastSyncedAt = runtimeState?.lastSyncedAt {
            return "Updated \(lastSyncedAt.formatted(date: .omitted, time: .shortened))"
        }

        switch runtimeState?.balanceStatus {
        case .loading:
            return "Syncing balance and activity."
        case .historyUnavailable:
            return "History provider unavailable."
        case .failed:
            return runtimeState?.lastSyncErrorDescription ?? "Sync failed."
        case .unavailable:
            return "Balance unavailable."
        case .notProvisioned:
            return "This wallet type is not provisioned in this build."
        case .synced, nil:
            return "Ready."
        }
    }

    private var chainBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: wallet.chain.systemImage)
            Text(wallet.chain.shortLabel)
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(WalletTheme.glassFill, in: Capsule())
    }

    private var custodyBadge: some View {
        Text(custodyLabel)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(WalletTheme.glassFill, in: Capsule())
    }

    private var custodyLabel: String {
        switch wallet.provisioningState {
        case .seedBacked:
            return "Seed-backed"
        case .importedBacked:
            return "Imported"
        case .hardwareWatchOnly:
            return "Watch-only"
        case .stub:
            return "Placeholder"
        }
    }

    private var networkBadge: some View {
        Text(wallet.network.badgeLabel)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(WalletTheme.accent.opacity(0.18), in: Capsule())
    }

    @ViewBuilder
    private var actionRow: some View {
        HStack(spacing: 12) {
            if store.canSendSelectedWallet {
                Button(action: store.presentSendComposer) {
                    Label("Send", systemImage: "arrow.up.right.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
            }

            if let address = runtimeState?.receiveAddress {
                Button {
                    onShowQRCode(address)
                } label: {
                    Label("Receive", systemImage: "qrcode")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
    }
}
