//
//  WalletStoreFactory.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

enum WalletStoreFactory {
    @MainActor
    static func makeLive(configuration: AppLaunchConfiguration? = nil) -> WalletSelectionStore {
        let configuration = configuration ?? .current()
        let metadataSync: any WalletMetadataSyncing = configuration.cloudSyncEnabled
            ? CloudKitMetadataSync()
            : NoOpMetadataSync()
        let derivationService = InternalWalletDerivationService()
        let secretShareService = SecretShareService()
        let marketPriceService = MarketPriceService(configuration: configuration.marketPrices)
        let portfolioOverview = PortfolioOverviewStore(
            aggregationService: PortfolioAggregationService(marketPriceService: marketPriceService)
        )
        let seedVaultRepository = SeedVaultRepository.live(cloudSyncEnabled: configuration.cloudSyncEnabled)
        let importedSecretRepository = ImportedSecretRepository.live(cloudSyncEnabled: configuration.cloudSyncEnabled)
        let backupRestoreService = BackupRestoreService(
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository,
            cloudSyncEnabled: configuration.cloudSyncEnabled
        )
        let services = makeChainServices(
            configuration: configuration,
            derivationService: derivationService,
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository
        )

        return WalletSelectionStore(
            repository: WalletMetadataRepository(
                localStore: LocalMetadataStore(),
                metadataSync: metadataSync
            ),
            backupRestoreService: backupRestoreService,
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository,
            internalAccountDiscoveryService: InternalAccountDiscoveryService(
                syncService: services.syncService,
                defaultNetwork: configuration.defaultNetwork
            ),
            derivationService: derivationService,
            runtimeCoordinator: WalletRuntimeCoordinator(syncService: services.syncService),
            sendService: services.sendService,
            marketPriceService: marketPriceService,
            secretShareService: secretShareService,
            portfolioOverview: portfolioOverview,
            launchConfiguration: configuration,
            authenticator: LocalDeviceAuthenticator()
        )
    }

    @MainActor
    static func makePreview(
        configuration: AppLaunchConfiguration? = nil,
        baseDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory()),
        resetLocalStore: Bool = true
    ) -> WalletSelectionStore {
        let configuration = configuration ?? .current()
        let derivationService = InternalWalletDerivationService()
        let secretShareService = SecretShareService()
        let marketPriceService = MarketPriceService(
            configuration: configuration.marketPrices,
            localStore: LocalMarketPriceStore(
                fileURL: baseDirectory.appendingPathComponent("preview-market-prices.json")
            )
        )
        let portfolioOverview = PortfolioOverviewStore(
            aggregationService: PortfolioAggregationService(marketPriceService: marketPriceService)
        )
        let seedVaultRepository = SeedVaultRepository(
            localStore: LocalSeedVaultStore(
                fileURL: baseDirectory.appendingPathComponent("preview-seed-vaults.json")
            ),
            keyStore: InMemoryVaultKeyStore(),
            backup: NoOpSeedVaultBackup()
        )
        let importedSecretRepository = ImportedSecretRepository(
            localStore: LocalImportedSecretStore(
                fileURL: baseDirectory.appendingPathComponent("preview-imported-secrets.json")
            ),
            keyStore: InMemoryVaultKeyStore(),
            backup: NoOpImportedSecretBackup()
        )
        let backupRestoreService = BackupRestoreService(
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository,
            cloudSyncEnabled: false
        )
        let services = makeChainServices(
            configuration: configuration,
            derivationService: derivationService,
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository
        )

        return WalletSelectionStore(
            repository: WalletMetadataRepository(
                localStore: LocalMetadataStore(
                    fileURL: baseDirectory.appendingPathComponent("preview-wallets.json")
                ),
                metadataSync: NoOpMetadataSync()
            ),
            backupRestoreService: backupRestoreService,
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository,
            internalAccountDiscoveryService: InternalAccountDiscoveryService(
                syncService: services.syncService,
                defaultNetwork: configuration.defaultNetwork
            ),
            derivationService: derivationService,
            runtimeCoordinator: WalletRuntimeCoordinator(syncService: services.syncService),
            sendService: services.sendService,
            marketPriceService: marketPriceService,
            secretShareService: secretShareService,
            portfolioOverview: portfolioOverview,
            launchConfiguration: AppLaunchConfiguration(
                resetLocalStore: resetLocalStore,
                cloudSyncEnabled: false,
                testnetEnabled: false,
                defaultNetwork: .mainnet,
                bitcoinProvider: configuration.bitcoinProvider,
                monadRPC: configuration.monadRPC,
                monadHistory: configuration.monadHistory,
                marketPrices: configuration.marketPrices,
                breezSpark: configuration.breezSpark
            ),
            authenticator: ImmediateDeviceAuthenticator()
        )
    }

    private static func makeChainServices(
        configuration: AppLaunchConfiguration,
        derivationService: InternalWalletDerivationService,
        seedVaultRepository: SeedVaultRepository,
        importedSecretRepository: ImportedSecretRepository
    ) -> WalletStoreServices {
        let bitcoinService = LiveBitcoinChainService(configuration: configuration.bitcoinProvider)
        let monadService = LiveMonadChainService(
            configuration: configuration.monadRPC,
            historyConfiguration: configuration.monadHistory
        )

        return WalletStoreServices(
            syncService: WalletSyncService(
                bitcoinService: bitcoinService,
                monadService: monadService,
                derivationService: derivationService,
                seedVaultRepository: seedVaultRepository,
                importedSecretRepository: importedSecretRepository
            ),
            sendService: WalletSendService(
                bitcoinService: bitcoinService,
                monadService: monadService,
                derivationService: derivationService,
                seedVaultRepository: seedVaultRepository,
                importedSecretRepository: importedSecretRepository
            )
        )
    }
}

private struct WalletStoreServices {
    let syncService: WalletSyncService
    let sendService: WalletSendService
}
