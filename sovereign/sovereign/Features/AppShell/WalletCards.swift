//
//  WalletCards.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI
import UIKit

struct WalletHeroCard: View {
    @Bindable var store: WalletSelectionStore
    let wallet: WalletEntryRecord
    let group: CustodyGroupRecord
    let runtimeState: WalletRuntimeStateRecord?
    let isSyncing: Bool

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

            if wallet.isLiveProvisioned && group.kind != .hardware {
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

}

struct WalletAccessCard: View {
    @Bindable var store: WalletSelectionStore
    let runtimeState: WalletRuntimeStateRecord?
    let onShowQRCode: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            actionRow
            receiveCard
        }
        .walletSectionCard()
    }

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
                    UIPasteboard.general.string = address
                } label: {
                    Label("Copy", systemImage: "doc.on.doc.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)

                ShareLink(item: address) {
                    Label("Share", systemImage: "square.and.arrow.up.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
    }

    @ViewBuilder
    private var receiveCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Public Receive Address")
                .font(.headline)
                .foregroundStyle(WalletTheme.primaryText)

            if let receiveAddress = runtimeState?.receiveAddress {
                Text(receiveAddress)
                    .font(.callout.monospaced())
                    .foregroundStyle(WalletTheme.primaryText)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("selected-wallet-address")

                HStack(spacing: 12) {
                    Button("Receive") {
                        onShowQRCode(receiveAddress)
                    }
                    .buttonStyle(.glass)

                    Button("Show QR") {
                        onShowQRCode(receiveAddress)
                    }
                    .buttonStyle(.glass)

                    Spacer()
                }
            } else {
                Text(addressPlaceholder)
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.secondaryText)
            }
        }
        .padding(16)
        .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(WalletTheme.cardFillStrong)
        )
    }

    private var addressPlaceholder: String {
        switch runtimeState?.receiveAddressStatus {
        case .loading:
            return "Preparing the receive address."
        case .notProvisioned:
            return "This wallet type is not provisioned in this build."
        case .unavailable:
            return "The receive address is unavailable."
        case .ready:
            return "Receive address ready."
        case nil:
            return "Preparing the receive address."
        }
    }
}

struct WalletActivityCard: View {
    @Bindable var store: WalletSelectionStore
    let wallet: WalletEntryRecord
    let runtimeState: WalletRuntimeStateRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Activity")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            switch runtimeState?.activityStatus {
            case .loading:
                ProgressView("Syncing activity")
                    .tint(WalletTheme.accent)
                    .foregroundStyle(WalletTheme.secondaryText)
            case .historyUnavailable:
                Text("History provider is unavailable for this wallet right now.")
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.secondaryText)
            case .failed:
                Text(runtimeState?.lastSyncErrorDescription ?? "Activity failed to load.")
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.negative)
            case .notProvisioned:
                Text("This wallet type is not provisioned in this build.")
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.secondaryText)
            case .synced, .unavailable, nil:
                if let activity = runtimeState?.activity, !activity.isEmpty {
                    ForEach(activity) { item in
                        ActivityRow(
                            wallet: wallet,
                            item: item,
                            formattedAmount: store.formattedActivityAmount(item.amountAtomic, for: wallet.chain)
                        )
                    }
                } else {
                    Text("No activity yet.")
                        .font(.subheadline)
                        .foregroundStyle(WalletTheme.secondaryText)
                }
            }
        }
        .walletSectionCard()
    }
}

struct WalletValueChartCard: View {
    @Bindable var store: WalletSelectionStore
    let series: WalletValueSeries

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("USD Value")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(WalletTheme.primaryText)

                Spacer()

                if series.isPartialHistory {
                    Text("Partial history")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WalletTheme.warning)
                }
            }

            Text(currencyString(currentValueUSD))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(WalletTheme.primaryText)

            ValueHistoryChart(
                points: series.points,
                lineColor: WalletTheme.chartPrimaryLine,
                yAxisLabel: currencyString
            )

            ChartRangePicker(selectedRange: store.portfolioOverview.selectedRange, onSelect: updateRange)
        }
        .walletSectionCard()
    }

    private var currentValueUSD: Double {
        series.points.last?.valueUSD ?? 0
    }

    private func currencyString(_ amount: Double) -> String {
        amount.formatted(
            .currency(code: "USD")
                .precision(.fractionLength(amount >= 1_000 ? 0 : 2))
        )
    }

    private func updateRange(_ range: ChartRange) {
        Task {
            await store.portfolioOverview.updateRange(
                range,
                wallets: store.wallets,
                groups: store.groups,
                runtimeStates: store.runtimeStates
            )
        }
    }
}

struct ActivityRow: View {
    let wallet: WalletEntryRecord
    let item: WalletActivityRecord
    let formattedAmount: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconName)
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.direction.label)
                    .font(.headline)
                    .foregroundStyle(WalletTheme.primaryText)
                if let counterparty = item.counterparty {
                    Text(counterparty)
                        .font(.caption.monospaced())
                        .foregroundStyle(WalletTheme.secondaryText)
                        .lineLimit(1)
                }
                Text(item.timestamp?.formatted(date: .abbreviated, time: .shortened) ?? item.subtitle ?? "Pending")
                    .font(.caption)
                    .foregroundStyle(WalletTheme.secondaryText)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                if let formattedAmount {
                    Text(formattedAmount)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(WalletTheme.primaryText)
                }
                Text(item.status == .confirmed ? "Confirmed" : "Pending")
                    .font(.caption)
                    .foregroundStyle(item.status == .confirmed ? WalletTheme.secondaryText : WalletTheme.warning)
            }
        }
        .padding(.vertical, 6)
    }

    private var iconName: String {
        switch item.direction {
        case .incoming:
            return "arrow.down.left.circle.fill"
        case .outgoing:
            return "arrow.up.right.circle.fill"
        case .selfTransfer:
            return "arrow.left.arrow.right.circle.fill"
        case .unknown:
            return "circle.fill"
        }
    }

    private var iconColor: Color {
        switch item.direction {
        case .incoming:
            return WalletTheme.positive
        case .outgoing:
            return WalletTheme.accent
        case .selfTransfer:
            return WalletTheme.warning
        case .unknown:
            return WalletTheme.secondaryText
        }
    }
}
