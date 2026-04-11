//
//  WalletSendService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

actor WalletSendService {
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

    func prepareQuote(
        wallet: WalletEntryRecord,
        group: CustodyGroupRecord?,
        runtimeState: WalletRuntimeStateRecord?,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendQuote {
        let context = try await validatedContext(wallet: wallet, group: group, runtimeState: runtimeState)
        switch wallet.chain {
        case .bitcoin:
            return try await bitcoinService.prepareSend(
                wallet: wallet,
                runtimeState: context.runtimeState,
                secretMaterial: context.secretMaterial,
                derivationService: derivationService,
                recipient: recipient,
                amountAtomic: amountAtomic,
                useMaxAmount: useMaxAmount,
                feeTier: feeTier
            )
        case .monad:
            return try await monadService.prepareSend(
                wallet: wallet,
                runtimeState: context.runtimeState,
                secretMaterial: context.secretMaterial,
                derivationService: derivationService,
                recipient: recipient,
                amountAtomic: amountAtomic,
                useMaxAmount: useMaxAmount,
                feeTier: feeTier
            )
        }
    }

    func send(
        wallet: WalletEntryRecord,
        group: CustodyGroupRecord?,
        runtimeState: WalletRuntimeStateRecord?,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendResult {
        let context = try await validatedContext(wallet: wallet, group: group, runtimeState: runtimeState)
        switch wallet.chain {
        case .bitcoin:
            return try await bitcoinService.send(
                wallet: wallet,
                runtimeState: context.runtimeState,
                secretMaterial: context.secretMaterial,
                derivationService: derivationService,
                recipient: recipient,
                amountAtomic: amountAtomic,
                useMaxAmount: useMaxAmount,
                feeTier: feeTier
            )
        case .monad:
            return try await monadService.send(
                wallet: wallet,
                runtimeState: context.runtimeState,
                secretMaterial: context.secretMaterial,
                derivationService: derivationService,
                recipient: recipient,
                amountAtomic: amountAtomic,
                useMaxAmount: useMaxAmount,
                feeTier: feeTier
            )
        }
    }

    private func validatedContext(
        wallet: WalletEntryRecord,
        group: CustodyGroupRecord?,
        runtimeState: WalletRuntimeStateRecord?
    ) async throws -> (runtimeState: WalletRuntimeStateRecord, secretMaterial: WalletSecretMaterial) {
        guard let group else {
            throw NSError(domain: "WalletSendService", code: 1, userInfo: [NSLocalizedDescriptionKey: "This wallet cannot send in the current build."])
        }

        guard let runtimeState else {
            throw NSError(domain: "WalletSendService", code: 2, userInfo: [NSLocalizedDescriptionKey: "Wallet state unavailable."])
        }

        if group.kind == .hardware {
            throw NSError(
                domain: "WalletSendService",
                code: 5,
                userInfo: [NSLocalizedDescriptionKey: "This hardware wallet is watch-only for now. PSBT signing support ships in the next hardware block."]
            )
        }

        switch (group.kind, wallet.provisioningState) {
        case (.internalSeed, .seedBacked):
            guard let mnemonicPhrase = try await seedVaultRepository.loadMnemonic(for: group.id) else {
                throw NSError(domain: "WalletSendService", code: 3, userInfo: [NSLocalizedDescriptionKey: "Seed vault unavailable."])
            }
            return (runtimeState, .mnemonicPhrase(mnemonicPhrase))
        case (.imported, .importedBacked):
            guard
                let secretID = wallet.importedSecretID,
                let importedSecret = try await importedSecretRepository.loadRecord(for: secretID)
            else {
                throw NSError(domain: "WalletSendService", code: 4, userInfo: [NSLocalizedDescriptionKey: "Imported secret unavailable."])
            }
            return (runtimeState, .importedSecret(importedSecret.normalizedSecret))
        default:
            throw NSError(domain: "WalletSendService", code: 1, userInfo: [NSLocalizedDescriptionKey: "This wallet cannot send in the current build."])
        }
    }
}
