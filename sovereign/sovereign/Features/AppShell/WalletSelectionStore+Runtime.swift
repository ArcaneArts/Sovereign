//
//  WalletSelectionStore+Runtime.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

extension WalletSelectionStore {
    var currentMetadataSnapshot: WalletMetadataSnapshot {
        WalletMetadataSnapshot(
            groups: groups,
            wallets: wallets,
            selection: WalletSelectionRecord(selectedWalletID: selectedWalletID, modifiedAt: selectionModifiedAt)
        )
    }

    var currentSnapshot: LocalAppSnapshot {
        LocalAppSnapshot(metadata: currentMetadataSnapshot, runtimeStates: runtimeStates)
    }

    func persistMetadata() {
        let snapshot = currentSnapshot
        Task {
            await repository.saveLocalState(snapshot)
            await repository.pushMetadata(snapshot.metadata)
        }
    }

    func persistLocalOnly() async {
        await repository.saveLocalState(currentSnapshot)
    }

    func applyLocalState(_ localState: LocalAppSnapshot) async {
        groups = localState.metadata.groups
        wallets = localState.metadata.wallets
        selectedWalletID = localState.metadata.selection.selectedWalletID
        selectionModifiedAt = localState.metadata.selection.modifiedAt
        runtimeStates = localState.runtimeStates
        await ensureRuntimeStates()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func ensureRuntimeStates() async {
        runtimeStates = await runtimeCoordinator.seedStatesIfNeeded(
            groups: groups,
            wallets: wallets,
            existingStates: runtimeStates
        )
    }

    func refreshBackupState(performRestore: Bool) async {
        if performRestore {
            let groupIDs = Set(groups.filter { $0.kind != .hardware }.map(\.id))
            restoringBackupGroupIDs = groupIDs
            isRestoringFromBackup = groupIDs.isEmpty == false

            let result = await backupRestoreService.restoreAllSecretBackedGroups(groups: groups, wallets: wallets)
            cloudBackupAvailability = result.cloudAvailability
            restoringBackupGroupIDs.removeAll()
            isRestoringFromBackup = false
            applyBackupStates(result.groupStates)
            persistMetadata()
            await persistLocalOnly()
        } else {
            cloudBackupAvailability = await backupRestoreService.cloudAvailability()
        }
    }

    func restoreFromICloud() async {
        await refreshBackupState(performRestore: true)
        reconcileSelectionAfterMutation()
        scheduleRefreshes()
        await refreshPortfolioOverview()
    }

    func applyBackupStates(_ states: [UUID: GroupBackupState]) {
        for index in groups.indices {
            guard let updatedState = states[groups[index].id], updatedState.status != .cloudUnavailable else { continue }
            groups[index].backupState = updatedState
        }
    }

    func scheduleRefreshes() {
        selectedSyncTask?.cancel()
        backgroundSyncTask?.cancel()

        guard let selectedWallet, selectedWalletIsActive else { return }

        selectedSyncTask = Task { [weak self] in
            await self?.refresh(wallet: selectedWallet, showLoading: true)
        }

        let backgroundWallets = activeWallets.filter { $0.id != selectedWallet.id }
        backgroundSyncTask = Task { [weak self] in
            await self?.discoverInternalAccountsIfNeeded()
            for (index, wallet) in backgroundWallets.enumerated() {
                try? await Task.sleep(for: .milliseconds(250 * (index + 1)))
                guard !Task.isCancelled else { return }
                await self?.refresh(wallet: wallet, showLoading: false)
            }
        }
    }

    func refresh(wallet: WalletEntryRecord, showLoading: Bool) async {
        if showLoading {
            syncInProgressWalletIDs.insert(wallet.id)
        }

        let group = groups.first(where: { $0.id == wallet.groupID })
        let refreshed = await runtimeCoordinator.refresh(
            wallet: wallet,
            group: group,
            cachedState: runtimeState(for: wallet.id)
        )
        upsertRuntimeState(refreshed)
        applyDerivedMetadata(from: refreshed, toWalletID: wallet.id)

        syncInProgressWalletIDs.remove(wallet.id)
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func discoverInternalAccountsIfNeeded(for groupID: UUID? = nil) async {
        let candidateGroups = groups.filter { group in
            guard group.kind == .internalSeed, group.isArchived == false, group.provisioningState == .seedBacked else {
                return false
            }
            return groupID == nil || group.id == groupID
        }

        guard candidateGroups.isEmpty == false else { return }

        var didDiscoverAnyWallet = false

        for group in candidateGroups {
            let existingWallets = wallets.filter { $0.groupID == group.id }
            let discoveredAccounts = await internalAccountDiscoveryService.discoverAccounts(
                in: group,
                existingWallets: existingWallets
            )

            for account in discoveredAccounts {
                guard wallets.contains(where: {
                    $0.groupID == group.id
                        && $0.chain == account.chain
                        && $0.provenanceKind == .internalDerived
                        && $0.accountIndex == account.accountIndex
                }) == false else {
                    continue
                }

                let wallet = WalletEntryRecord(
                    groupID: group.id,
                    chain: account.chain,
                    network: account.network,
                    name: discoveredWalletName(for: account.chain, in: group.id),
                    provenanceKind: .internalDerived,
                    supportsSigning: true,
                    requiresHardwareSigner: false,
                    isWatchOnly: false,
                    provisioningState: .seedBacked,
                    accountIndex: account.accountIndex,
                    derivationTemplate: account.chain == .bitcoin ? .bitcoinBIP84 : .monadEvm,
                    primaryReceiveAddress: account.runtimeState.receiveAddress,
                    secondaryDerivationTemplate: nil,
                    secondaryReceiveAddress: account.runtimeState.secondaryReceiveAddress,
                    createdAt: .now,
                    modifiedAt: .now
                )

                wallets.append(wallet)
                upsertRuntimeState(account.runtimeState.withWalletID(wallet.id))
                didDiscoverAnyWallet = true
            }
        }

        guard didDiscoverAnyWallet else { return }

        runtimeStates = await runtimeCoordinator.seedStatesIfNeeded(
            groups: groups,
            wallets: wallets,
            existingStates: runtimeStates
        )
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func discoveredWalletName(for chain: WalletChain, in groupID: UUID) -> String {
        let count = wallets.filter {
            $0.groupID == groupID && $0.chain == chain && $0.provenanceKind == .internalDerived
        }.count + 1
        return "\(chain.label) \(count)"
    }

    func upsertRuntimeState(_ runtimeState: WalletRuntimeStateRecord) {
        if let index = runtimeStates.firstIndex(where: { $0.walletID == runtimeState.walletID }) {
            runtimeStates[index] = runtimeState
        } else {
            runtimeStates.append(runtimeState)
        }
    }

    func refreshPortfolioOverview() async {
        await portfolioOverview.refresh(
            wallets: wallets,
            groups: groups,
            runtimeStates: runtimeStates
        )
    }

    func applyDerivedMetadata(from runtimeState: WalletRuntimeStateRecord, toWalletID walletID: UUID) {
        guard let index = wallets.firstIndex(where: { $0.id == walletID }) else { return }
        var wallet = wallets[index]
        var didChange = false

        if wallet.primaryReceiveAddress != runtimeState.receiveAddress {
            wallet.primaryReceiveAddress = runtimeState.receiveAddress
            didChange = true
        }

        if wallet.secondaryReceiveAddress != runtimeState.secondaryReceiveAddress {
            wallet.secondaryReceiveAddress = runtimeState.secondaryReceiveAddress
            didChange = true
        }

        if wallet.network == .mainnet, launchConfiguration.testnetEnabled == false {
            // Keep migrated wallets stable until the user explicitly creates debug testnet wallets.
        }

        if didChange {
            wallet.modifiedAt = .now
            wallets[index] = wallet
            persistMetadata()
        }
    }
}
