//
//  WalletActivityCard.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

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
