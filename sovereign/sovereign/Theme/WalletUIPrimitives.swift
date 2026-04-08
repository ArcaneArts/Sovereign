//
//  WalletUIPrimitives.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Charts
import SwiftUI

struct WalletIconGlassLabel: View {
    let systemName: String
    var font: Font = .headline
    var dimension: CGFloat = 42

    var body: some View {
        Image(systemName: systemName)
            .font(font)
            .foregroundStyle(WalletTheme.primaryText)
            .frame(width: dimension, height: dimension)
            .background(iconBackground)
            .contentShape(Circle())
    }

    private var iconBackground: some View {
        Circle()
            .fill(WalletTheme.glassFill)
            .overlay(
                Circle()
                    .stroke(WalletTheme.glassStroke, lineWidth: 1)
            )
            .glassEffect(.regular.interactive(), in: .circle)
    }
}

struct BackupStatusBadge: View {
    let state: GroupBackupState

    var body: some View {
        Text(state.shortLabel)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(backgroundColor, in: Capsule())
            .foregroundStyle(foregroundColor)
    }

    private var backgroundColor: Color {
        switch state.status {
        case .backedUp:
            return WalletTheme.positive.opacity(0.18)
        case .pendingBackup:
            return WalletTheme.warning.opacity(0.18)
        case .backupFailed:
            return WalletTheme.negative.opacity(0.18)
        case .cloudUnavailable:
            return WalletTheme.warning.opacity(0.18)
        case .restoring:
            return WalletTheme.accent.opacity(0.18)
        case .notApplicable:
            return WalletTheme.glassFill
        }
    }

    private var foregroundColor: Color {
        switch state.status {
        case .backedUp:
            return WalletTheme.positive
        case .pendingBackup:
            return WalletTheme.warning
        case .backupFailed:
            return WalletTheme.negative
        case .cloudUnavailable:
            return WalletTheme.warning
        case .restoring:
            return WalletTheme.accent
        case .notApplicable:
            return WalletTheme.secondaryText
        }
    }
}

struct ChartRangePicker: View {
    let selectedRange: ChartRange
    let onSelect: (ChartRange) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ChartRange.allCases) { range in
                    Button {
                        onSelect(range)
                    } label: {
                        Text(range.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(
                                selectedRange == range
                                    ? WalletTheme.primaryText
                                    : WalletTheme.secondaryText
                            )
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .frame(minWidth: 48)
                            .background(
                                Capsule()
                                    .fill(
                                        selectedRange == range
                                            ? WalletTheme.accent.opacity(0.24)
                                            : WalletTheme.glassFill
                                    )
                            )
                            .overlay(
                                Capsule()
                                    .stroke(
                                        selectedRange == range
                                            ? WalletTheme.accent.opacity(0.75)
                                            : WalletTheme.glassStroke,
                                        lineWidth: 1
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct ValueHistoryChart: View {
    let points: [PortfolioValuePoint]
    let lineColor: Color
    let yAxisLabel: (Double) -> String

    var body: some View {
        Chart(points) { point in
            AreaMark(
                x: .value("Time", point.timestamp),
                y: .value("USD", point.valueUSD)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [WalletTheme.chartAreaTop, WalletTheme.chartAreaBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            LineMark(
                x: .value("Time", point.timestamp),
                y: .value("USD", point.valueUSD)
            )
            .foregroundStyle(lineColor)
            .lineStyle(.init(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 220)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(WalletTheme.divider)
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(yAxisLabel(amount))
                            .foregroundStyle(WalletTheme.secondaryText)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(WalletTheme.divider)
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .foregroundStyle(WalletTheme.secondaryText)
            }
        }
    }
}

private struct WalletScrollContentLayoutModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .contentMargins(.top, 0, for: .scrollContent)
            .contentMargins(.bottom, 32, for: .scrollContent)
    }
}

private struct WalletSectionCardModifier: ViewModifier {
    let fillOpacity: Double
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(WalletTheme.cardFill.opacity(min(max(fillOpacity / 0.07, 0.6), 1.0)))
            )
    }
}

private struct WalletHeroSurfaceModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(WalletTheme.panelGradient)
            )
    }
}

extension View {
    func walletScrollContentLayout() -> some View {
        modifier(WalletScrollContentLayoutModifier())
    }

    func walletSectionCard(fillOpacity: Double = 0.07, cornerRadius: CGFloat = 28) -> some View {
        modifier(WalletSectionCardModifier(fillOpacity: fillOpacity, cornerRadius: cornerRadius))
    }

    func walletHeroSurface() -> some View {
        modifier(WalletHeroSurfaceModifier())
    }
}
