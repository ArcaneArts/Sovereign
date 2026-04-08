//
//  SecretShareViews.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
#if os(iOS)
import Vision
import VisionKit
#endif

struct SecretShareExportPayload: Identifiable {
    let id = UUID()
    let groupName: String
    let normalizedPhrase: String
}

struct SecretShareExportView: View {
    private enum Step: Int {
        case configuration
        case passwords
        case review
    }

    let payload: SecretShareExportPayload
    let secretShareService: SecretShareService

    @Environment(\.dismiss) private var dismiss
    @State private var step: Step = .configuration
    @State private var configuration = SecretShareExportConfiguration()
    @State private var sharePasswords = Array(repeating: "", count: SecretShareExportConfiguration.defaultTotalShares)
    @State private var bulkPassword = ""
    @State private var currentReviewIndex = 0
    @State private var exportErrorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header

                    switch step {
                    case .configuration:
                        configurationStep
                    case .passwords:
                        passwordStep
                    case .review:
                        reviewStep
                    }

                    if let exportErrorMessage {
                        Text(exportErrorMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(WalletTheme.negative)
                    }
                }
                .padding(24)
            }
            .background(WalletTheme.panelGradient.ignoresSafeArea())
            .navigationTitle("Secret Shares")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(step == .review ? "Done" : "Cancel") {
                        dismiss()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                footer
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .background(.clear)
            }
            .onChange(of: configuration.totalShares) { _, totalShares in
                syncPasswordCount(to: totalShares)
                if configuration.threshold > totalShares {
                    configuration.threshold = totalShares
                }
                if currentReviewIndex >= totalShares {
                    currentReviewIndex = max(0, totalShares - 1)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(payload.groupName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            Text(stepSubtitle)
                .font(.subheadline)
                .foregroundStyle(WalletTheme.secondaryText)
        }
    }

    private var stepSubtitle: String {
        switch step {
        case .configuration:
            return "Choose how many shares to create and how many are required to recover this phrase."
        case .passwords:
            return "Leave any share blank to export it without a password, or protect individual shares before export."
        case .review:
            return "Review each share, scan its QR, or copy the share code."
        }
    }

    private var configurationStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            SecretShareCard {
                VStack(alignment: .leading, spacing: 14) {
                    Stepper(value: $configuration.totalShares, in: SecretShareExportConfiguration.uiShareCountRange) {
                        LabeledContent("Total shares", value: "\(configuration.totalShares)")
                            .foregroundStyle(WalletTheme.primaryText)
                    }

                    Stepper(value: $configuration.threshold, in: SecretShareExportConfiguration.uiThresholdRange.clamped(to: 2...configuration.totalShares)) {
                        LabeledContent("Threshold", value: "\(configuration.threshold)")
                            .foregroundStyle(WalletTheme.primaryText)
                    }
                }
            }

            Text("Default export is 3 of 5. You can generate between 2 and 128 shares, and the threshold cannot exceed the total.")
                .font(.footnote)
                .foregroundStyle(WalletTheme.secondaryText)
        }
    }

    private var passwordStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            SecretShareCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Apply the same password to every share")
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)

                    SecureField("Optional password for all shares", text: $bulkPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(14)
                        .background(WalletTheme.glassFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .foregroundStyle(WalletTheme.primaryText)

                    HStack(spacing: 12) {
                        Button("Apply to All") {
                            for index in sharePasswords.indices {
                                sharePasswords[index] = bulkPassword
                            }
                        }
                        .buttonStyle(.glass)

                        Button("Clear All") {
                            bulkPassword = ""
                            for index in sharePasswords.indices {
                                sharePasswords[index] = ""
                            }
                        }
                        .buttonStyle(.glass)
                    }
                }
            }

            ForEach(Array(sharePasswords.indices), id: \.self) { index in
                SecretShareCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Share \(index + 1)")
                            .font(.headline)
                            .foregroundStyle(WalletTheme.primaryText)

                        SecureField("Optional password", text: $sharePasswords[index])
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(14)
                            .background(WalletTheme.glassFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .foregroundStyle(WalletTheme.primaryText)

                        Text(sharePasswords[index].isEmpty ? "This share will be exported without a password." : "This share will require its password during recovery.")
                            .font(.footnote)
                            .foregroundStyle(sharePasswords[index].isEmpty ? WalletTheme.secondaryText : WalletTheme.warning)
                    }
                }
            }
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let exportedShares {
                let item = exportedShares[currentReviewIndex]
                let index = currentReviewIndex + 1

                SecretShareCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Share \(index) of \(exportedShares.count)")
                                .font(.headline)
                                .foregroundStyle(WalletTheme.primaryText)
                            Spacer()
                            SecretShareStatusPill(title: item.isEncrypted ? "Encrypted" : "Plain")
                        }

                        SecretShareQRCodeView(payload: item.exportPayload)

                        Text(item.exportPayload)
                            .font(.footnote.monospaced())
                            .foregroundStyle(WalletTheme.primaryText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(WalletTheme.glassFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                        Button {
                            UIPasteboard.general.string = item.exportPayload
                        } label: {
                            Label("Copy share code", systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }
                }

                HStack(spacing: 12) {
                    Button("Previous") {
                        currentReviewIndex = max(0, currentReviewIndex - 1)
                    }
                    .buttonStyle(.glass)
                    .disabled(currentReviewIndex == 0)

                    Button("Next") {
                        currentReviewIndex = min(exportedShares.count - 1, currentReviewIndex + 1)
                    }
                    .buttonStyle(.glass)
                    .disabled(currentReviewIndex == exportedShares.count - 1)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            if step != .configuration && step != .review {
                Button("Back") {
                    exportErrorMessage = nil
                    step = .configuration
                }
                .buttonStyle(.glass)
            }

            Spacer()

            if step == .review {
                EmptyView()
            } else {
                Button(step == .configuration ? "Continue" : "Review Shares") {
                    advance()
                }
                .buttonStyle(.glassProminent)
            }
        }
    }

    private var exportedShares: [SecretShareExportedItem]? {
        try? secretShareService.exportShares(
            normalizedPhrase: payload.normalizedPhrase,
            configuration: configuration,
            sharePasswords: sharePasswords
        )
    }

    private func advance() {
        exportErrorMessage = nil

        switch step {
        case .configuration:
            step = .passwords
        case .passwords:
            guard exportedShares != nil else {
                exportErrorMessage = "The secret shares could not be generated."
                return
            }
            currentReviewIndex = 0
            step = .review
        case .review:
            break
        }
    }

    private func syncPasswordCount(to totalShares: Int) {
        if sharePasswords.count < totalShares {
            sharePasswords.append(contentsOf: Array(repeating: "", count: totalShares - sharePasswords.count))
        } else if sharePasswords.count > totalShares {
            sharePasswords.removeLast(sharePasswords.count - totalShares)
        }
    }
}

