//
//  BitcoinChainService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CryptoKit
import Foundation
import WalletKit

enum SendFeeTier: String, CaseIterable, Identifiable, Sendable {
    case economy
    case standard
    case priority

    var id: String { rawValue }

    var label: String {
        switch self {
        case .economy:
            return "Economy"
        case .standard:
            return "Standard"
        case .priority:
            return "Priority"
        }
    }
}

struct WalletSendQuote: Sendable {
    let recipient: String
    let amountAtomic: String
    let feeAtomic: String
    let totalAtomic: String
}

struct WalletSendResult: Sendable {
    let txid: String
    let quote: WalletSendQuote
    let activityRecord: WalletActivityRecord
}

enum WalletSecretMaterial: Sendable {
    case mnemonicPhrase(String)
    case importedSecret(String)
    case hardwarePublicAccount(HardwarePublicAccountMetadata)
}

protocol BitcoinChainServicing: Sendable {
    func refreshState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService
    ) async throws -> WalletRuntimeStateRecord

    func prepareSend(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendQuote

    func send(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendResult
}

enum BitcoinChainError: LocalizedError {
    case invalidRecipientAddress
    case unsupportedRecipientAddress
    case insufficientFunds
    case noSpendableOutputs
    case signingFailed
    case feeUnavailable
    case invalidPreparedTransaction

    var errorDescription: String? {
        switch self {
        case .invalidRecipientAddress:
            return "The Bitcoin address is invalid."
        case .unsupportedRecipientAddress:
            return "This Bitcoin address format is not supported yet."
        case .insufficientFunds:
            return "There are not enough confirmed funds to cover the send and fee."
        case .noSpendableOutputs:
            return "There are no confirmed spendable outputs available."
        case .signingFailed:
            return "The Bitcoin transaction could not be signed."
        case .feeUnavailable:
            return "Bitcoin fee estimates are currently unavailable."
        case .invalidPreparedTransaction:
            return "The Bitcoin transaction could not be prepared."
        }
    }
}

actor LiveBitcoinChainService: BitcoinChainServicing {
    private let configuration: BitcoinProviderConfiguration
    private let session: URLSession
    private let hardwareImportService = HardwarePublicAccountImportService()
    private let gapLimit = 5

    init(
        configuration: BitcoinProviderConfiguration,
        session: URLSession = .shared
    ) {
        self.configuration = configuration
        self.session = session
    }

    func refreshState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService
    ) async throws -> WalletRuntimeStateRecord {
        switch secretMaterial {
        case let .mnemonicPhrase(mnemonicPhrase):
            return try await refreshSeedBackedState(
                wallet: wallet,
                cachedState: cachedState,
                mnemonicPhrase: mnemonicPhrase,
                derivationService: derivationService
            )
        case let .importedSecret(importedSecret):
            return try await refreshImportedState(
                wallet: wallet,
                cachedState: cachedState,
                importedSecret: importedSecret,
                derivationService: derivationService
            )
        case let .hardwarePublicAccount(metadata):
            return try await refreshHardwareWatchOnlyState(
                wallet: wallet,
                cachedState: cachedState,
                metadata: metadata
            )
        }
    }

    private func refreshSeedBackedState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        mnemonicPhrase: String,
        derivationService: InternalWalletDerivationService
    ) async throws -> WalletRuntimeStateRecord {
        let receiveUpperBoundSeed = max(
            cachedState?.bitcoinScannedExternalUpperBound ?? 0,
            cachedState?.bitcoinExternalReceiveIndex ?? 0
        )
        let changeUpperBoundSeed = max(
            cachedState?.bitcoinScannedChangeUpperBound ?? 0,
            cachedState?.bitcoinChangeIndex ?? 0
        )

        let externalScan = try await scanBranch(
            mnemonicPhrase: mnemonicPhrase,
            wallet: wallet,
            derivationService: derivationService,
            branch: 0,
            initialUpperBound: receiveUpperBoundSeed + gapLimit
        )
        let changeScan = try await scanBranch(
            mnemonicPhrase: mnemonicPhrase,
            wallet: wallet,
            derivationService: derivationService,
            branch: 1,
            initialUpperBound: changeUpperBoundSeed + gapLimit
        )

        let nextReceiveIndex = max(
            cachedState?.bitcoinExternalReceiveIndex ?? 0,
            (externalScan.highestUsedIndex ?? -1) + 1
        )
        let nextChangeIndex = max(
            cachedState?.bitcoinChangeIndex ?? 0,
            (changeScan.highestUsedIndex ?? -1) + 1
        )

        let receiveMaterial = try derivationService.deriveBitcoinKeyMaterial(
            mnemonicPhrase: mnemonicPhrase,
            network: wallet.network,
            accountIndex: wallet.accountIndex ?? 0,
            branch: 0,
            index: nextReceiveIndex
        )

        let balanceSnapshot = WalletBalanceSnapshot(
            confirmedAtomic: String(externalScan.confirmedBalance + changeScan.confirmedBalance),
            pendingAtomic: String(externalScan.pendingBalance + changeScan.pendingBalance),
            assetSymbol: wallet.chain.assetSymbol,
            updatedAt: .now
        )

        let knownAddresses = Set(externalScan.knownAddresses.keys).union(changeScan.knownAddresses.keys)
        let mergedTransactions = mergeActivity(
            transactions: externalScan.transactions + changeScan.transactions,
            knownAddresses: knownAddresses
        )

        return WalletRuntimeStateRecord(
            walletID: wallet.id,
            receiveAddress: receiveMaterial.address,
            secondaryReceiveAddress: nil,
            receiveAddressStatus: .ready,
            balanceStatus: .synced,
            activityStatus: .synced,
            balanceSnapshot: balanceSnapshot,
            activity: mergedTransactions,
            lastDerivedAt: .now,
            lastSyncedAt: .now,
            lastSyncErrorDescription: nil,
            bitcoinExternalReceiveIndex: nextReceiveIndex,
            bitcoinChangeIndex: nextChangeIndex,
            bitcoinScannedExternalUpperBound: externalScan.scannedUpperBound,
            bitcoinScannedChangeUpperBound: changeScan.scannedUpperBound,
            bitcoinLastBlockHeight: externalScan.tipHeight ?? changeScan.tipHeight,
            bitcoinLastBlockHash: externalScan.tipHash ?? changeScan.tipHash,
            bitcoinSpendableOutputs: (externalScan.spendableOutputs + changeScan.spendableOutputs)
                .sorted { lhs, rhs in
                    switch (lhs.confirmed, rhs.confirmed) {
                    case (true, false):
                        return true
                    case (false, true):
                        return false
                    default:
                        return lhs.valueSats > rhs.valueSats
                    }
                },
            monadNextNonceHex: cachedState?.monadNextNonceHex,
            monadLastBlockNumberHex: cachedState?.monadLastBlockNumberHex,
            sendState: .idle,
            lastSendErrorDescription: nil
        )
    }

    private func refreshImportedState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        importedSecret: String,
        derivationService: InternalWalletDerivationService
    ) async throws -> WalletRuntimeStateRecord {
        let material = try derivationService.deriveImportedBitcoinKeyMaterial(
            wif: importedSecret,
            network: wallet.network
        )
        let summary = try await fetchAddressSummary(address: material.address, network: wallet.network)
        let transactions = try await fetchTransactions(address: material.address, network: wallet.network)
        let spendableOutputs = try await fetchSpendableOutputs(material: material, network: wallet.network)
        let tipHeight = try? await fetchTipHeight(network: wallet.network)
        let tipHash = try? await fetchTipHash(network: wallet.network)
        let knownAddresses = Set([material.address])

        return WalletRuntimeStateRecord(
            walletID: wallet.id,
            receiveAddress: material.address,
            secondaryReceiveAddress: nil,
            receiveAddressStatus: .ready,
            balanceStatus: .synced,
            activityStatus: .synced,
            balanceSnapshot: WalletBalanceSnapshot(
                confirmedAtomic: String(summary.chainStats.confirmedBalance),
                pendingAtomic: String(summary.mempoolStats.confirmedBalance),
                assetSymbol: wallet.chain.assetSymbol,
                updatedAt: .now
            ),
            activity: mergeActivity(transactions: transactions, knownAddresses: knownAddresses),
            lastDerivedAt: .now,
            lastSyncedAt: .now,
            lastSyncErrorDescription: nil,
            bitcoinExternalReceiveIndex: cachedState?.bitcoinExternalReceiveIndex ?? 0,
            bitcoinChangeIndex: cachedState?.bitcoinChangeIndex ?? 0,
            bitcoinScannedExternalUpperBound: 0,
            bitcoinScannedChangeUpperBound: 0,
            bitcoinLastBlockHeight: tipHeight,
            bitcoinLastBlockHash: tipHash,
            bitcoinSpendableOutputs: spendableOutputs.sorted { lhs, rhs in
                switch (lhs.confirmed, rhs.confirmed) {
                case (true, false):
                    return true
                case (false, true):
                    return false
                default:
                    return lhs.valueSats > rhs.valueSats
                }
            },
            monadNextNonceHex: cachedState?.monadNextNonceHex,
            monadLastBlockNumberHex: cachedState?.monadLastBlockNumberHex,
            sendState: .idle,
            lastSendErrorDescription: nil
        )
    }

    private func refreshHardwareWatchOnlyState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        metadata: HardwarePublicAccountMetadata
    ) async throws -> WalletRuntimeStateRecord {
        let receiveUpperBoundSeed = max(
            cachedState?.bitcoinScannedExternalUpperBound ?? 0,
            cachedState?.bitcoinExternalReceiveIndex ?? 0
        )
        let changeUpperBoundSeed = max(
            cachedState?.bitcoinScannedChangeUpperBound ?? 0,
            cachedState?.bitcoinChangeIndex ?? 0
        )

        let externalScan = try await scanHardwareBranch(
            metadata: metadata,
            wallet: wallet,
            branch: 0,
            initialUpperBound: receiveUpperBoundSeed + gapLimit
        )
        let changeScan: BranchScanResult
        if metadata.supportsChangeDerivation {
            changeScan = try await scanHardwareBranch(
                metadata: metadata,
                wallet: wallet,
                branch: 1,
                initialUpperBound: changeUpperBoundSeed + gapLimit
            )
        } else {
            changeScan = emptyBranchScanResult()
        }

        let nextReceiveIndex = max(
            cachedState?.bitcoinExternalReceiveIndex ?? 0,
            (externalScan.highestUsedIndex ?? -1) + 1
        )
        let nextChangeIndex = max(
            cachedState?.bitcoinChangeIndex ?? 0,
            metadata.supportsChangeDerivation ? (changeScan.highestUsedIndex ?? -1) + 1 : 0
        )

        let receiveMaterial = try hardwareImportService.deriveAddress(
            from: metadata,
            network: wallet.network,
            branch: 0,
            index: nextReceiveIndex
        )
        let changeReceiveMaterial = metadata.supportsChangeDerivation
            ? try? hardwareImportService.deriveAddress(
                from: metadata,
                network: wallet.network,
                branch: 1,
                index: nextChangeIndex
            )
            : nil

        let balanceSnapshot = WalletBalanceSnapshot(
            confirmedAtomic: String(externalScan.confirmedBalance + changeScan.confirmedBalance),
            pendingAtomic: String(externalScan.pendingBalance + changeScan.pendingBalance),
            assetSymbol: wallet.chain.assetSymbol,
            updatedAt: .now
        )

        let knownAddresses = Set(externalScan.knownAddresses.keys).union(changeScan.knownAddresses.keys)
        let mergedTransactions = mergeActivity(
            transactions: externalScan.transactions + changeScan.transactions,
            knownAddresses: knownAddresses
        )

        return WalletRuntimeStateRecord(
            walletID: wallet.id,
            receiveAddress: receiveMaterial.address,
            secondaryReceiveAddress: changeReceiveMaterial?.address,
            receiveAddressStatus: .ready,
            balanceStatus: .synced,
            activityStatus: .synced,
            balanceSnapshot: balanceSnapshot,
            activity: mergedTransactions,
            lastDerivedAt: .now,
            lastSyncedAt: .now,
            lastSyncErrorDescription: nil,
            bitcoinExternalReceiveIndex: nextReceiveIndex,
            bitcoinChangeIndex: nextChangeIndex,
            bitcoinScannedExternalUpperBound: externalScan.scannedUpperBound,
            bitcoinScannedChangeUpperBound: metadata.supportsChangeDerivation ? changeScan.scannedUpperBound : 0,
            bitcoinLastBlockHeight: externalScan.tipHeight ?? changeScan.tipHeight,
            bitcoinLastBlockHash: externalScan.tipHash ?? changeScan.tipHash,
            bitcoinSpendableOutputs: (externalScan.spendableOutputs + changeScan.spendableOutputs)
                .sorted { lhs, rhs in
                    switch (lhs.confirmed, rhs.confirmed) {
                    case (true, false):
                        return true
                    case (false, true):
                        return false
                    default:
                        return lhs.valueSats > rhs.valueSats
                    }
                },
            monadNextNonceHex: cachedState?.monadNextNonceHex,
            monadLastBlockNumberHex: cachedState?.monadLastBlockNumberHex,
            sendState: .idle,
            lastSendErrorDescription: nil
        )
    }

    func prepareSend(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendQuote {
        let prepared = try await prepareTransaction(
            wallet: wallet,
            runtimeState: runtimeState,
            secretMaterial: secretMaterial,
            derivationService: derivationService,
            recipient: recipient,
            amountAtomic: amountAtomic,
            useMaxAmount: useMaxAmount,
            feeTier: feeTier
        )

        return prepared.quote
    }

    func send(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendResult {
        let prepared = try await prepareTransaction(
            wallet: wallet,
            runtimeState: runtimeState,
            secretMaterial: secretMaterial,
            derivationService: derivationService,
            recipient: recipient,
            amountAtomic: amountAtomic,
            useMaxAmount: useMaxAmount,
            feeTier: feeTier
        )

        let txid = try await broadcast(hex: prepared.rawTransactionHex, network: wallet.network)
        let activity = WalletActivityRecord(
            txid: txid,
            direction: .outgoing,
            status: .pending,
            amountAtomic: prepared.quote.amountAtomic,
            counterparty: prepared.quote.recipient,
            timestamp: .now,
            subtitle: "Pending broadcast"
        )

        return WalletSendResult(txid: txid, quote: prepared.quote, activityRecord: activity)
    }

    private func scanBranch(
        mnemonicPhrase: String,
        wallet: WalletEntryRecord,
        derivationService: InternalWalletDerivationService,
        branch: Int,
        initialUpperBound: Int
    ) async throws -> BranchScanResult {
        var upperBound = max(initialUpperBound, gapLimit)
        var highestUsedIndex: Int?
        var allSummaries: [Int: EsploraAddressSummary] = [:]
        var knownAddresses: [String: BitcoinAddressReference] = [:]
        var transactions: [EsploraTransaction] = []
        var spendableOutputs: [BitcoinSpendableOutput] = []
        let tipHeight = try? await fetchTipHeight(network: wallet.network)
        let tipHash = try? await fetchTipHash(network: wallet.network)

        while true {
            let scanMaterials = try (0...upperBound).map {
                try derivationService.deriveBitcoinKeyMaterial(
                    mnemonicPhrase: mnemonicPhrase,
                    network: wallet.network,
                    accountIndex: wallet.accountIndex ?? 0,
                    branch: branch,
                    index: $0
                )
            }

            for material in scanMaterials {
                knownAddresses[material.address] = BitcoinAddressReference(
                    branch: material.branch,
                    index: material.index,
                    address: material.address,
                    scriptPubKeyHex: material.scriptPubKey.hexString
                )

                if allSummaries[material.index] == nil {
                    allSummaries[material.index] = try await fetchAddressSummary(
                        address: material.address,
                        network: wallet.network
                    )
                }
            }

            highestUsedIndex = allSummaries
                .filter { $0.value.isUsed }
                .map(\.key)
                .max()

            let targetUpperBound = max(upperBound, (highestUsedIndex ?? -1) + gapLimit)
            if targetUpperBound == upperBound {
                for material in scanMaterials where allSummaries[material.index]?.isUsed == true {
                    if let fetchedTransactions = try? await fetchTransactions(
                        address: material.address,
                        network: wallet.network
                    ) {
                        transactions.append(contentsOf: fetchedTransactions)
                    }
                    if let fetchedOutputs = try? await fetchSpendableOutputs(
                        material: material,
                        network: wallet.network
                    ) {
                        spendableOutputs.append(contentsOf: fetchedOutputs)
                    }
                }
                break
            }

            upperBound = targetUpperBound
        }

        let confirmedBalance = allSummaries.values.reduce(into: Int64.zero) { partialResult, summary in
            partialResult += summary.chainStats.confirmedBalance
        }
        let pendingBalance = allSummaries.values.reduce(into: Int64.zero) { partialResult, summary in
            partialResult += summary.mempoolStats.confirmedBalance
        }

        return BranchScanResult(
            highestUsedIndex: highestUsedIndex,
            scannedUpperBound: upperBound,
            confirmedBalance: confirmedBalance,
            pendingBalance: pendingBalance,
            transactions: transactions,
            spendableOutputs: spendableOutputs,
            knownAddresses: knownAddresses,
            tipHeight: tipHeight,
            tipHash: tipHash
        )
    }

    private func scanHardwareBranch(
        metadata: HardwarePublicAccountMetadata,
        wallet: WalletEntryRecord,
        branch: Int,
        initialUpperBound: Int
    ) async throws -> BranchScanResult {
        var upperBound = max(initialUpperBound, gapLimit)
        var highestUsedIndex: Int?
        var allSummaries: [Int: EsploraAddressSummary] = [:]
        var knownAddresses: [String: BitcoinAddressReference] = [:]
        var transactions: [EsploraTransaction] = []
        var spendableOutputs: [BitcoinSpendableOutput] = []
        let tipHeight = try? await fetchTipHeight(network: wallet.network)
        let tipHash = try? await fetchTipHash(network: wallet.network)

        while true {
            let scanMaterials = try (0...upperBound).map { index in
                try hardwareImportService.deriveAddress(
                    from: metadata,
                    network: wallet.network,
                    branch: branch,
                    index: index
                )
            }

            for material in scanMaterials {
                knownAddresses[material.address] = BitcoinAddressReference(
                    branch: material.branch,
                    index: material.index,
                    address: material.address,
                    scriptPubKeyHex: material.scriptPubKey.hexString
                )

                if allSummaries[material.index] == nil {
                    allSummaries[material.index] = try await fetchAddressSummary(
                        address: material.address,
                        network: wallet.network
                    )
                }
            }

            highestUsedIndex = allSummaries
                .filter { $0.value.isUsed }
                .map(\.key)
                .max()

            let targetUpperBound = max(upperBound, (highestUsedIndex ?? -1) + gapLimit)
            if targetUpperBound == upperBound {
                for material in scanMaterials where allSummaries[material.index]?.isUsed == true {
                    if let fetchedTransactions = try? await fetchTransactions(
                        address: material.address,
                        network: wallet.network
                    ) {
                        transactions.append(contentsOf: fetchedTransactions)
                    }
                    if let fetchedOutputs = try? await fetchSpendableOutputs(
                        address: material.address,
                        branch: material.branch,
                        index: material.index,
                        scriptPubKey: material.scriptPubKey,
                        network: wallet.network
                    ) {
                        spendableOutputs.append(contentsOf: fetchedOutputs)
                    }
                }
                break
            }

            upperBound = targetUpperBound
        }

        let confirmedBalance = allSummaries.values.reduce(into: Int64.zero) { partialResult, summary in
            partialResult += summary.chainStats.confirmedBalance
        }
        let pendingBalance = allSummaries.values.reduce(into: Int64.zero) { partialResult, summary in
            partialResult += summary.mempoolStats.confirmedBalance
        }

        return BranchScanResult(
            highestUsedIndex: highestUsedIndex,
            scannedUpperBound: upperBound,
            confirmedBalance: confirmedBalance,
            pendingBalance: pendingBalance,
            transactions: transactions,
            spendableOutputs: spendableOutputs,
            knownAddresses: knownAddresses,
            tipHeight: tipHeight,
            tipHash: tipHash
        )
    }

    private func emptyBranchScanResult() -> BranchScanResult {
        BranchScanResult(
            highestUsedIndex: nil,
            scannedUpperBound: 0,
            confirmedBalance: 0,
            pendingBalance: 0,
            transactions: [],
            spendableOutputs: [],
            knownAddresses: [:],
            tipHeight: nil,
            tipHash: nil
        )
    }

    private func prepareTransaction(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> PreparedBitcoinTransaction {
        let spendableOutputs = runtimeState.bitcoinSpendableOutputs.filter(\.confirmed)
        guard !spendableOutputs.isEmpty else {
            throw BitcoinChainError.noSpendableOutputs
        }

        let destination = try BitcoinRecipient(address: recipient, network: wallet.network)
        let feeEstimates = try await fetchFeeEstimates(network: wallet.network)
        let feeRate = feeEstimates.rate(for: feeTier)
        guard feeRate > 0 else {
            throw BitcoinChainError.feeUnavailable
        }

        let availableSats = spendableOutputs.reduce(into: Int64.zero) { $0 += $1.valueSats }
        let requestedAmountSats: Int64
        if useMaxAmount {
            requestedAmountSats = availableSats
        } else if let amountAtomic, let amount = Int64(ChainAmount.normalizedAtomic(amountAtomic)) {
            requestedAmountSats = amount
        } else {
            throw BitcoinChainError.invalidPreparedTransaction
        }

        let selected = selectUTXOs(
            outputs: spendableOutputs,
            targetAmount: requestedAmountSats,
            feeRate: feeRate,
            useMaxAmount: useMaxAmount
        )

        let changeMaterial: DerivedBitcoinKeyMaterial
        let signingMaterials: [DerivedBitcoinKeyMaterial]

        switch secretMaterial {
        case let .mnemonicPhrase(mnemonicPhrase):
            changeMaterial = try derivationService.deriveBitcoinKeyMaterial(
                mnemonicPhrase: mnemonicPhrase,
                network: wallet.network,
                accountIndex: wallet.accountIndex ?? 0,
                branch: 1,
                index: runtimeState.bitcoinChangeIndex
            )
            signingMaterials = try selected.map { output in
                try derivationService.deriveBitcoinKeyMaterial(
                    mnemonicPhrase: mnemonicPhrase,
                    network: wallet.network,
                    accountIndex: wallet.accountIndex ?? 0,
                    branch: output.branch,
                    index: output.index
                )
            }
        case let .importedSecret(importedSecret):
            let importedMaterial = try derivationService.deriveImportedBitcoinKeyMaterial(
                wif: importedSecret,
                network: wallet.network
            )
            changeMaterial = importedMaterial
            signingMaterials = Array(repeating: importedMaterial, count: selected.count)
        case .hardwarePublicAccount:
            throw BitcoinChainError.signingFailed
        }

        let prepared = try buildPreparedTransaction(
            selected: selected,
            destination: destination,
            changeMaterial: changeMaterial,
            wallet: wallet,
            requestedAmountSats: requestedAmountSats,
            useMaxAmount: useMaxAmount,
            feeRate: feeRate,
            signingMaterials: signingMaterials
        )

        return prepared
    }

    private func selectUTXOs(
        outputs: [BitcoinSpendableOutput],
        targetAmount: Int64,
        feeRate: Double,
        useMaxAmount: Bool
    ) -> [BitcoinSpendableOutput] {
        let sorted = outputs.sorted { lhs, rhs in
            switch (lhs.blockHeight, rhs.blockHeight) {
            case let (lhsHeight?, rhsHeight?) where lhsHeight != rhsHeight:
                return lhsHeight < rhsHeight
            default:
                return lhs.valueSats > rhs.valueSats
            }
        }

        guard !useMaxAmount else {
            return sorted
        }

        var selected: [BitcoinSpendableOutput] = []
        var total: Int64 = 0

        for output in sorted {
            selected.append(output)
            total += output.valueSats
            let estimatedFee = estimatedFeeSats(
                inputCount: selected.count,
                outputCount: 2,
                feeRate: feeRate
            )
            if total >= targetAmount + estimatedFee {
                break
            }
        }

        return selected
    }

    private func buildPreparedTransaction(
        selected: [BitcoinSpendableOutput],
        destination: BitcoinRecipient,
        changeMaterial: DerivedBitcoinKeyMaterial,
        wallet: WalletEntryRecord,
        requestedAmountSats: Int64,
        useMaxAmount: Bool,
        feeRate: Double,
        signingMaterials: [DerivedBitcoinKeyMaterial]
    ) throws -> PreparedBitcoinTransaction {
        guard !selected.isEmpty else {
            throw BitcoinChainError.noSpendableOutputs
        }

        let totalInputSats = selected.reduce(into: Int64.zero) { $0 += $1.valueSats }
        var outputCount = useMaxAmount ? 1 : 2
        var estimatedFee = estimatedFeeSats(inputCount: selected.count, outputCount: outputCount, feeRate: feeRate)
        var sendAmount = requestedAmountSats
        var changeSats: Int64 = 0

        if useMaxAmount {
            sendAmount = totalInputSats - estimatedFee
            guard sendAmount > 0 else {
                throw BitcoinChainError.insufficientFunds
            }
        } else {
            guard totalInputSats >= requestedAmountSats + estimatedFee else {
                throw BitcoinChainError.insufficientFunds
            }
            changeSats = totalInputSats - requestedAmountSats - estimatedFee
            if changeSats > 0 && changeSats < 546 {
                outputCount = 1
                estimatedFee = estimatedFeeSats(inputCount: selected.count, outputCount: outputCount, feeRate: feeRate)
                changeSats = 0
                guard totalInputSats >= requestedAmountSats + estimatedFee else {
                    throw BitcoinChainError.insufficientFunds
                }
            } else if changeSats <= 0 {
                outputCount = 1
                estimatedFee = estimatedFeeSats(inputCount: selected.count, outputCount: outputCount, feeRate: feeRate)
                changeSats = max(0, totalInputSats - requestedAmountSats - estimatedFee)
            }
        }

        let changeOutput = changeSats > 0 ? BitcoinTransactionOutput(value: changeSats, scriptPubKey: changeMaterial.scriptPubKey) : nil
        let outputs = [BitcoinTransactionOutput(value: sendAmount, scriptPubKey: destination.scriptPubKey)] + (changeOutput.map { [$0] } ?? [])

        let inputs = try zip(selected, signingMaterials).map { output, material in
            try BitcoinTransactionInput(
                txid: output.txid,
                vout: output.vout,
                value: output.valueSats,
                sequence: 0xfffffffd,
                scriptCode: p2pkhScriptCode(from: material.publicKeyHash),
                scriptPubKey: material.scriptPubKey,
                privateKey: material.privateKey,
                compressedPublicKey: material.compressedPublicKey
            )
        }

        let transaction = try BitcoinSegwitTransaction(version: 2, lockTime: 0, inputs: inputs, outputs: outputs)
        let rawHex = try transaction.serializedHex()
        let quote = WalletSendQuote(
            recipient: destination.address,
            amountAtomic: String(sendAmount),
            feeAtomic: String(estimatedFee),
            totalAtomic: String(sendAmount + estimatedFee)
        )

        return PreparedBitcoinTransaction(rawTransactionHex: rawHex, quote: quote)
    }

    private func fetchAddressSummary(address: String, network: WalletNetwork) async throws -> EsploraAddressSummary {
        let url = baseURL(for: network).appending(path: "address/\(address)")
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode(EsploraAddressSummary.self, from: data)
    }

    private func fetchTransactions(address: String, network: WalletNetwork) async throws -> [EsploraTransaction] {
        let url = baseURL(for: network).appending(path: "address/\(address)/txs")
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode([EsploraTransaction].self, from: data)
    }

    private func fetchSpendableOutputs(
        material: DerivedBitcoinKeyMaterial,
        network: WalletNetwork
    ) async throws -> [BitcoinSpendableOutput] {
        try await fetchSpendableOutputs(
            address: material.address,
            branch: material.branch,
            index: material.index,
            scriptPubKey: material.scriptPubKey,
            network: network
        )
    }

    private func fetchSpendableOutputs(
        address: String,
        branch: Int,
        index: Int,
        scriptPubKey: Data,
        network: WalletNetwork
    ) async throws -> [BitcoinSpendableOutput] {
        let url = baseURL(for: network).appending(path: "address/\(address)/utxo")
        let (data, _) = try await session.data(from: url)
        let outputs = try JSONDecoder().decode([EsploraUTXO].self, from: data)
        return outputs.map { output in
            BitcoinSpendableOutput(
                txid: output.txid,
                vout: output.vout,
                valueSats: output.value,
                address: address,
                branch: branch,
                index: index,
                scriptPubKeyHex: scriptPubKey.hexString,
                confirmed: output.status.confirmed,
                blockHeight: output.status.blockHeight
            )
        }
    }

    private func fetchFeeEstimates(network: WalletNetwork) async throws -> EsploraFeeEstimates {
        let url = baseURL(for: network).appending(path: "fee-estimates")
        let (data, _) = try await session.data(from: url)
        return EsploraFeeEstimates(raw: try JSONDecoder().decode([String: Double].self, from: data))
    }

    private func fetchTipHeight(network: WalletNetwork) async throws -> Int {
        let url = baseURL(for: network).appending(path: "blocks/tip/height")
        let (data, _) = try await session.data(from: url)
        return Int(String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private func fetchTipHash(network: WalletNetwork) async throws -> String {
        let url = baseURL(for: network).appending(path: "blocks/tip/hash")
        let (data, _) = try await session.data(from: url)
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func broadcast(hex: String, network: WalletNetwork) async throws -> String {
        var request = URLRequest(url: baseURL(for: network).appending(path: "tx"))
        request.httpMethod = "POST"
        request.httpBody = Data(hex.utf8)
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        let (data, _) = try await session.data(for: request)
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func mergeActivity(
        transactions: [EsploraTransaction],
        knownAddresses: Set<String>
    ) -> [WalletActivityRecord] {
        let grouped = Dictionary(grouping: transactions, by: \.txid)
        return grouped.values.compactMap { duplicates in
            guard let transaction = duplicates.max(by: { ($0.status.blockTime ?? 0) < ($1.status.blockTime ?? 0) }) else {
                return nil
            }

            let outgoing = transaction.vin
                .compactMap(\.prevout)
                .filter { knownAddresses.contains($0.scriptpubkeyAddress ?? "") }
                .reduce(into: Int64.zero) { $0 += $1.value }
            let incoming = transaction.vout
                .filter { knownAddresses.contains($0.scriptpubkeyAddress ?? "") }
                .reduce(into: Int64.zero) { $0 += $1.value }

            let direction: WalletActivityDirection
            let amount: Int64
            if outgoing > 0 && incoming > 0 {
                direction = .selfTransfer
                amount = max(0, incoming - outgoing)
            } else if outgoing > 0 {
                direction = .outgoing
                amount = max(0, outgoing - incoming)
            } else if incoming > 0 {
                direction = .incoming
                amount = incoming
            } else {
                direction = .unknown
                amount = 0
            }

            return WalletActivityRecord(
                txid: transaction.txid,
                direction: direction,
                status: transaction.status.confirmed ? .confirmed : .pending,
                amountAtomic: amount == 0 ? nil : String(amount),
                counterparty: counterparty(for: transaction, direction: direction, knownAddresses: knownAddresses),
                timestamp: transaction.status.blockTime.flatMap(Date.init(timeIntervalSince1970:)),
                subtitle: transaction.status.confirmed ? "Confirmed" : "Pending"
            )
        }
        .sorted { lhs, rhs in
            switch (lhs.status, rhs.status) {
            case (.pending, .confirmed):
                return true
            case (.confirmed, .pending):
                return false
            default:
                return (lhs.timestamp ?? .distantPast) > (rhs.timestamp ?? .distantPast)
            }
        }
        .prefix(20)
        .map { $0 }
    }

    private func counterparty(
        for transaction: EsploraTransaction,
        direction: WalletActivityDirection,
        knownAddresses: Set<String>
    ) -> String? {
        switch direction {
        case .incoming:
            return transaction.vin
                .compactMap(\.prevout?.scriptpubkeyAddress)
                .first(where: { !knownAddresses.contains($0) })
        case .outgoing:
            return transaction.vout
                .compactMap(\.scriptpubkeyAddress)
                .first(where: { !knownAddresses.contains($0) })
        default:
            return nil
        }
    }

    private func estimatedFeeSats(inputCount: Int, outputCount: Int, feeRate: Double) -> Int64 {
        let estimatedVBytes = Double(11 + (inputCount * 68) + (outputCount * 31))
        return Int64(ceil(estimatedVBytes * feeRate))
    }

    private func p2pkhScriptCode(from publicKeyHash: Data) -> Data {
        Data([0x76, 0xa9, 0x14]) + publicKeyHash + Data([0x88, 0xac])
    }

    private func baseURL(for network: WalletNetwork) -> URL {
        switch network {
        case .mainnet:
            return configuration.mainnetBaseURL
        case .testnet:
            return configuration.testnetBaseURL
        }
    }
}

private struct PreparedBitcoinTransaction {
    let rawTransactionHex: String
    let quote: WalletSendQuote
}

private struct BranchScanResult {
    let highestUsedIndex: Int?
    let scannedUpperBound: Int
    let confirmedBalance: Int64
    let pendingBalance: Int64
    let transactions: [EsploraTransaction]
    let spendableOutputs: [BitcoinSpendableOutput]
    let knownAddresses: [String: BitcoinAddressReference]
    let tipHeight: Int?
    let tipHash: String?
}

private struct BitcoinAddressReference {
    let branch: Int
    let index: Int
    let address: String
    let scriptPubKeyHex: String
}

private struct EsploraAddressSummary: Decodable {
    let chainStats: EsploraBalanceStats
    let mempoolStats: EsploraBalanceStats

    nonisolated var isUsed: Bool {
        chainStats.txCount > 0 || mempoolStats.txCount > 0
    }

    private enum CodingKeys: String, CodingKey {
        case chainStats = "chain_stats"
        case mempoolStats = "mempool_stats"
    }
}

private struct EsploraBalanceStats: Decodable {
    let fundedTxoSum: Int64
    let spentTxoSum: Int64
    let txCount: Int

    nonisolated var confirmedBalance: Int64 {
        fundedTxoSum - spentTxoSum
    }

    private enum CodingKeys: String, CodingKey {
        case fundedTxoSum = "funded_txo_sum"
        case spentTxoSum = "spent_txo_sum"
        case txCount = "tx_count"
    }
}

private struct EsploraUTXO: Decodable {
    let txid: String
    let vout: Int
    let status: EsploraTransactionStatus
    let value: Int64
}

private struct EsploraTransaction: Decodable {
    let txid: String
    let vin: [EsploraTransactionInput]
    let vout: [EsploraTransactionOutput]
    let status: EsploraTransactionStatus
}

private struct EsploraTransactionInput: Decodable {
    let prevout: EsploraTransactionOutput?
}

private struct EsploraTransactionOutput: Decodable {
    let scriptpubkey: String
    let scriptpubkeyAddress: String?
    let value: Int64

    private enum CodingKeys: String, CodingKey {
        case scriptpubkey
        case scriptpubkeyAddress = "scriptpubkey_address"
        case value
    }
}

private struct EsploraTransactionStatus: Decodable {
    let confirmed: Bool
    let blockHeight: Int?
    let blockTime: TimeInterval?

    private enum CodingKeys: String, CodingKey {
        case confirmed
        case blockHeight = "block_height"
        case blockTime = "block_time"
    }
}

private struct EsploraFeeEstimates {
    let raw: [String: Double]

    nonisolated func rate(for tier: SendFeeTier) -> Double {
        switch tier {
        case .economy:
            return raw["6"] ?? raw["10"] ?? raw["3"] ?? 0
        case .standard:
            return raw["3"] ?? raw["4"] ?? raw["2"] ?? 0
        case .priority:
            return raw["1"] ?? raw["2"] ?? raw["3"] ?? 0
        }
    }
}

private struct BitcoinRecipient {
    let address: String
    let scriptPubKey: Data

    nonisolated init(address: String, network: WalletNetwork) throws {
        let normalized = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if let payload = Base58Check.decode(normalized), let version = payload.first {
            let body = payload.dropFirst()
            switch (network, version, body.count) {
            case (.mainnet, 0x00, 20), (.testnet, 0x6f, 20):
                self.address = normalized
                self.scriptPubKey = Data([0x76, 0xa9, 0x14]) + body + Data([0x88, 0xac])
                return
            case (.mainnet, 0x05, 20), (.testnet, 0xc4, 20):
                self.address = normalized
                self.scriptPubKey = Data([0xa9, 0x14]) + body + Data([0x87])
                return
            default:
                throw BitcoinChainError.unsupportedRecipientAddress
            }
        }

        if let segwit = try? BitcoinSegwitAddress.decode(normalized) {
            guard segwit.hrp == network.bitcoinHRP else {
                throw BitcoinChainError.invalidRecipientAddress
            }

            let versionOpcode: UInt8 = segwit.version == 0 ? 0x00 : 0x50 + segwit.version
            self.address = normalized
            self.scriptPubKey = Data([versionOpcode, UInt8(segwit.program.count)]) + segwit.program
            return
        }

        throw BitcoinChainError.invalidRecipientAddress
    }
}

private struct BitcoinTransactionInput {
    let txid: String
    let vout: Int
    let value: Int64
    let sequence: UInt32
    let scriptCode: Data
    let scriptPubKey: Data
    let privateKey: Data
    let compressedPublicKey: Data
}

private struct BitcoinTransactionOutput {
    let value: Int64
    let scriptPubKey: Data
}

private struct BitcoinSegwitTransaction {
    let version: Int32
    let lockTime: UInt32
    let inputs: [BitcoinTransactionInput]
    let outputs: [BitcoinTransactionOutput]

    nonisolated func serializedHex() throws -> String {
        let data = try serialized(includeWitness: true)
        return data.hexString
    }

    private nonisolated func serialized(includeWitness: Bool) throws -> Data {
        var data = Data()
        data.append(version.littleEndianData)
        if includeWitness {
            data.append(0x00)
            data.append(0x01)
        }
        data.append(varInt(inputs.count))
        for input in inputs {
            data.append(input.txid.reversedHexData)
            data.append(UInt32(input.vout).littleEndianData)
            data.append(varInt(0))
            data.append(input.sequence.littleEndianData)
        }
        data.append(varInt(outputs.count))
        for output in outputs {
            data.append(UInt64(output.value).littleEndianData)
            data.append(varInt(output.scriptPubKey.count))
            data.append(output.scriptPubKey)
        }
        if includeWitness {
            for index in inputs.indices {
                let signature = try signatureForInput(at: index)
                data.append(varInt(2))
                data.append(varInt(signature.count))
                data.append(signature)
                data.append(varInt(inputs[index].compressedPublicKey.count))
                data.append(inputs[index].compressedPublicKey)
            }
        }
        data.append(lockTime.littleEndianData)
        return data
    }

    private nonisolated func signatureForInput(at index: Int) throws -> Data {
        let input = inputs[index]
        let sighash = try sighashForInput(at: index)
        let signatureDER = try BitcoinSigner.sign(messageHash: sighash, privateKey: input.privateKey)
        return signatureDER + Data([0x01])
    }

    private nonisolated func sighashForInput(at index: Int) throws -> Data {
        let input = inputs[index]
        let hashPrevouts = doubleSHA256(Data(inputs.flatMap { txInput in
            Array(txInput.txid.reversedHexData) + UInt32(txInput.vout).littleEndianBytes
        }))
        let hashSequence = doubleSHA256(Data(inputs.flatMap { $0.sequence.littleEndianBytes }))
        let hashOutputs = doubleSHA256(Data(outputs.flatMap { output in
            UInt64(output.value).littleEndianBytes
                + varInt(output.scriptPubKey.count)
                + Array(output.scriptPubKey)
        }))

        var preimage = Data()
        preimage.append(version.littleEndianData)
        preimage.append(hashPrevouts)
        preimage.append(hashSequence)
        preimage.append(input.txid.reversedHexData)
        preimage.append(UInt32(input.vout).littleEndianData)
        preimage.append(varInt(input.scriptCode.count))
        preimage.append(input.scriptCode)
        preimage.append(UInt64(input.value).littleEndianData)
        preimage.append(input.sequence.littleEndianData)
        preimage.append(hashOutputs)
        preimage.append(lockTime.littleEndianData)
        preimage.append(UInt32(1).littleEndianData)
        return doubleSHA256(preimage)
    }
}

private enum BitcoinSigner {
    nonisolated static func sign(messageHash: Data, privateKey: Data) throws -> Data {
        guard
            privateKey.count == 32,
            messageHash.count == 32,
            let context = secp256k1_context_create(UInt32(SECP256K1_CONTEXT_SIGN))
        else {
            throw BitcoinChainError.signingFailed
        }

        defer { secp256k1_context_destroy(context) }

        var signature = secp256k1_ecdsa_signature()
        let signed = privateKey.withUnsafeBytes { privateBytes in
            messageHash.withUnsafeBytes { messageBytes in
                secp256k1_ecdsa_sign(
                    context,
                    &signature,
                    messageBytes.bindMemory(to: UInt8.self).baseAddress!,
                    privateBytes.bindMemory(to: UInt8.self).baseAddress!,
                    nil,
                    nil
                )
            }
        }
        guard signed == 1 else {
            throw BitcoinChainError.signingFailed
        }

        var normalizedSignature = secp256k1_ecdsa_signature()
        secp256k1_ecdsa_signature_normalize(context, &normalizedSignature, &signature)

        var output = [UInt8](repeating: 0, count: 72)
        var outputLength = output.count
        let serialized = secp256k1_ecdsa_signature_serialize_der(
            context,
            &output,
            &outputLength,
            &normalizedSignature
        )
        guard serialized == 1 else {
            throw BitcoinChainError.signingFailed
        }

        return Data(output.prefix(outputLength))
    }
}

private struct BitcoinSegwitAddress {
    let hrp: String
    let version: UInt8
    let program: Data

    nonisolated static func decode(_ address: String) throws -> BitcoinSegwitAddress {
        let normalized = address.lowercased()
        guard let separatorIndex = normalized.lastIndex(of: "1") else {
            throw BitcoinChainError.invalidRecipientAddress
        }
        let hrp = String(normalized[..<separatorIndex])
        let dataPart = normalized[normalized.index(after: separatorIndex)...]
        guard !hrp.isEmpty, dataPart.count >= 6 else {
            throw BitcoinChainError.invalidRecipientAddress
        }

        let values = try dataPart.map { character -> UInt8 in
            guard let index = Bech32SegwitAddressEncoder.alphabet.firstIndex(of: character) else {
                throw BitcoinChainError.invalidRecipientAddress
            }
            return UInt8(Bech32SegwitAddressEncoder.alphabet.distance(from: Bech32SegwitAddressEncoder.alphabet.startIndex, to: index))
        }

        let checksum = Array(values.suffix(6))
        let payload = Array(values.dropLast(6))
        let constant = payload.first == 0 ? UInt32(1) : 0x2bc830a3
        let computed = Bech32SegwitAddressEncoder.createChecksum(hrp: hrp, values: payload, constant: constant)
        guard checksum == computed else {
            throw BitcoinChainError.invalidRecipientAddress
        }

        guard let version = payload.first else {
            throw BitcoinChainError.invalidRecipientAddress
        }
        let program = try convertBits(Data(payload.dropFirst()), from: 5, to: 8, pad: false)
        guard !program.isEmpty else {
            throw BitcoinChainError.invalidRecipientAddress
        }

        return BitcoinSegwitAddress(hrp: hrp, version: version, program: Data(program))
    }

    private nonisolated static func convertBits(_ data: Data, from: Int, to: Int, pad: Bool) throws -> [UInt8] {
        var accumulator = 0
        var bits = 0
        let maxValue = (1 << to) - 1
        let maxAccumulator = (1 << (from + to - 1)) - 1
        var result: [UInt8] = []

        for byte in data {
            accumulator = ((accumulator << from) | Int(byte)) & maxAccumulator
            bits += from
            while bits >= to {
                bits -= to
                result.append(UInt8((accumulator >> bits) & maxValue))
            }
        }

        if pad {
            if bits > 0 {
                result.append(UInt8((accumulator << (to - bits)) & maxValue))
            }
        } else if bits >= from || ((accumulator << (to - bits)) & maxValue) != 0 {
            throw BitcoinChainError.invalidRecipientAddress
        }

        return result
    }
}

private func varInt(_ value: Int) -> Data {
    if value < 0xfd {
        return Data([UInt8(value)])
    }
    if value <= 0xffff {
        return Data([0xfd]) + UInt16(value).littleEndianData
    }
    if value <= 0xffff_ffff {
        return Data([0xfe]) + UInt32(value).littleEndianData
    }
    return Data([0xff]) + UInt64(value).littleEndianData
}

private extension FixedWidthInteger {
    var littleEndianBytes: [UInt8] {
        withUnsafeBytes(of: self.littleEndian, Array.init)
    }

    var littleEndianData: Data {
        Data(littleEndianBytes)
    }
}

private extension Data {
    var reversedHexBytes: [UInt8] {
        Array(reversed())
    }
}

private extension String {
    var reversedHexData: Data {
        (try? Data(hexString: self).reversedData()) ?? Data()
    }
}

private extension Data {
    func reversedData() -> Data {
        Data(reversed())
    }
}

private func doubleSHA256(_ data: Data) -> Data {
    let first = SHA256.hash(data: data)
    return Data(SHA256.hash(data: Data(first)))
}
