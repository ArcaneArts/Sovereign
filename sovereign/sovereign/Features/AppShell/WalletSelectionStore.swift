//
//  WalletSelectionStore.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation
import Observation

@MainActor
@Observable
final class WalletSwitcherState {
    var isPresented = false
    var isPresentingCreation = false
    var searchText = ""
}

@MainActor
@Observable
final class WalletSendComposer {
    var isPresented = false
    var recipient = ""
    var amountText = ""
    var useMaxAmount = false
    var feeTier: SendFeeTier = .standard
    var quote: WalletSendQuote?
    var errorMessage: String?
    var isPreparing = false
    var isSending = false

    func reset() {
        recipient = ""
        amountText = ""
        useMaxAmount = false
        feeTier = .standard
        quote = nil
        errorMessage = nil
        isPreparing = false
        isSending = false
    }
}

@MainActor
@Observable
final class WalletSelectionStore {
    struct GroupSection: Identifiable {
        let group: CustodyGroupRecord
        let wallets: [WalletEntryRecord]

        var id: UUID { group.id }
    }

    private struct SelectedSendRequest {
        let wallet: WalletEntryRecord
        let group: CustodyGroupRecord
        let runtimeState: WalletRuntimeStateRecord?
        let recipient: String
        let amountAtomic: String?
        let useMaxAmount: Bool
        let feeTier: SendFeeTier
    }

    private let repository: WalletMetadataRepository
    private let backupRestoreService: BackupRestoreService
    private let seedVaultRepository: SeedVaultRepository
    private let importedSecretRepository: ImportedSecretRepository
    private let runtimeCoordinator: WalletRuntimeCoordinator
    private let sendService: WalletSendService
    private let marketPriceService: MarketPriceService
    private let launchConfiguration: AppLaunchConfiguration
    private let authenticator: any DeviceAuthenticating

    let derivationService: InternalWalletDerivationService
    let portfolioOverview: PortfolioOverviewStore

    var switcherState = WalletSwitcherState()
    var sendComposer = WalletSendComposer()
    var creationCoordinator = WalletCreationCoordinator()
    var groups: [CustodyGroupRecord] = []
    var wallets: [WalletEntryRecord] = []
    var selectedWalletID: UUID?
    var selectionModifiedAt: Date = .distantPast
    var runtimeStates: [WalletRuntimeStateRecord] = []
    var isPresentingRootCreation = false
    var isStarted = false
    var syncInProgressWalletIDs: Set<UUID> = []
    var route: AppRoute = .overview
    var walletNavigationPath: [UUID] = []
    var isPresentingBackupRestore = false
    var cloudBackupAvailability = CloudBackupAvailabilityState.unavailable
    var restoringBackupGroupIDs: Set<UUID> = []
    var isRestoringFromBackup = false

    @ObservationIgnored private var selectedSyncTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundSyncTask: Task<Void, Never>?

    init(
        repository: WalletMetadataRepository,
        backupRestoreService: BackupRestoreService,
        seedVaultRepository: SeedVaultRepository,
        importedSecretRepository: ImportedSecretRepository,
        derivationService: InternalWalletDerivationService,
        runtimeCoordinator: WalletRuntimeCoordinator,
        sendService: WalletSendService,
        marketPriceService: MarketPriceService,
        portfolioOverview: PortfolioOverviewStore,
        launchConfiguration: AppLaunchConfiguration,
        authenticator: any DeviceAuthenticating
    ) {
        self.repository = repository
        self.backupRestoreService = backupRestoreService
        self.seedVaultRepository = seedVaultRepository
        self.importedSecretRepository = importedSecretRepository
        self.derivationService = derivationService
        self.runtimeCoordinator = runtimeCoordinator
        self.sendService = sendService
        self.marketPriceService = marketPriceService
        self.portfolioOverview = portfolioOverview
        self.launchConfiguration = launchConfiguration
        self.authenticator = authenticator
    }

    static func live() -> WalletSelectionStore {
        WalletStoreFactory.makeLive()
    }

    var selectedWallet: WalletEntryRecord? {
        guard let selectedWalletID else { return nil }
        return wallets.first(where: { $0.id == selectedWalletID })
    }