struct SecretShareQRCodeView: View {
    let payload: String

    private let context = CIContext()
    private let filter = CIFilter.qrCodeGenerator()

    var body: some View {
        if let qrImage {
            Image(uiImage: qrImage)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 240, maxHeight: 240)
                .padding(16)
                .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .frame(maxWidth: .infinity)
        }
    }

    private var qrImage: UIImage? {
        filter.message = Data(payload.utf8)
        guard let outputImage = filter.outputImage else { return nil }
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

struct SecretShareCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WalletTheme.cardFill, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct SecretShareStatusPill: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(WalletTheme.primaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(WalletTheme.glassFill, in: Capsule())
    }
}

struct SecretShareScannerSheet: View {
    let onScan: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
#if os(iOS)
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    SecretShareScannerRepresentable { code in
                        onScan(code)
                        dismiss()
                    }
                } else {
                    SecretShareScannerUnavailableView()
                }
#else
                SecretShareScannerUnavailableView()
#endif
            }
            .navigationTitle("Scan Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct SecretShareScannerUnavailableView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 44))
                .foregroundStyle(WalletTheme.secondaryText)
            Text("QR scanning is unavailable on this device right now.")
                .font(.headline)
                .foregroundStyle(WalletTheme.primaryText)
                .multilineTextAlignment(.center)
            Text("Paste a share code instead.")
                .font(.subheadline)
                .foregroundStyle(WalletTheme.secondaryText)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WalletTheme.panelGradient.ignoresSafeArea())
    }
}

#if os(iOS)
private struct SecretShareScannerRepresentable: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        private var hasScannedCode = false

        init(onScan: @escaping (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didTapOn item: RecognizedItem
        ) {
            handle(item)
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            guard let first = addedItems.first else { return }
            handle(first)
        }

        private func handle(_ item: RecognizedItem) {
            guard !hasScannedCode else { return }
            guard case let .barcode(barcode) = item else { return }
            guard let payload = barcode.payloadStringValue else { return }
            hasScannedCode = true
            onScan(payload)
        }
    }
}
#endif

private extension ClosedRange where Bound == Int {
    func clamped(to other: ClosedRange<Int>) -> ClosedRange<Int> {
        let lower = Swift.max(lowerBound, other.lowerBound)
        let upper = Swift.max(lower, Swift.min(upperBound, other.upperBound))
        return lower...upper
    }
}
