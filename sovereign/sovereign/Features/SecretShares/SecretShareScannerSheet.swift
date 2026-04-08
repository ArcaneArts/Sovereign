//
//  SecretShareScannerSheet.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI
#if os(iOS)
import Vision
import VisionKit
#endif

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
