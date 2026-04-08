//
//  WalletSelectionStore+Routing.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

extension WalletSelectionStore {
    var activeGroups: [CustodyGroupRecord] {
        groups.filter { $0.isArchived == false }
    }

    var activeWallets: [WalletEntryRecord] {
        wallets.filter { wallet in
            wallet.isArchived == false && groups.contains(where: { $0.id == wallet.groupID && $0.isArchived == false })
        }
    }

    var selectedWalletIsActive: Bool {
        guard
            let selectedWalletID,
            let wallet = wallets.first(where: { $0.id == selectedWalletID }),
            let group = groups.first(where: { $0.id == wallet.groupID })
        else {
            return false
        }

        return wallet.isArchived == false && group.isArchived == false
    }

    func backupStatusLabel(for group: CustodyGroupRecord) -> String {
        displayBackupState(for: group).label
    }

    func backupMessage(for group: CustodyGroupRecord) -> String? {
        displayBackupState(for: group).message
    }

    func shouldOfferBackupRetry(for group: CustodyGroupRecord) -> Bool {
        let state = displayBackupState(for: group)
        guard group.kind != .hardware else { return false }
        return state.status == .backupFailed || state.status == .cloudUnavailable
    }

    func isSelected(walletID: UUID) -> Bool {
        selectedWalletID == walletID
    }

    func showOverview() {
        walletNavigationPath.removeAll()
        route = .overview
    }

    func presentSwitcher() {
        switcherState.searchText = ""
        switcherState.selectedSegment = .active
        switcherState.isPresented = true
    }

    func dismissSwitcher() {
        switcherState.isPresented = false
        switcherState.searchText = ""
        switcherState.selectedSegment = .active
    }

    func presentBackupRestore() {
        isPresentingBackupRestore = true
        Task {
            await refreshBackupState(performRestore: false)
        }
    }

    func presentSettings() {
        isPresentingSettings = true
    }

    func dismissSettings() {
        isPresentingSettings = false
    }

    func dismissBackupRestore() {
        isPresentingBackupRestore = false
    }

    func presentSendComposer() {
        guard canSendSelectedWallet else { return }
        sendComposer.reset()
        sendComposer.isPresented = true
    }

    func dismissSendComposer() {
        sendComposer.isPresented = false
    }

    func presentCreationFromEmptyState() {
        creationCoordinator.begin(entryPoint: .emptyState)
        isPresentingRootCreation = true
    }

    func presentCreationFromSwitcher() {
        creationCoordinator.begin(entryPoint: .switcher)
        switcherState.isPresentingCreation = true
    }

    func dismissRootCreation() {
        isPresentingRootCreation = false
    }

    func dismissSwitcherCreation() {
        switcherState.isPresentingCreation = false
    }

    func openWalletFromOverview(_ id: UUID) {
        selectWallet(id: id, navigateToWallet: true)
    }

    func selectWallet(id: UUID, navigateToWallet: Bool = true) {
        guard activeWallets.contains(where: { $0.id == id }) else { return }

        let now = Date()
        selectedWalletID = id
        selectionModifiedAt = now
        switcherState.isPresented = false
        if navigateToWallet {
            walletNavigationPath = [id]
            route = .wallet(id)
        }

        for index in wallets.indices where wallets[index].id == id {
            wallets[index].lastOpenedAt = now
            wallets[index].modifiedAt = now
        }

        if let groupID = wallets.first(where: { $0.id == id })?.groupID {
            for index in groups.indices where groups[index].id == groupID {
                groups[index].lastOpenedAt = now
                groups[index].modifiedAt = now
            }
        }

        persistMetadata()
        scheduleRefreshes()
    }

    func syncNavigationState() {
        if let currentWalletID = walletNavigationPath.last {
            route = .wallet(currentWalletID)
            if wallets.contains(where: { $0.id == currentWalletID }) {
                selectedWalletID = currentWalletID
            }
        } else {
            route = .overview
        }
    }

