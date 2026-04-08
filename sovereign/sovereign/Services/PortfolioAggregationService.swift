//
//  PortfolioAggregationService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

actor PortfolioAggregationService {
    private let marketPriceService: MarketPriceService

    init(marketPriceService: MarketPriceService) {
        self.marketPriceService = marketPriceService
    }

    func snapshot(
        wallets: [WalletEntryRecord],
        groups: [CustodyGroupRecord],
        runtimeStates: [WalletRuntimeStateRecord],
        range: ChartRange,
        now: Date = .now
    ) async throws -> PortfolioSnapshot {
        let liveWallets = wallets.filter { wallet in
            guard wallet.network == .mainnet, wallet.isLiveProvisioned, wallet.isArchived == false else { return false }
            guard let group = groups.first(where: { $0.id == wallet.groupID }) else { return false }
            return group.kind != .hardware && group.isArchived == false
        }

        let runtimeLookup = Dictionary(uniqueKeysWithValues: runtimeStates.map { ($0.walletID, $0) })
        let walletLookup = Dictionary(uniqueKeysWithValues: liveWallets.map { ($0.id, $0) })
        let chains = Array(Set(liveWallets.map(\.chain))).sorted { $0.rawValue < $1.rawValue }
        let spotQuotes = try await marketPriceService.spotQuotes(for: chains)
        let historicalPrices = try await marketPriceService.historicalPrices(for: chains, range: range, now: now)

        let walletSeries = liveWallets.compactMap { wallet -> WalletValueSeries? in
            guard let runtimeState = runtimeLookup[wallet.id] else { return nil }
            return makeWalletSeries(
                wallet: wallet,
                runtimeState: runtimeState,
                spotQuote: spotQuotes[wallet.chain],
                historicalPrices: historicalPrices[wallet.chain] ?? [],
                range: range,
                now: now
            )
        }
        .sorted { $0.currentValueUSD > $1.currentValueUSD }

        let statisticsSeries = deduplicatedStatisticsSeries(
            from: walletSeries,
            walletLookup: walletLookup,
            runtimeLookup: runtimeLookup
        )

        let slices = statisticsSeries.map {
            PortfolioSlice(
                walletID: $0.walletID,
                walletName: $0.walletName,
                chain: $0.chain,
                currentValueUSD: $0.currentValueUSD,
                currentBalanceDisplay: $0.currentBalanceDisplay
            )
        }
        let totalSeries = aggregateTotalSeries(from: statisticsSeries, range: range, now: now)
        let totalValueUSD = slices.reduce(0) { $0 + $1.currentValueUSD }
        let total24hChangePercentage = aggregate24hChange(for: statisticsSeries)

        return PortfolioSnapshot(
            range: range,
            totalValueUSD: totalValueUSD,
            total24hChangePercentage: total24hChangePercentage,
            slices: slices,
            totalSeries: totalSeries,
            walletSeries: walletSeries,
            updatedAt: now
        )
    }

    private func makeWalletSeries(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        spotQuote: MarketSpotPriceQuote?,
        historicalPrices: [HistoricalPricePoint],
        range: ChartRange,
        now: Date
    ) -> WalletValueSeries {
        let currentBalanceAtomic = runtimeState.balanceSnapshot?.confirmedAtomic ?? "0"
        let currentPrice = spotQuote?.usdPrice ?? historicalPrices.last?.usdPrice ?? 0
        let currentUnits = amountUnits(fromAtomic: currentBalanceAtomic, chain: wallet.chain)
        let currentValueUSD = currentUnits * currentPrice
        let currentBalanceDisplay = "\(ChainAmount.displayString(atomic: currentBalanceAtomic, decimals: wallet.chain.decimals, maximumFractionDigits: wallet.chain == .bitcoin ? 8 : 6)) \(wallet.chain.shortLabel)"

        let allActivity = (runtimeState.activity + runtimeState.lightningActivity)
            .filter {
                $0.status != .failed
                && $0.amountAtomic != nil
                && $0.timestamp != nil
            }
            .sorted { ($0.timestamp ?? .distantPast) < ($1.timestamp ?? .distantPast) }

        let startDate = range.startDate(relativeTo: now)
        let earliestActivityDate = allActivity.first?.timestamp
        let hasCurrentHoldings = ChainAmount.compareAtomic(currentBalanceAtomic, "0") == .orderedDescending
        let effectiveStartDate = max(startDate, earliestActivityDate ?? now)
        let isPartialHistory = earliestActivityDate.map { $0 > startDate } ?? hasCurrentHoldings

        let relevantPricePoints = historicalPrices
            .filter { $0.timestamp >= effectiveStartDate && $0.timestamp <= now }
            .sorted { $0.timestamp < $1.timestamp }

        let chartPoints: [PortfolioValuePoint]
        if relevantPricePoints.isEmpty {
            chartPoints = [PortfolioValuePoint(timestamp: now, valueUSD: currentValueUSD)]
        } else {
            chartPoints = relevantPricePoints.map { pricePoint in
                let unitsAtTime = reconstructedUnitsAtTime(
                    currentUnits: currentUnits,
                    activities: allActivity,
                    timestamp: pricePoint.timestamp,
                    chain: wallet.chain
                )
                return PortfolioValuePoint(
                    timestamp: pricePoint.timestamp,
                    valueUSD: max(unitsAtTime, 0) * pricePoint.usdPrice
                )
            }
        }

        return WalletValueSeries(
            walletID: wallet.id,
            walletName: wallet.name,
            chain: wallet.chain,
            network: wallet.network,
            points: chartPoints,
            currentValueUSD: currentValueUSD,
            currentBalanceDisplay: currentBalanceDisplay,
            isPartialHistory: isPartialHistory,
            latestPriceQuote: spotQuote
        )
    }

    private func reconstructedUnitsAtTime(
        currentUnits: Double,
        activities: [WalletActivityRecord],
        timestamp: Date,
        chain: WalletChain
    ) -> Double {
        activities.reduce(currentUnits) { balance, activity in
            guard let activityTimestamp = activity.timestamp, activityTimestamp > timestamp else {
                return balance
            }
            guard let amountAtomic = activity.amountAtomic else { return balance }
            let delta = amountUnits(fromAtomic: amountAtomic, chain: chain)
            switch activity.direction {
            case .incoming:
                return balance - delta
            case .outgoing:
                return balance + delta
            case .selfTransfer, .unknown:
                return balance
            }
        }
    }

    private func aggregateTotalSeries(
        from walletSeries: [WalletValueSeries],
        range: ChartRange,
        now: Date
    ) -> [PortfolioValuePoint] {
        guard walletSeries.isEmpty == false else { return [] }
        let startDate = range.startDate(relativeTo: now)
        let steps = max(range.suggestedStepCount, 2)
        let totalInterval = now.timeIntervalSince(startDate)
        let stride = totalInterval / Double(steps - 1)

        return (0..<steps).map { index in
            let timestamp = index == steps - 1
                ? now
                : startDate.addingTimeInterval(Double(index) * stride)
            let totalValue = walletSeries.reduce(0) { result, series in
                result + value(at: timestamp, in: series.points)
            }
            return PortfolioValuePoint(timestamp: timestamp, valueUSD: totalValue)
        }
    }

    private func value(at timestamp: Date, in points: [PortfolioValuePoint]) -> Double {
        guard let first = points.first else { return 0 }
        if timestamp <= first.timestamp {
            return first.valueUSD
        }

        var latest = first.valueUSD
        for point in points where point.timestamp <= timestamp {
            latest = point.valueUSD
        }
        return latest
    }

    private func aggregate24hChange(for walletSeries: [WalletValueSeries]) -> Double? {
        let weightedQuotes = walletSeries.compactMap { series -> (value: Double, change: Double)? in
            guard
                let quote = series.latestPriceQuote,
                let change = quote.usd24hChangePercentage
            else {
                return nil
            }
            return (series.currentValueUSD, change)
        }

        let totalValue = weightedQuotes.reduce(0) { $0 + $1.value }
        guard totalValue > 0 else { return nil }
        let weightedChange = weightedQuotes.reduce(0) { result, item in
            result + ((item.value / totalValue) * item.change)
        }
        return weightedChange
    }

    private func amountUnits(fromAtomic atomic: String, chain: WalletChain) -> Double {
        let display = ChainAmount.displayString(
            atomic: atomic,
            decimals: chain.decimals,
            maximumFractionDigits: chain.decimals
        )
        return NSDecimalNumber(string: display).doubleValue
    }

    private func deduplicatedStatisticsSeries(
        from walletSeries: [WalletValueSeries],
        walletLookup: [UUID: WalletEntryRecord],
        runtimeLookup: [UUID: WalletRuntimeStateRecord]
    ) -> [WalletValueSeries] {
        var representativeByIdentity: [String: WalletValueSeries] = [:]

        for series in walletSeries {
            let identity = portfolioStatisticsIdentity(
                for: walletLookup[series.walletID],
                runtimeState: runtimeLookup[series.walletID],
                walletID: series.walletID
            )

            guard let existing = representativeByIdentity[identity] else {
                representativeByIdentity[identity] = series
                continue
            }

            if shouldPreferStatisticsRepresentative(
                candidate: series,
                existing: existing,
                walletLookup: walletLookup,
                runtimeLookup: runtimeLookup
            ) {
                representativeByIdentity[identity] = series
            }
        }

        return representativeByIdentity.values.sorted { $0.currentValueUSD > $1.currentValueUSD }
    }

    private func portfolioStatisticsIdentity(
        for wallet: WalletEntryRecord?,
        runtimeState: WalletRuntimeStateRecord?,
        walletID: UUID
    ) -> String {
        let canonicalAddress = (
            wallet?.primaryReceiveAddress ??
            wallet?.secondaryReceiveAddress ??
            runtimeState?.receiveAddress ??
            runtimeState?.secondaryReceiveAddress
        )?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()

        guard
            let wallet,
            let canonicalAddress,
            canonicalAddress.isEmpty == false
        else {
            return "wallet:\(walletID.uuidString.lowercased())"
        }

        return [
            wallet.chain.rawValue,
            wallet.network.rawValue,
            canonicalAddress,
        ].joined(separator: "|")
    }

    private func shouldPreferStatisticsRepresentative(
        candidate: WalletValueSeries,
        existing: WalletValueSeries,
        walletLookup: [UUID: WalletEntryRecord],
        runtimeLookup: [UUID: WalletRuntimeStateRecord]
    ) -> Bool {
        if candidate.currentValueUSD != existing.currentValueUSD {
            return candidate.currentValueUSD > existing.currentValueUSD
        }

        if candidate.points.count != existing.points.count {
            return candidate.points.count > existing.points.count
        }

        let candidateSyncedAt = runtimeLookup[candidate.walletID]?.lastSyncedAt ?? .distantPast
        let existingSyncedAt = runtimeLookup[existing.walletID]?.lastSyncedAt ?? .distantPast
        if candidateSyncedAt != existingSyncedAt {
            return candidateSyncedAt > existingSyncedAt
        }

        let candidateTouchedAt = walletLookup[candidate.walletID]?.lastOpenedAt
            ?? walletLookup[candidate.walletID]?.modifiedAt
            ?? .distantPast
        let existingTouchedAt = walletLookup[existing.walletID]?.lastOpenedAt
            ?? walletLookup[existing.walletID]?.modifiedAt
            ?? .distantPast
        if candidateTouchedAt != existingTouchedAt {
            return candidateTouchedAt > existingTouchedAt
        }

        return candidate.walletID.uuidString < existing.walletID.uuidString
    }
}
