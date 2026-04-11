//
//  WalletSyncService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

actor WalletSyncService {
    private let bitcoinService: any BitcoinChainServicing
    private let monadService: any MonadChainServicing
    private let derivationService: InternalWalletDerivationService
    private let seedVaultRepository: SeedVaultRepository
    private let importedSecretRepository: ImportedSecretRepository

    init(
        bitcoinService: any BitcoinChainServicing,
        monadService: any MonadChainServicing,
        derivationService: InternalWalletDerivationService,
        seedVaultRepository: SeedVaultRepository,
        importedSecretRepository: ImportedSecretRepository
    ) {
        self.bitcoinService = bitcoinService
        self.monadService = monadService
        self.derivationService = derivationService
        self.seedVaultRepository = seedVaultRepository
        self.importedSecretRepository = importedSecretRepository
    }

    func refresh(
        wallet: WalletEntryRecord,
        group: CustodyGroupRecord?,
        cachedState: WalletRuntimeStateRecord?
    ) async -> WalletRuntimeStateRecord {
        guard let group else {
            return WalletRuntimeStateRecord(
                walletID: wallet.id,
                receiveAddressStatus: .unavailable,
                balanceStatus: .unavailable,
                activityStatus: .unavailable,
                lastSyncErrorDescription: "Wallet group unavailable."
            )
        }

        let secretMaterial: WalletSecretMaterial
        switch (group.kind, wallet.provisioningState) {
        case (.internalSeed, .seedBacked):
            let mnemonicPhrase: String?
            do {
                mnemonicPhrase = try await seedVaultRepository.loadMnemonic(for: group.id)
            } catch {
                return WalletRuntimeStateRecord(
                    walletID: wallet.id,
                    receiveAddressStatus: .unavailable,
                    balanceStatus: .unavailable,
                    activityStatus: .unavailable,
                    lastSyncErrorDescription: error.localizedDescription
                )
            }
            guard let mnemonicPhrase else {
                return WalletRuntimeStateRecord(
                    walletID: wallet.id,
                    receiveAddressStatus: .unavailable,
                    balanceStatus: .unavailable,
                    activityStatus: .unavailable,
                    lastSyncErrorDescription: "Seed vault unavailable."
                )
            }
            secretMaterial = .mnemonicPhrase(mnemonicPhrase)
        case (.imported, .importedBacked):
            let importedRecord: ImportedSecretRecord?
            do {
                guard let secretID = wallet.importedSecretID else {
                    return WalletRuntimeStateRecord(
                        walletID: wallet.id,
                        receiveAddressStatus: .unavailable,
                        balanceStatus: .unavailable,
                        activityStatus: .unavailable,
                        lastSyncErrorDescription: "Imported secret unavailable."
                    )
                }
                importedRecord = try await importedSecretRepository.loadRecord(for: secretID)
            } catch {
                return WalletRuntimeStateRecord(
                    walletID: wallet.id,
                    receiveAddressStatus: .unavailable,
                    balanceStatus: .unavailable,
                    activityStatus: .unavailable,
                    lastSyncErrorDescription: error.localizedDescription
                )
            }
            guard
                let importedRecord
            else {
                return WalletRuntimeStateRecord(
                    walletID: wallet.id,
                    receiveAddressStatus: .unavailable,
                    balanceStatus: .unavailable,
                    activityStatus: .unavailable,
                    lastSyncErrorDescription: "Imported secret unavailable."
                )
            }
            secretMaterial = .importedSecret(importedRecord.normalizedSecret)
        case (.hardware, .hardwareWatchOnly):
            guard let hardwarePublicAccount = wallet.hardwarePublicAccount else {
                return WalletRuntimeStateRecord(
                    walletID: wallet.id,
                    receiveAddressStatus: .unavailable,
                    balanceStatus: .unavailable,
                    activityStatus: .unavailable,
                    lastSyncErrorDescription: "Hardware account metadata unavailable."
                )
            }
            secretMaterial = .hardwarePublicAccount(hardwarePublicAccount)
        default:
            return WalletRuntimeStateRecord(
                walletID: wallet.id,
                receiveAddressStatus: .notProvisioned,
                balanceStatus: .notProvisioned,
                activityStatus: .notProvisioned
            )
        }

        do {
            switch wallet.chain {
            case .bitcoin:
                return try await bitcoinService.refreshState(
                    wallet: wallet,
                    cachedState: cachedState,
                    secretMaterial: secretMaterial,
                    derivationService: derivationService
                )
            case .monad:
                return try await monadService.refreshState(
                    wallet: wallet,
                    cachedState: cachedState,
                    secretMaterial: secretMaterial,
                    derivationService: derivationService
                )
            }
        } catch {
            var failedState = cachedState ?? WalletRuntimeStateRecord(walletID: wallet.id)
            failedState.receiveAddressStatus = failedState.receiveAddress == nil ? .unavailable : .ready
            failedState.balanceStatus = .failed
            failedState.activityStatus = .failed
            failedState.lastSyncErrorDescription = error.localizedDescription
            return failedState
        }
    }
}
