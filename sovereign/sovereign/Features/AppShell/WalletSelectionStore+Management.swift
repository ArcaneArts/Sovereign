//
//  WalletSelectionStore+Management.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

extension WalletSelectionStore {
    func renameGroup(_ groupID: UUID, to proposedName: String) async {
        let normalized = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        guard groups[index].name != normalized else { return }

        groups[index].name = normalized
        groups[index].modifiedAt = Date()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func renameWallet(_ walletID: UUID, to proposedName: String) async {
        let normalized = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, let index = wallets.firstIndex(where: { $0.id == walletID }) else { return }
        guard wallets[index].name != normalized else { return }

        wallets[index].name = normalized
        wallets[index].modifiedAt = Date()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func archiveGroup(_ groupID: UUID) async {
        let now = Date()
        guard let groupIndex = groups.firstIndex(where: { $0.id == groupID }) else { return }

        groups[groupIndex].isArchived = true
        groups[groupIndex].archivedAt = now
        groups[groupIndex].modifiedAt = now

        for index in wallets.indices where wallets[index].groupID == groupID {
            wallets[index].isArchived = true
            wallets[index].archivedAt = now
            wallets[index].modifiedAt = now
        }

        reconcileSelectionAfterMutation()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func restoreGroup(_ groupID: UUID) async {
        let now = Date()
        guard let groupIndex = groups.firstIndex(where: { $0.id == groupID }) else { return }

        groups[groupIndex].isArchived = false
        groups[groupIndex].archivedAt = nil
        groups[groupIndex].modifiedAt = now

        for index in wallets.indices where wallets[index].groupID == groupID {
            wallets[index].isArchived = false
            wallets[index].archivedAt = nil
            wallets[index].modifiedAt = now
        }

        reconcileSelectionAfterMutation()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func archiveWallet(_ walletID: UUID) async {
        let now = Date()
        guard let walletIndex = wallets.firstIndex(where: { $0.id == walletID }) else { return }

        wallets[walletIndex].isArchived = true
        wallets[walletIndex].archivedAt = now
        wallets[walletIndex].modifiedAt = now

        let groupID = wallets[walletIndex].groupID
        if
            let groupIndex = groups.firstIndex(where: { $0.id == groupID }),
            wallets.filter({ $0.groupID == groupID }).allSatisfy(\.isArchived)
        {
            groups[groupIndex].isArchived = true
            groups[groupIndex].archivedAt = now
            groups[groupIndex].modifiedAt = now
        }

        reconcileSelectionAfterMutation()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func restoreWallet(_ walletID: UUID) async {
        let now = Date()
        guard let walletIndex = wallets.firstIndex(where: { $0.id == walletID }) else { return }

        wallets[walletIndex].isArchived = false
        wallets[walletIndex].archivedAt = nil
        wallets[walletIndex].modifiedAt = now

        if let groupIndex = groups.firstIndex(where: { $0.id == wallets[walletIndex].groupID }) {
            groups[groupIndex].isArchived = false
            groups[groupIndex].archivedAt = nil
            groups[groupIndex].modifiedAt = now
        }

        reconcileSelectionAfterMutation()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func retryBackup(for groupID: UUID) async {
        guard let groupIndex = groups.firstIndex(where: { $0.id == groupID }) else { return }
        let group = groups[groupIndex]
        let result = await backupRestoreService.retryBackup(for: group, wallets: wallets)
        cloudBackupAvailability = result.availability
        if result.availability.status == .available {
            groups[groupIndex].backupState = result.state
        }
        groups[groupIndex].modifiedAt = Date()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func permanentlyDeleteWallet(_ walletID: UUID) async throws {
        guard let wallet = wallets.first(where: { $0.id == walletID }), wallet.isArchived else { return }

        if let secretID = wallet.importedSecretID {
            try await importedSecretRepository.deleteSecret(for: secretID)
        }

        wallets.removeAll(where: { $0.id == walletID })
        runtimeStates.removeAll(where: { $0.walletID == walletID })

        let remainingWallets = wallets.filter { $0.groupID == wallet.groupID }
        if remainingWallets.isEmpty, let groupIndex = groups.firstIndex(where: { $0.id == wallet.groupID }) {
            groups[groupIndex].isArchived = true
            groups[groupIndex].archivedAt = groups[groupIndex].archivedAt ?? Date()
            groups[groupIndex].modifiedAt = Date()
        } else if let groupIndex = groups.firstIndex(where: { $0.id == wallet.groupID }) {
            groups[groupIndex].backupState = resolvedBackupStateAfterWalletDeletion(for: groups[groupIndex])
            groups[groupIndex].modifiedAt = Date()
        }

        reconcileSelectionAfterMutation()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func permanentlyDeleteGroup(_ groupID: UUID) async throws {
        guard let group = groups.first(where: { $0.id == groupID }), group.isArchived else { return }
        let childWallets = wallets.filter { $0.groupID == groupID }

        switch group.kind {
        case .internalSeed:
            try await seedVaultRepository.deleteVault(for: groupID)
        case .imported:
            for secretID in childWallets.compactMap(\.importedSecretID) {
                try await importedSecretRepository.deleteSecret(for: secretID)
            }
        case .hardware:
            break
        }

        let childWalletIDs = Set(childWallets.map(\.id))
        wallets.removeAll(where: { $0.groupID == groupID })
        runtimeStates.removeAll(where: { childWalletIDs.contains($0.walletID) })
        groups.removeAll(where: { $0.id == groupID })

        reconcileSelectionAfterMutation()
        persistMetadata()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    func resolvedBackupStateAfterCreation(
        for group: CustodyGroupRecord,
        latestState: GroupBackupState
    ) -> GroupBackupState {
        switch group.kind {
        case .hardware:
            return GroupBackupState(status: .notApplicable)
        case .internalSeed:
            return latestState
        case .imported:
            let importedWalletCount = wallets.filter { $0.groupID == group.id && $0.importedSecretID != nil }.count
            if importedWalletCount <= 1 {
                return latestState
            }
            return aggregatedImportedBackupState(for: [group.backupState, latestState])
        }
    }

    func resolvedBackupStateAfterWalletDeletion(for group: CustodyGroupRecord) -> GroupBackupState {
        switch group.kind {
        case .hardware:
            return GroupBackupState(status: .notApplicable)
        case .internalSeed:
            return group.backupState
        case .imported:
            let remainingImportedWallets = wallets.filter { $0.groupID == group.id && $0.importedSecretID != nil }
            return remainingImportedWallets.isEmpty ? GroupBackupState(status: .pendingBackup) : group.backupState
        }
    }

    func aggregatedImportedBackupState(for states: [GroupBackupState]) -> GroupBackupState {
        let filtered = states.filter { $0.status != .notApplicable }
        guard filtered.isEmpty == false else { return GroupBackupState(status: .pendingBackup) }

        let lastAttemptedAt = filtered.compactMap(\.lastAttemptedAt).max()
        let lastSuccessfulAt = filtered.compactMap(\.lastSuccessfulAt).max()

        if filtered.contains(where: { $0.status == .backupFailed }) {
            return GroupBackupState(
                status: .backupFailed,
                message: "One or more imported keys failed to back up.",
                recoveryHint: "Retry backup when iCloud is available.",
                lastAttemptedAt: lastAttemptedAt,
                lastSuccessfulAt: lastSuccessfulAt
            )
        }

        if filtered.allSatisfy({ $0.status == .backedUp }) {
            return GroupBackupState(
                status: .backedUp,
                lastAttemptedAt: lastAttemptedAt,
                lastSuccessfulAt: lastSuccessfulAt
            )
        }

        return GroupBackupState(
            status: .pendingBackup,
            message: "Some imported keys still need an iCloud backup.",
            lastAttemptedAt: lastAttemptedAt,
            lastSuccessfulAt: lastSuccessfulAt
        )
    }

    func displayBackupState(for group: CustodyGroupRecord) -> GroupBackupState {
        backupRestoreService.presentableState(
            for: group,
            availability: cloudBackupAvailability,
            isRestoring: restoringBackupGroupIDs.contains(group.id)
        )
    }
}
