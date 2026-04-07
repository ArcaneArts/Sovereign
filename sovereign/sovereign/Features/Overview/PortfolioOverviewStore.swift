//
//  PortfolioOverviewStore.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation
import Observation

@MainActor
@Observable
final class PortfolioOverviewStore {
    private let aggregationService: PortfolioAggregationService

    var selectedRange: ChartRange = .oneDay
    var snapshot: PortfolioSnapshot?
    var isLoading = false
    var errorMessage: String?

    init(aggregationService: PortfolioAggregationService) {
        self.aggregationService = aggregationService
    }

    func refresh(
        wallets: [WalletEntryRecord],
        groups: [CustodyGroupRecord],
        runtimeStates: [WalletRuntimeStateRecord]
    ) async {
        isLoading = true
        errorMessage = nil

        do {
            snapshot = try await aggregationService.snapshot(
                wallets: wallets,
                groups: groups,
                runtimeStates: runtimeStates,
                range: selectedRange
            )
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    func updateRange(
        _ range: ChartRange,
        wallets: [WalletEntryRecord],
        groups: [CustodyGroupRecord],
        runtimeStates: [WalletRuntimeStateRecord]
    ) async {
        guard selectedRange != range else { return }
        selectedRange = range
        await refresh(wallets: wallets, groups: groups, runtimeStates: runtimeStates)
    }

    func series(for walletID: UUID) -> WalletValueSeries? {
        snapshot?.walletSeries.first(where: { $0.walletID == walletID })
    }
}
