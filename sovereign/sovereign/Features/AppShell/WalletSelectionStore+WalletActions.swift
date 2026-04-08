//
//  WalletSelectionStore+WalletActions.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

extension WalletSelectionStore {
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

    func refreshPortfolioRange(_ range: ChartRange) {
        Task {
            await portfolioOverview.updateRange(
                range,
                wallets: wallets,
                groups: groups,
                runtimeStates: runtimeStates
            )
        }
    }

    func prepareSendQuote() async {
        sendComposer.errorMessage = nil
        sendComposer.quote = nil
        sendComposer.submittedTransaction = nil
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

            sendComposer.quote = nil
            sendComposer.errorMessage = nil
            sendComposer.submittedTransaction = SubmittedTransactionSummary(
                txid: result.txid,
                explorerURL: transactionExplorerURL(for: request.wallet, txid: result.txid),
                explorerLabel: transactionExplorerLabel(for: request.wallet)
            )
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

    func makeSelectedSendRequest() throws -> SelectedSendRequest? {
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

    func transactionExplorerURL(for wallet: WalletEntryRecord, txid: String) -> URL? {
        switch wallet.chain {
        case .bitcoin:
            return nil
        case .monad:
            let base = wallet.network == .testnet
                ? "https://testnet.monadscan.com"
                : "https://monadscan.com"
            return URL(string: "\(base)/tx/\(txid)")
        }
    }

    func transactionExplorerLabel(for wallet: WalletEntryRecord) -> String? {
        switch wallet.chain {
        case .bitcoin:
            return nil
        case .monad:
            return "View on MonadScan"
        }
    }

    func formattedAtomic(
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
