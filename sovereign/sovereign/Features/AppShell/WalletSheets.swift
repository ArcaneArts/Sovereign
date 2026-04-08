//
//  WalletSheets.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct SendComposerView: View {
    @Bindable var store: WalletSelectionStore
    @Bindable var composer: WalletSendComposer
    @Environment(\.openURL) private var openURL

    init(store: WalletSelectionStore) {
        self.store = store
        self.composer = store.sendComposer
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let submittedTransaction = composer.submittedTransaction {
                        sendSuccessContent(submittedTransaction)
                    } else {
                        sendEditorContent
                    }
                }
                .padding(20)
            }
            .background(WalletTheme.panelGradient.ignoresSafeArea())
            .navigationTitle("Send")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(composer.submittedTransaction == nil ? "Cancel" : "Done") {
                        store.dismissSendComposer()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if composer.submittedTransaction != nil {
                        EmptyView()
                    } else if composer.quote == nil {
                        Button("Review") {
                            Task { await store.prepareSendQuote() }
                        }
                        .disabled(composer.isPreparing || composer.recipient.isEmpty || (!composer.useMaxAmount && composer.amountText.isEmpty))
                    } else {
                        Button("Send") {
                            Task { await store.submitSend() }
                        }
                        .disabled(composer.isSending)
                    }
                }
            }
            .onChange(of: composer.recipient) { _, _ in
                composer.quote = nil
                composer.submittedTransaction = nil
                composer.errorMessage = nil
            }
            .onChange(of: composer.amountText) { _, _ in
                composer.quote = nil
                composer.submittedTransaction = nil
                composer.errorMessage = nil
            }
            .onChange(of: composer.useMaxAmount) { _, _ in
                composer.quote = nil
                composer.submittedTransaction = nil
                composer.errorMessage = nil
            }
            .onChange(of: composer.feeTier) { _, _ in
                composer.quote = nil
                composer.submittedTransaction = nil
                composer.errorMessage = nil
            }
        }
    }

    private var sendEditorContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recipient")
                    .font(.headline)
                    .foregroundStyle(WalletTheme.primaryText)
                TextField("Address", text: $composer.recipient)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(14)
                    .background(WalletTheme.cardFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .foregroundStyle(WalletTheme.primaryText)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Amount")
                    .font(.headline)
                    .foregroundStyle(WalletTheme.primaryText)
                TextField("0.0", text: $composer.amountText)
                    .keyboardType(.decimalPad)
                    .padding(14)
                    .background(WalletTheme.cardFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .foregroundStyle(WalletTheme.primaryText)
                    .disabled(composer.useMaxAmount)

                Toggle("Use max balance", isOn: $composer.useMaxAmount)
                    .toggleStyle(.switch)
                    .foregroundStyle(WalletTheme.primaryText)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Speed")
                    .font(.headline)
                    .foregroundStyle(WalletTheme.primaryText)
                Picker("Fee tier", selection: $composer.feeTier) {
                    ForEach(SendFeeTier.allCases) { tier in
                        Text(tier.label).tag(tier)
                    }
                }
                .pickerStyle(.segmented)
            }

            if let quote = composer.quote, let wallet = store.selectedWallet {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Review")
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)
                    Text("Amount: \(store.formattedActivityAmount(quote.amountAtomic, for: wallet.chain) ?? quote.amountAtomic)")
                    Text("Fee: \(store.formattedActivityAmount(quote.feeAtomic, for: wallet.chain) ?? quote.feeAtomic)")
                    Text("Total: \(store.formattedActivityAmount(quote.totalAtomic, for: wallet.chain) ?? quote.totalAtomic)")
                    Text("To: \(quote.recipient)")
                        .font(.caption.monospaced())
                        .foregroundStyle(WalletTheme.secondaryText)
                }
                .font(.subheadline)
                .foregroundStyle(WalletTheme.primaryText)
                .padding(16)
                .background(WalletTheme.cardFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }

            if let errorMessage = composer.errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.negative)
            }
        }
    }

    private func sendSuccessContent(_ submittedTransaction: SubmittedTransactionSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Transaction submitted")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            Text(submittedTransaction.txid)
                .font(.footnote.monospaced())
                .foregroundStyle(WalletTheme.secondaryText)
                .textSelection(.enabled)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(WalletTheme.cardFill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            if let explorerURL = submittedTransaction.explorerURL, let explorerLabel = submittedTransaction.explorerLabel {
                Button {
                    openURL(explorerURL)
                } label: {
                    Label(explorerLabel, systemImage: "arrow.up.right.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
    }
}

struct ReceiveQRCodeSheet: View {
    let address: String
    let title: String

    private let context = CIContext()
    private let filter = CIFilter.qrCodeGenerator()

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(WalletTheme.primaryText)

                if let image = qrCodeImage {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260, maxHeight: 260)
                        .padding(18)
                        .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                }

                Text(address)
                    .font(.footnote.monospaced())
                    .foregroundStyle(WalletTheme.primaryText)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("selected-wallet-address")

                Button {
                    UIPasteboard.general.string = address
                } label: {
                    Label("Copy receive address", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)

                Spacer()
            }
            .padding(24)
            .background(WalletTheme.panelGradient.ignoresSafeArea())
            .navigationTitle("Receive")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var qrCodeImage: UIImage? {
        filter.message = Data(address.utf8)
        guard let outputImage = filter.outputImage else { return nil }
        let transformed = outputImage.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

struct RevealedSecretSheet: View {
    let payload: RevealedSecretPayload

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(payload.title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(WalletTheme.primaryText)

                Text(payload.secretValue)
                    .font(.body.monospaced())
                    .foregroundStyle(WalletTheme.primaryText)
                    .textSelection(.enabled)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(WalletTheme.cardFill)
                    )

                Spacer()
            }
            .padding(24)
            .background(WalletTheme.panelGradient.ignoresSafeArea())
        }
    }
}

struct RevealedSecretPayload: Identifiable {
    let title: String
    let secretValue: String

    var id: String { "\(title)-\(secretValue)" }
}

struct SecretMenuAction {
    let label: String
    let handler: () -> Void
}

struct QRCodePayload: Identifiable {
    let address: String
    let title: String

    var id: String { "\(title)-\(address)" }
}
