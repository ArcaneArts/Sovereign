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
final class WalletSelectionStore {
    struct GroupSection: Identifiable {
        let group: CustodyGroupRecord
        let wallets: [WalletEntryRecord]

        var id: UUID { group.id }
    }

    struct SelectedSendRequest {
        let wallet: WalletEntryRecord
        let group: CustodyGroupRecord
        let runtimeState: WalletRuntimeStateRecord?
        let recipient: String
        let amountAtomic: String?
        let useMaxAmount: Bool
        let feeTier: SendFeeTier
    }

    let repository: WalletMetadataRepository
    let backupRestoreService: BackupRestoreService
    let seedVaultRepository: SeedVaultRepository
    let importedSecretRepository: ImportedSecretRepository
    let internalAccountDiscoveryService: InternalAccountDiscoveryService
    let runtimeCoordinator: WalletRuntimeCoordinator
    let sendService: WalletSendService
    let marketPriceService: MarketPriceService
    let secretShareService: SecretShareService
    let launchConfiguration: AppLaunchConfiguration
    let authenticator: any DeviceAuthenticating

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
    var isPresentingSettings = false
    var isPresentingBackupRestore = false
    var cloudBackupAvailability = CloudBackupAvailabilityState.unavailable
    var restoringBackupGroupIDs: Set<UUID> = []
    var isRestoringFromBackup = false

    @ObservationIgnored var selectedSyncTask: Task<Void, Never>?
    @ObservationIgnored var backgroundSyncTask: Task<Void, Never>?

    init(
        repository: WalletMetadataRepository,
        backupRestoreService: BackupRestoreService,
        seedVaultRepository: SeedVaultRepository,
        importedSecretRepository: ImportedSecretRepository,
        internalAccountDiscoveryService: InternalAccountDiscoveryService,
        derivationService: InternalWalletDerivationService,
        runtimeCoordinator: WalletRuntimeCoordinator,
        sendService: WalletSendService,
        marketPriceService: MarketPriceService,
        secretShareService: SecretShareService,
        portfolioOverview: PortfolioOverviewStore,
        launchConfiguration: AppLaunchConfiguration,
        authenticator: any DeviceAuthenticating
    ) {
        self.repository = repository
        self.backupRestoreService = backupRestoreService
        self.seedVaultRepository = seedVaultRepository
        self.importedSecretRepository = importedSecretRepository
        self.internalAccountDiscoveryService = internalAccountDiscoveryService
        self.derivationService = derivationService
        self.runtimeCoordinator = runtimeCoordinator
        self.sendService = sendService
        self.marketPriceService = marketPriceService
        self.secretShareService = secretShareService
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
}