    var selectedGroup: CustodyGroupRecord? {
        guard let selectedWallet else { return nil }
        return groups.first(where: { $0.id == selectedWallet.groupID })
    }

    var selectedRuntimeState: WalletRuntimeStateRecord? {
        guard let selectedWalletID else { return nil }
        return runtimeStates.first(where: { $0.walletID == selectedWalletID })
    }

    var selectedWalletValueSeries: WalletValueSeries? {
        guard let selectedWalletID else { return nil }
        return portfolioOverview.series(for: selectedWalletID)
    }

    var canSendSelectedWallet: Bool {
        guard let wallet = selectedWallet, let group = selectedGroup else { return false }
        guard wallet.isArchived == false, group.isArchived == false else { return false }
        return wallet.isLiveProvisioned && wallet.supportsSigning && !wallet.requiresHardwareSigner && !wallet.isWatchOnly
    }

    var visibleSections: [GroupSection] {
        makeSections(includeArchived: false)
    }

    var archivedSections: [GroupSection] {
        makeSections(includeArchived: true)
    }

    var hasArchivedSections: Bool {
        archivedSections.isEmpty == false
    }

    var hasAnyActiveWallets: Bool {
        activeWallets.isEmpty == false
    }

    var hasAnyActiveGroups: Bool {
        activeGroups.isEmpty == false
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

    private func makeSections(includeArchived: Bool) -> [GroupSection] {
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

    func start() async {
        guard !isStarted else { return }
        isStarted = true

        await marketPriceService.start(resetIfRequested: launchConfiguration.resetLocalStore)
        await seedVaultRepository.start(resetIfRequested: launchConfiguration.resetLocalStore)
        await importedSecretRepository.start(resetIfRequested: launchConfiguration.resetLocalStore)

        var localState = await repository.loadLocalState(resetIfRequested: launchConfiguration.resetLocalStore)
        await applyLocalState(localState)

        if launchConfiguration.cloudSyncEnabled {
            let mergedMetadata = await repository.synchronize(localState: currentSnapshot)
            localState.metadata = mergedMetadata
            await applyLocalState(localState)
        }

        await refreshBackupState(performRestore: true)
        restoreSelectionOrPresentCreation()
        await refreshPortfolioOverview()
        scheduleRefreshes()
    }

    func appDidBecomeActive() async {
        guard isStarted else { return }

        if launchConfiguration.cloudSyncEnabled {
            let mergedMetadata = await repository.synchronize(localState: currentSnapshot)
            groups = mergedMetadata.groups
            wallets = mergedMetadata.wallets
            selectedWalletID = mergedMetadata.selection.selectedWalletID
            selectionModifiedAt = mergedMetadata.selection.modifiedAt
            await ensureRuntimeStates()
            if selectedWallet == nil || selectedWalletIsActive == false {
                restoreSelectionOrPresentCreation()
            }
            await persistLocalOnly()
        }

        await refreshBackupState(performRestore: true)
        scheduleRefreshes()
        await refreshPortfolioOverview()
    }

    func showOverview() {
        walletNavigationPath.removeAll()
        route = .overview
    }

    func presentSwitcher() {
        switcherState.searchText = ""
        switcherState.isPresented = true
    }

    func dismissSwitcher() {
        switcherState.isPresented = false
        switcherState.searchText = ""
    }

    func presentBackupRestore() {
        isPresentingBackupRestore = true
        Task {
            await refreshBackupState(performRestore: false)
        }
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

    func createWalletFromDraft() async -> Bool {
        guard let action = creationCoordinator.action else { return false }
        let now = Date()

        if action == .newInternal {
            guard let seedSourceMode = creationCoordinator.seedSourceMode else { return false }
            switch seedSourceMode {
            case .createNew:
                guard creationCoordinator.didConfirmGeneratedPhrase else { return false }
            case .importPhrase:
                guard derivationService.validateMnemonicPhrase(creationCoordinator.importedMnemonicPhrase) else {
                    return false
                }
            }
        }

        if action.targetGroupKind == .imported {
            let importNetwork = resolvedCreationNetwork(for: creationCoordinator)
            guard creationCoordinator.isValidImportedSecret(using: derivationService, network: importNetwork) else {
                return false
            }
        }

        var newGroupBackupState = action.targetGroupKind == .hardware
            ? GroupBackupState(status: .notApplicable)
            : GroupBackupState(status: .pendingBackup)
        let group: CustodyGroupRecord
        if action.requiresNewGroup {
            let groupProvisioningState: ProvisioningState = switch action.targetGroupKind {
            case .internalSeed:
                .seedBacked
            case .imported:
                .importedBacked
            case .hardware:
                .stub
            }
            group = CustodyGroupRecord(
                name: creationCoordinator.groupName.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: action.targetGroupKind,
                detailLabel: normalizedDetailLabel(for: action),
                provisioningState: groupProvisioningState,
                backupState: newGroupBackupState,
                createdAt: now,
                lastOpenedAt: now,
                modifiedAt: now
            )
            groups.append(group)
        } else if
            let existingGroupID = creationCoordinator.existingGroupID,
            let existingGroup = groups.first(where: { $0.id == existingGroupID })
        {
            group = existingGroup
        } else {
            return false
        }

        let accountIndex = nextAccountIndex(for: action, in: group)
        let walletName = normalizedWalletName(for: action, in: group)
        let network = resolvedNetwork(for: action, in: group)

        var derivedWalletMetadata: DerivedWalletMetadata?
        var importedSecretRecord: ImportedSecretRecord?
        if action.targetGroupKind == .internalSeed {
            let mnemonicPhrase: String
            if action.requiresNewGroup {
                mnemonicPhrase = normalizedMnemonicPhrase()
                do {
                    newGroupBackupState = try await seedVaultRepository.storeMnemonic(mnemonicPhrase, for: group.id)
                } catch {
                    groups.removeAll(where: { $0.id == group.id })
                    return false
                }
            } else {
                let storedMnemonic = try? await seedVaultRepository.loadMnemonic(for: group.id)
                guard let resolvedMnemonic = storedMnemonic ?? nil else {
                    return false
                }
                mnemonicPhrase = resolvedMnemonic
            }

            guard let metadata = try? derivationService.deriveWalletMetadata(
                mnemonicPhrase: mnemonicPhrase,
                chain: creationCoordinator.chain,
                accountIndex: accountIndex,
                network: network
            ) else {
                if action.requiresNewGroup {
                    groups.removeAll(where: { $0.id == group.id })
                }
                return false
            }
            derivedWalletMetadata = metadata
        } else if action.targetGroupKind == .imported {
            let trimmedSecret = creationCoordinator.importedSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                switch creationCoordinator.chain {
                case .bitcoin:
                    let importedKeyMaterial = try derivationService.deriveImportedBitcoinKeyMaterial(
                        wif: trimmedSecret,
                        network: network
                    )
                    derivedWalletMetadata = DerivedWalletMetadata(
                        activeTemplate: .bitcoinBIP84,
                        primaryReceiveAddress: importedKeyMaterial.address,
                        secondaryTemplate: nil,
                        secondaryReceiveAddress: nil
                    )
                    importedSecretRecord = ImportedSecretRecord(
                        id: UUID(),
                        chain: .bitcoin,
                        network: network,
                        normalizedSecret: trimmedSecret,
                        fingerprint: importedKeyMaterial.address,
                        createdAt: now,
                        modifiedAt: now
                    )
                case .monad:
                    let importedAccount = try derivationService.deriveImportedMonadAccount(privateKeyHex: trimmedSecret)
                    let normalizedPrivateKey = "0x" + importedAccount.privateKey.map { String(format: "%02x", $0) }.joined()
                    derivedWalletMetadata = DerivedWalletMetadata(
                        activeTemplate: .monadEvm,
                        primaryReceiveAddress: importedAccount.address,
                        secondaryTemplate: nil,
                        secondaryReceiveAddress: nil
                    )
                    importedSecretRecord = ImportedSecretRecord(
                        id: UUID(),
                        chain: .monad,
                        network: network,
                        normalizedSecret: normalizedPrivateKey,
                        fingerprint: importedAccount.address,
                        createdAt: now,
                        modifiedAt: now
                    )
                }

                if let importedSecretRecord {
                    newGroupBackupState = try await importedSecretRepository.storeSecret(importedSecretRecord)
                }
            } catch {
                if action.requiresNewGroup {
                    groups.removeAll(where: { $0.id == group.id })
                }
                return false
            }
        }

        let provisioningState: ProvisioningState = switch action.targetGroupKind {
        case .internalSeed:
            .seedBacked
        case .imported:
            .importedBacked
        case .hardware:
            .stub
        }
        let wallet = WalletEntryRecord(
            groupID: group.id,
            chain: creationCoordinator.chain,
            network: network,
            name: walletName,
            provenanceKind: provenance(for: action),
            supportsSigning: action.targetGroupKind != .hardware,
            requiresHardwareSigner: action.targetGroupKind == .hardware,
            isWatchOnly: action.targetGroupKind == .hardware,
            provisioningState: provisioningState,
            importedSecretID: importedSecretRecord?.id,
            accountIndex: action.targetGroupKind == .internalSeed ? accountIndex : nil,
            derivationTemplate: derivedWalletMetadata?.activeTemplate,
            primaryReceiveAddress: derivedWalletMetadata?.primaryReceiveAddress,
            secondaryDerivationTemplate: derivedWalletMetadata?.secondaryTemplate,
            secondaryReceiveAddress: derivedWalletMetadata?.secondaryReceiveAddress,
            createdAt: now,
            lastOpenedAt: now,
            modifiedAt: now
        )

        wallets.append(wallet)
        selectedWalletID = wallet.id
        selectionModifiedAt = now

        if let groupIndex = groups.firstIndex(where: { $0.id == group.id }) {
            groups[groupIndex].lastOpenedAt = now
            groups[groupIndex].modifiedAt = now
            groups[groupIndex].provisioningState = provisioningState
            groups[groupIndex].backupState = resolvedBackupStateAfterCreation(
                for: groups[groupIndex],
                latestState: newGroupBackupState
            )
            if groups[groupIndex].detailLabel == nil {
                groups[groupIndex].detailLabel = normalizedDetailLabel(for: action)
            }
        }

        runtimeStates = await runtimeCoordinator.seedStatesIfNeeded(
            groups: groups,
            wallets: wallets,
            existingStates: runtimeStates
        )

        if let derivedWalletMetadata {
            upsertRuntimeState(
                WalletRuntimeStateRecord(
                    walletID: wallet.id,
                    receiveAddress: derivedWalletMetadata.primaryReceiveAddress,
                    secondaryReceiveAddress: derivedWalletMetadata.secondaryReceiveAddress,
                    receiveAddressStatus: .ready,
                    balanceStatus: .loading,
                    activityStatus: .loading,
                    lastDerivedAt: now
                )
            )
        }

        persistMetadata()
        await persistLocalOnly()

        if creationCoordinator.entryPoint == .emptyState {
            dismissRootCreation()
        } else {
            dismissSwitcherCreation()
            dismissSwitcher()
        }

        walletNavigationPath = [wallet.id]
        route = .wallet(wallet.id)
        scheduleRefreshes()
        await refreshPortfolioOverview()
        return true
    }

    func quickStatusText(for wallet: WalletEntryRecord) -> String {
        if wallet.isArchived {
            return "Archived"
        }

        guard let runtimeState = runtimeState(for: wallet.id) else {
            return wallet.isLiveProvisioned ? "Syncing" : "Not provisioned"
        }

        switch runtimeState.balanceStatus {
        case .synced:
            if let balance = runtimeState.balanceSnapshot {
                return formattedAtomic(
                    balance.confirmedAtomic,
                    chain: wallet.chain,
                    symbol: wallet.chain.shortLabel
                )
            }
            return "Synced"
        case .loading:
            return "Syncing"
        case .historyUnavailable:
            return "Balance ready"
        case .failed:
            return "Sync failed"
        case .unavailable:
            return "Unavailable"
        case .notProvisioned:
            return "Not provisioned"
        }
    }

    func isSyncing(walletID: UUID) -> Bool {
        syncInProgressWalletIDs.contains(walletID)
    }

    func runtimeState(for walletID: UUID) -> WalletRuntimeStateRecord? {
        runtimeStates.first(where: { $0.walletID == walletID })
    }

    func formattedPrimaryBalance(for wallet: WalletEntryRecord, runtimeState: WalletRuntimeStateRecord?) -> String {
        guard let balance = runtimeState?.balanceSnapshot else {
            return "--"
        }
        return formattedAtomic(balance.confirmedAtomic, chain: wallet.chain, symbol: wallet.chain.assetSymbol)
    }

    func formattedPendingBalance(for wallet: WalletEntryRecord, runtimeState: WalletRuntimeStateRecord?) -> String? {
        guard
            let balance = runtimeState?.balanceSnapshot,
            ChainAmount.compareAtomic(balance.pendingAtomic, "0") == .orderedDescending
        else {
            return nil
        }

        return formattedAtomic(balance.pendingAtomic, chain: wallet.chain, symbol: wallet.chain.assetSymbol)
    }

    func formattedActivityAmount(_ amountAtomic: String?, for chain: WalletChain) -> String? {
        guard let amountAtomic else { return nil }
        return formattedAtomic(amountAtomic, chain: chain, symbol: chain.assetSymbol)
    }

    func prepareSendQuote() async {
        sendComposer.errorMessage = nil
        sendComposer.quote = nil
        sendComposer.isPreparing = true

        do {
            guard let request = try makeSelectedSendRequest() else { return }
            let quote = try await sendService.prepareQuote(
                wallet: request.wallet,
                group: request.group,
                runtimeState: request.runtimeState,
                recipient: request.recipient,
                amountAtomic: request.amountAtomic,
                useMaxAmount: request.useMaxAmount,
                feeTier: request.feeTier
            )
            sendComposer.quote = quote
        } catch {
            sendComposer.errorMessage = error.localizedDescription
        }

        sendComposer.isPreparing = false
    }

    func submitSend() async {
        sendComposer.errorMessage = nil
        sendComposer.isSending = true

        do {
            guard let request = try makeSelectedSendRequest() else { return }
            let result = try await sendService.send(
                wallet: request.wallet,
                group: request.group,
                runtimeState: request.runtimeState,
                recipient: request.recipient,
                amountAtomic: request.amountAtomic,
                useMaxAmount: request.useMaxAmount,
                feeTier: request.feeTier
            )

            if var state = selectedRuntimeState {
                state.activity.insert(result.activityRecord, at: 0)
                state.sendState = .idle
                state.lastSendErrorDescription = nil
                if request.wallet.chain == .monad, let nonceHex = state.monadNextNonceHex {
                    let nextDecimal = ChainAmount.addAtomic(ChainAmount.decimalString(fromHexString: nonceHex), "1")
                    state.monadNextNonceHex = ChainAmount.hexString(fromDecimalString: nextDecimal)
                }
                upsertRuntimeState(state)
            }

            sendComposer.reset()
            sendComposer.isPresented = false
            scheduleRefreshes()
        } catch {
            sendComposer.errorMessage = error.localizedDescription
        }

        sendComposer.isSending = false
    }

    func revealRecoveryPhraseForSelectedWallet() async -> String? {
        guard let selectedGroup, selectedGroup.kind == .internalSeed else {
            return nil
        }

        return try? await seedVaultRepository.revealMnemonic(
            for: selectedGroup.id,
            authenticator: authenticator
        )
    }

    func revealImportedSecretForSelectedWallet() async -> String? {
        guard
            let selectedWallet,
            let selectedGroup,
            selectedGroup.kind == .imported,
            let secretID = selectedWallet.importedSecretID
        else {
            return nil
        }

        let record = try? await importedSecretRepository.revealSecret(
            for: secretID,
            authenticator: authenticator
        )
        return record?.normalizedSecret
    }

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

    func resolvedCreationNetwork(for coordinator: WalletCreationCoordinator) -> WalletNetwork {
        if
            coordinator.action?.requiresNewGroup == false,
            let existingGroupID = coordinator.existingGroupID,
            let existingGroup = groups.first(where: { $0.id == existingGroupID })
        {
            return resolvedNetwork(for: coordinator.action!, in: existingGroup)
        }

        return launchConfiguration.defaultNetwork
    }

    private var activeGroups: [CustodyGroupRecord] {
        groups.filter { $0.isArchived == false }
    }

    private var activeWallets: [WalletEntryRecord] {
        wallets.filter { wallet in
            wallet.isArchived == false && groups.contains(where: { $0.id == wallet.groupID && $0.isArchived == false })
        }
    }

    private func orderedGroups(includeArchived: Bool) -> [CustodyGroupRecord] {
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

    private func orderedWallets(in group: CustodyGroupRecord, includeArchived: Bool) -> [WalletEntryRecord] {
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

    private func restoreSelectionOrPresentCreation() {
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

    private func resolvedSelectedWalletID(preferred: UUID?) -> UUID? {
        if let preferred, activeWallets.contains(where: { $0.id == preferred }) {
            return preferred
        }

        return orderedGroups(includeArchived: false)
            .flatMap { orderedWallets(in: $0, includeArchived: false) }
            .first?.id
    }

    private var selectedWalletIsActive: Bool {
        guard
            let selectedWalletID,
            let wallet = wallets.first(where: { $0.id == selectedWalletID }),
            let group = groups.first(where: { $0.id == wallet.groupID })
        else {
            return false
        }

        return wallet.isArchived == false && group.isArchived == false
    }

    private func reconcileSelectionAfterMutation() {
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

    private func resolvedBackupStateAfterCreation(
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

    private func resolvedBackupStateAfterWalletDeletion(for group: CustodyGroupRecord) -> GroupBackupState {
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

    private func aggregatedImportedBackupState(for states: [GroupBackupState]) -> GroupBackupState {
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

    private var currentMetadataSnapshot: WalletMetadataSnapshot {
        WalletMetadataSnapshot(
            groups: groups,
            wallets: wallets,
            selection: WalletSelectionRecord(selectedWalletID: selectedWalletID, modifiedAt: selectionModifiedAt)
        )
    }

    private var currentSnapshot: LocalAppSnapshot {
        LocalAppSnapshot(metadata: currentMetadataSnapshot, runtimeStates: runtimeStates)
    }

    private func persistMetadata() {
        let snapshot = currentSnapshot
        Task {
            await repository.saveLocalState(snapshot)
            await repository.pushMetadata(snapshot.metadata)
        }
    }

    private func persistLocalOnly() async {
        await repository.saveLocalState(currentSnapshot)
    }

    private func makeSelectedSendRequest() throws -> SelectedSendRequest? {
        guard let wallet = selectedWallet, let group = selectedGroup else { return nil }

        let amountAtomic = sendComposer.useMaxAmount
            ? nil
            : try ChainAmount.parseUserEnteredAmount(sendComposer.amountText, decimals: wallet.chain.decimals)

        return SelectedSendRequest(
            wallet: wallet,
            group: group,
            runtimeState: selectedRuntimeState,
            recipient: sendComposer.recipient,
            amountAtomic: amountAtomic,
            useMaxAmount: sendComposer.useMaxAmount,
            feeTier: sendComposer.feeTier
        )
    }

    private func applyLocalState(_ localState: LocalAppSnapshot) async {
        groups = localState.metadata.groups
        wallets = localState.metadata.wallets
        selectedWalletID = localState.metadata.selection.selectedWalletID
        selectionModifiedAt = localState.metadata.selection.modifiedAt
        runtimeStates = localState.runtimeStates
        await ensureRuntimeStates()
        await persistLocalOnly()
        await refreshPortfolioOverview()
    }

    private func ensureRuntimeStates() async {
        runtimeStates = await runtimeCoordinator.seedStatesIfNeeded(
            groups: groups,
            wallets: wallets,
            existingStates: runtimeStates
        )
    }

    private func refreshBackupState(performRestore: Bool) async {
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

    func displayBackupState(for group: CustodyGroupRecord) -> GroupBackupState {
        backupRestoreService.presentableState(
            for: group,
            availability: cloudBackupAvailability,
            isRestoring: restoringBackupGroupIDs.contains(group.id)
        )
    }

    private func applyBackupStates(_ states: [UUID: GroupBackupState]) {
        for index in groups.indices {
            guard let updatedState = states[groups[index].id], updatedState.status != .cloudUnavailable else { continue }
            groups[index].backupState = updatedState
        }
    }

    private func scheduleRefreshes() {
        selectedSyncTask?.cancel()
        backgroundSyncTask?.cancel()

        guard let selectedWallet, selectedWalletIsActive else { return }

        selectedSyncTask = Task { [weak self] in
            await self?.refresh(wallet: selectedWallet, showLoading: true)
        }

        let backgroundWallets = activeWallets.filter { $0.id != selectedWallet.id }
        backgroundSyncTask = Task { [weak self] in
            for (index, wallet) in backgroundWallets.enumerated() {
                try? await Task.sleep(for: .milliseconds(250 * (index + 1)))
                guard !Task.isCancelled else { return }
                await self?.refresh(wallet: wallet, showLoading: false)
            }
        }
    }

    private func refresh(wallet: WalletEntryRecord, showLoading: Bool) async {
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

    private func resolvedNetwork(
        for action: WalletCreationCoordinator.ActionKind,
        in group: CustodyGroupRecord
    ) -> WalletNetwork {
        if action.requiresNewGroup {
            return launchConfiguration.defaultNetwork
        }

        if let existing = wallets.first(where: { $0.groupID == group.id }) {
            return existing.network
        }

        return launchConfiguration.defaultNetwork
    }

    private func upsertRuntimeState(_ runtimeState: WalletRuntimeStateRecord) {
        if let index = runtimeStates.firstIndex(where: { $0.walletID == runtimeState.walletID }) {
            runtimeStates[index] = runtimeState
        } else {
            runtimeStates.append(runtimeState)
        }
    }

    private func refreshPortfolioOverview() async {
        await portfolioOverview.refresh(
            wallets: wallets,
            groups: groups,
            runtimeStates: runtimeStates
        )
    }

    private func applyDerivedMetadata(from runtimeState: WalletRuntimeStateRecord, toWalletID walletID: UUID) {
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

    private func normalizedDetailLabel(for action: WalletCreationCoordinator.ActionKind) -> String? {
        let trimmed = creationCoordinator.groupDetailLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            switch action.targetGroupKind {
            case .hardware:
                return action.requiresNewGroup ? "Ledger placeholder" : nil
            case .imported:
                return action.requiresNewGroup ? "Encrypted import vault" : nil
            case .internalSeed:
                return action.requiresNewGroup ? "Seed vault" : nil
            }
        }

        return trimmed
    }

    private func normalizedMnemonicPhrase() -> String {
        switch creationCoordinator.seedSourceMode {
        case .createNew:
            return derivationService.normalizedMnemonicPhrase(creationCoordinator.generatedMnemonicPhrase)
        case .importPhrase:
            return derivationService.normalizedMnemonicPhrase(creationCoordinator.importedMnemonicPhrase)
        case nil:
            return ""
        }
    }

    private func nextAccountIndex(
        for action: WalletCreationCoordinator.ActionKind,
        in group: CustodyGroupRecord
    ) -> Int {
        guard action.targetGroupKind == .internalSeed else {
            return 0
        }

        let existingIndexes = wallets
            .filter { $0.groupID == group.id && $0.chain == creationCoordinator.chain && $0.provenanceKind == .internalDerived }
            .compactMap(\.accountIndex)
        return (existingIndexes.max() ?? -1) + 1
    }

    private func normalizedWalletName(
        for action: WalletCreationCoordinator.ActionKind,
        in group: CustodyGroupRecord
    ) -> String {
        let trimmed = creationCoordinator.walletName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }

        let count = wallets.filter { $0.groupID == group.id && $0.chain == creationCoordinator.chain }.count + 1
        return "\(creationCoordinator.chain.label) \(count)"
    }

    private func provenance(for action: WalletCreationCoordinator.ActionKind) -> WalletProvenanceKind {
        switch action.targetGroupKind {
        case .internalSeed:
            return .internalDerived
        case .hardware:
            return .hardwareAccount
        case .imported:
            return .importedSecret
        }
    }

    private func formattedAtomic(
        _ amountAtomic: String,
        chain: WalletChain,
        symbol: String
    ) -> String {
        let value = ChainAmount.displayString(
            atomic: amountAtomic,
            decimals: chain.decimals,
            maximumFractionDigits: chain == .bitcoin ? 8 : 6
        )
        return "\(value) \(symbol)"
    }
}
