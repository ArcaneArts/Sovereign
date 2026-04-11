//
//  WalletRuntimeCoordinator.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

actor WalletRuntimeCoordinator {
    private let syncService: WalletSyncService

    init(syncService: WalletSyncService) {
        self.syncService = syncService
    }

    func seedStatesIfNeeded(
        groups: [CustodyGroupRecord],
        wallets: [WalletEntryRecord],
        existingStates: [WalletRuntimeStateRecord]
    ) -> [WalletRuntimeStateRecord] {
        var resolved = Dictionary(uniqueKeysWithValues: existingStates.map { ($0.walletID, $0) })

        for wallet in wallets {
            guard resolved.keys.contains(wallet.id) == false else { continue }
            let group = groups.first(where: { $0.id == wallet.groupID })
            resolved[wallet.id] = placeholderState(for: wallet, group: group)
        }

        return wallets.compactMap { resolved[$0.id] }
    }

    func refresh(
        wallet: WalletEntryRecord,
        group: CustodyGroupRecord?,
        cachedState: WalletRuntimeStateRecord?
    ) async -> WalletRuntimeStateRecord {
        await syncService.refresh(wallet: wallet, group: group, cachedState: cachedState)
    }

    private func placeholderState(
        for wallet: WalletEntryRecord,
        group: CustodyGroupRecord?
    ) -> WalletRuntimeStateRecord {
        let isProvisionedRuntime = switch (group?.kind, wallet.provisioningState) {
        case (.internalSeed, .seedBacked), (.imported, .importedBacked), (.hardware, .hardwareWatchOnly):
            true
        default:
            false
        }
        return WalletRuntimeStateRecord(
            walletID: wallet.id,
            receiveAddress: wallet.primaryReceiveAddress,
            secondaryReceiveAddress: wallet.secondaryReceiveAddress,
            receiveAddressStatus: isProvisionedRuntime ? .loading : .notProvisioned,
            balanceStatus: isProvisionedRuntime ? .loading : .notProvisioned,
            activityStatus: isProvisionedRuntime ? .loading : .notProvisioned,
            lastDerivedAt: nil
        )
    }
}