    func makeSections(includeArchived: Bool) -> [GroupSection] {
        let query = switcherState.searchText.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase

        return orderedGroups(includeArchived: includeArchived).compactMap { group in
            let allWallets = orderedWallets(in: group, includeArchived: includeArchived)
            let groupAllowsEmptySection = includeArchived ? group.isArchived : true
            guard !allWallets.isEmpty || groupAllowsEmptySection else { return nil }

            if query.isEmpty {
                return GroupSection(group: group, wallets: allWallets)
            }

            let groupMatches = [group.name, group.kind.label, group.detailLabel ?? "", backupStatusLabel(for: group)]
                .joined(separator: " ")
                .localizedLowercase
                .contains(query)

            let filteredWallets = allWallets.filter { wallet in
                let searchable = [wallet.name, wallet.chain.label, wallet.chain.shortLabel, group.kind.label]
                    .joined(separator: " ")
                    .localizedLowercase
                return groupMatches || searchable.contains(query)
            }

            guard groupMatches || !filteredWallets.isEmpty else { return nil }
            let sectionWallets = groupMatches ? allWallets : filteredWallets
            guard !sectionWallets.isEmpty || groupAllowsEmptySection else { return nil }
            return GroupSection(group: group, wallets: sectionWallets)
        }
    }

    func orderedGroups(includeArchived: Bool) -> [CustodyGroupRecord] {
        let selectedGroupID = selectedGroup?.id
        let candidateGroups = groups.filter { group in
            if includeArchived {
                return group.isArchived || wallets.contains(where: { $0.groupID == group.id && $0.isArchived })
            }
            return group.isArchived == false
        }

        return candidateGroups.sorted { lhs, rhs in
            switch (lhs.id == selectedGroupID, rhs.id == selectedGroupID) {
            case (true, false):
                return true
            case (false, true):
                return false
            default:
                return lhs.createdAt < rhs.createdAt
            }
        }
    }

    func orderedWallets(in group: CustodyGroupRecord, includeArchived: Bool) -> [WalletEntryRecord] {
        wallets.filter { wallet in
            wallet.groupID == group.id && wallet.isArchived == includeArchived
        }
        .sorted { lhs, rhs in
            switch (lhs.lastOpenedAt, rhs.lastOpenedAt) {
            case let (lhsDate?, rhsDate?) where lhsDate != rhsDate:
                return lhsDate > rhsDate
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            default:
                return lhs.createdAt < rhs.createdAt
            }
        }
    }

    func restoreSelectionOrPresentCreation() {
        selectedWalletID = resolvedSelectedWalletID(preferred: selectedWalletID)

        if selectedWalletID == nil {
            if groups.isEmpty && wallets.isEmpty {
                presentCreationFromEmptyState()
            }
            walletNavigationPath.removeAll()
            route = .overview
            return
        }

        selectWallet(id: selectedWalletID!, navigateToWallet: false)
        walletNavigationPath.removeAll()
        route = .overview
    }

    func resolvedSelectedWalletID(preferred: UUID?) -> UUID? {
        if let preferred, activeWallets.contains(where: { $0.id == preferred }) {
            return preferred
        }

        return orderedGroups(includeArchived: false)
            .flatMap { orderedWallets(in: $0, includeArchived: false) }
            .first?.id
    }

    func reconcileSelectionAfterMutation() {
        let previousSelection = selectedWalletID
        let resolvedSelection = resolvedSelectedWalletID(preferred: previousSelection)

        if resolvedSelection != previousSelection {
            selectedWalletID = resolvedSelection
            selectionModifiedAt = Date()
        }

        guard let resolvedSelection else {
            walletNavigationPath.removeAll()
            route = .overview
            return
        }

        if walletNavigationPath.isEmpty {
            route = .overview
        } else {
            walletNavigationPath = [resolvedSelection]
            route = .wallet(resolvedSelection)
        }
    }
}
