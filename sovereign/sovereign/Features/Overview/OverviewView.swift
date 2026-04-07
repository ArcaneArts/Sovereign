//
//  OverviewView.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Charts
import SwiftUI

struct OverviewView: View {
    @Bindable var store: WalletSelectionStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                overviewHeader

                if let snapshot = store.portfolioOverview.snapshot {
                    if snapshot.slices.isEmpty {
                        emptyLiveWalletsCard
                    } else {
                        totalChartCard(snapshot: snapshot)
                        pieDistributionCard(snapshot: snapshot)
                        walletsByValueCard(snapshot: snapshot)
                    }
                } else if store.portfolioOverview.isLoading {
                    loadingCard
                } else {
                    emptyLiveWalletsCard
                }
            }
        }
        .walletScrollContentLayout()
    }

    private var overviewHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Overview")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(WalletTheme.primaryText)

            Text("Your live mainnet wallets, distribution, and reconstructed USD history.")
                .font(.subheadline)
                .foregroundStyle(WalletTheme.secondaryText)

            if let snapshot = store.portfolioOverview.snapshot {
                Text(currencyString(snapshot.totalValueUSD))
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .foregroundStyle(WalletTheme.primaryText)

                if let change = snapshot.total24hChangePercentage {
                    Text(changeBadgeText(change))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(change >= 0 ? WalletTheme.positive : WalletTheme.negative)
                } else {
                    Text("24h change unavailable")
                        .font(.subheadline)
                        .foregroundStyle(WalletTheme.secondaryText)
                }
            } else if store.portfolioOverview.isLoading {
                ProgressView("Loading portfolio value")
                    .tint(WalletTheme.accent)
                    .foregroundStyle(WalletTheme.secondaryText)
            }
        }
        .walletHeroSurface()
    }

    private func totalChartCard(snapshot: PortfolioSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("USD Value")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            Text(currencyString(snapshot.totalValueUSD))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(WalletTheme.primaryText)

            ValueHistoryChart(
                points: snapshot.totalSeries,
                lineColor: WalletTheme.chartPrimaryLine,
                yAxisLabel: shortCurrencyString
            )

            ChartRangePicker(selectedRange: store.portfolioOverview.selectedRange, onSelect: updateRange)
        }
        .walletSectionCard()
    }

    private func pieDistributionCard(snapshot: PortfolioSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Distribution")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            Chart(Array(snapshot.slices.enumerated()), id: \.element.walletID) { index, slice in
                SectorMark(
                    angle: .value("Value", slice.currentValueUSD),
                    innerRadius: .ratio(0.58),
                    angularInset: 2
                )
                .foregroundStyle(sliceColor(index))
                .cornerRadius(6)
            }
            .frame(height: 220)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(snapshot.slices.enumerated()), id: \.element.walletID) { index, slice in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(sliceColor(index))
                            .frame(width: 10, height: 10)

                        Text(slice.walletName)
                            .font(.headline)
                            .foregroundStyle(WalletTheme.primaryText)

                        Spacer()

                        Text(currencyString(slice.currentValueUSD))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(WalletTheme.secondaryText)
                    }
                }
            }
        }
        .walletSectionCard()
    }

    private func walletsByValueCard(snapshot: PortfolioSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Wallets")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            ForEach(snapshot.walletSeries) { series in
                Button {
                    store.openWalletFromOverview(series.walletID)
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: series.chain.systemImage)
                            .font(.title3)
                            .foregroundStyle(WalletTheme.primaryText)
                            .frame(width: 30)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(series.walletName)
                                .font(.headline)
                                .foregroundStyle(WalletTheme.primaryText)

                            Text(series.currentBalanceDisplay)
                                .font(.subheadline)
                                .foregroundStyle(WalletTheme.secondaryText)

                            if series.isPartialHistory {
                                Text("Partial history")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(WalletTheme.warning)
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 4) {
                            Text(currencyString(series.currentValueUSD))
                                .font(.headline)
                                .foregroundStyle(WalletTheme.primaryText)

                            if let quote = series.latestPriceQuote {
                                Text("$\(quote.usdPrice.formatted(.number.precision(.fractionLength(2)))) / \(series.chain.shortLabel)")
                                    .font(.caption)
                                    .foregroundStyle(WalletTheme.secondaryText)
                            }
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(WalletTheme.cardFill))
                }
                .buttonStyle(.plain)
            }
        }
        .walletSectionCard()
    }

    private var emptyLiveWalletsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No live wallets yet")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            Text("Create or import a live mainnet wallet to see distribution and USD charts here.")
                .font(.subheadline)
                .foregroundStyle(WalletTheme.secondaryText)
        }
        .walletSectionCard()
    }

    private var loadingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView()
                .tint(WalletTheme.accent)
            Text("Refreshing market prices and portfolio history")
                .font(.subheadline)
                .foregroundStyle(WalletTheme.secondaryText)
        }
        .walletSectionCard()
    }

    private func updateRange(_ range: ChartRange) {
        Task {
            await store.portfolioOverview.updateRange(
                range,
                wallets: store.wallets,
                groups: store.groups,
                runtimeStates: store.runtimeStates
            )
        }
    }

    private func currencyString(_ amount: Double) -> String {
        amount.formatted(
            .currency(code: "USD")
            .precision(.fractionLength(amount >= 1_000 ? 0 : 2))
        )
    }

    private func shortCurrencyString(_ amount: Double) -> String {
        if amount >= 1_000_000 {
            return "$\(String(format: "%.1fM", amount / 1_000_000))"
        }
        if amount >= 1_000 {
            return "$\(String(format: "%.1fK", amount / 1_000))"
        }
        return currencyString(amount)
    }

    private func changeBadgeText(_ change: Double) -> String {
        let sign = change >= 0 ? "+" : ""
        return "\(sign)\(change.formatted(.number.precision(.fractionLength(2))))% in 24h"
    }

    private func sliceColor(_ index: Int) -> Color {
        let colors = WalletTheme.chartPalette
        return colors[index % colors.count]
    }
}
