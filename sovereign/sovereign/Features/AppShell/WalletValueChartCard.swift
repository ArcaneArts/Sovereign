//
//  WalletValueChartCard.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct WalletValueChartCard: View {
    @Bindable var store: WalletSelectionStore
    let series: WalletValueSeries

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("USD Value")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(WalletTheme.primaryText)

                Spacer()

                if series.isPartialHistory {
                    Text("Partial history")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WalletTheme.warning)
                }
            }

            Text(currencyString(currentValueUSD))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(WalletTheme.primaryText)

            ValueHistoryChart(
                points: series.points,
                lineColor: WalletTheme.chartPrimaryLine,
                yAxisLabel: currencyString
            )

            ChartRangePicker(selectedRange: store.portfolioOverview.selectedRange) { range in
                store.refreshPortfolioRange(range)
            }
        }
        .walletSectionCard()
    }

    private var currentValueUSD: Double {
        series.points.last?.valueUSD ?? 0
    }

    private func currencyString(_ amount: Double) -> String {
        amount.formatted(
            .currency(code: "USD")
                .precision(.fractionLength(amount >= 1_000 ? 0 : 2))
        )
    }
}
