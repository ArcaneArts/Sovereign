//
//  InternalAccountDiscoveryService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

struct InternalDiscoveredAccount: Sendable {
    let chain: WalletChain
    let network: WalletNetwork
    let accountIndex: Int
    let runtimeState: WalletRuntimeStateRecord
}

actor InternalAccountDiscoveryService {
    private let syncService: WalletSyncService
    private let defaultNetwork: WalletNetwork

    init(
        syncService: WalletSyncService,
        defaultNetwork: WalletNetwork
    ) {
        self.syncService = syncService
        self.defaultNetwork = defaultNetwork
    }

    func discoverAccounts(
        in group: CustodyGroupRecord,
        existingWallets: [WalletEntryRecord]
    ) async -> [InternalDiscoveredAccount] {
        guard group.kind == .internalSeed, group.provisioningState == .seedBacked else {
            return []
        }

        var discovered: [InternalDiscoveredAccount] = []

        for chain in WalletChain.allCases {
            let chainWallets = existingWallets.filter {
                $0.groupID == group.id && $0.chain == chain && $0.provenanceKind == .internalDerived
            }
            var nextAccountIndex = (chainWallets.compactMap(\.accountIndex).max() ?? -1) + 1
            let network = chainWallets.first?.network
                ?? existingWallets.first(where: { $0.groupID == group.id })?.network
                ?? defaultNetwork

            while true {
                let candidateWallet = WalletEntryRecord(
                    groupID: group.id,
                    chain: chain,
                    network: network,
                    name: "",
                    provenanceKind: .internalDerived,
                    supportsSigning: true,
                    requiresHardwareSigner: false,
                    isWatchOnly: false,
                    provisioningState: .seedBacked,
                    accountIndex: nextAccountIndex
                )

                let runtimeState = await syncService.refresh(
                    wallet: candidateWallet,
                    group: group,
                    cachedState: nil
                )

                guard accountShowsHistoryOrBalance(runtimeState) else {
                    break
                }

                discovered.append(
                    InternalDiscoveredAccount(
                        chain: chain,
                        network: network,
                        accountIndex: nextAccountIndex,
                        runtimeState: runtimeState
                    )
                )
                nextAccountIndex += 1
            }
        }

        return discovered
    }

    private func accountShowsHistoryOrBalance(_ runtimeState: WalletRuntimeStateRecord) -> Bool {
        if runtimeState.activity.isEmpty == false || runtimeState.lightningActivity.isEmpty == false {
            return true
        }

        if let balanceSnapshot = runtimeState.balanceSnapshot,
           balanceSnapshot.confirmedAtomic != "0" || balanceSnapshot.pendingAtomic != "0" {
            return true
        }

        if let onChainBalance = runtimeState.onChainBalanceSnapshot,
           onChainBalance.confirmedAtomic != "0" || onChainBalance.pendingAtomic != "0" {
            return true
        }

        if let lightningBalance = runtimeState.lightningBalanceSnapshot,
           lightningBalance.confirmedAtomic != "0" || lightningBalance.pendingAtomic != "0" {
            return true
        }

        return false
    }
}
