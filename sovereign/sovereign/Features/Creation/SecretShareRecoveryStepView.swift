//
//  SecretShareRecoveryStepView.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI
import UIKit

struct SecretShareRecoveryStepView: View {
    @Bindable var coordinator: WalletCreationCoordinator
    @Bindable var store: WalletSelectionStore
    @State private var isPresentingScanner = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SecretShareCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Recovery progress")
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)

                    Text(coordinator.shareRecovery.progressLabel)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(WalletTheme.primaryText)

                    if let seedFingerprint = coordinator.shareRecovery.seedFingerprint {
                        Text("Set: \(seedFingerprint)")
                            .font(.footnote.monospaced())
                            .foregroundStyle(WalletTheme.secondaryText)
                    }
                }
            }

            SecretShareCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Add a share")
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)

                    TextEditor(text: $coordinator.shareRecovery.shareInput)
                        .scrollContentBackground(.hidden)
                        .padding(12)
                        .frame(minHeight: 120)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(WalletTheme.glassFill)
                        )
                        .foregroundStyle(WalletTheme.primaryText)

                    HStack(spacing: 12) {
                        Button("Paste Clipboard") {
                            coordinator.shareRecovery.shareInput = UIPasteboard.general.string ?? ""
                        }
                        .buttonStyle(.glass)

                        Button("Add Share") {
                            addShare(from: coordinator.shareRecovery.shareInput)
                        }
                        .buttonStyle(.glassProminent)

                        Button("Scan QR") {
                            isPresentingScanner = true
                        }
                        .buttonStyle(.glass)
                    }
                }
            }

            if coordinator.shareRecovery.collectedShares.isEmpty == false {
                SecretShareCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Collected shares")
                                .font(.headline)
                                .foregroundStyle(WalletTheme.primaryText)
                            Spacer()
                            Button("Clear All") {
                                coordinator.shareRecovery.reset()
                            }
                            .buttonStyle(.glass)
                        }

                        ForEach(coordinator.shareRecovery.collectedShares.sorted { $0.shareIndex < $1.shareIndex }) { share in
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(WalletTheme.positive)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Share \(share.shareIndex) of \(share.totalShares)")
                                        .foregroundStyle(WalletTheme.primaryText)
                                    Text(share.wasEncrypted ? "Password protected" : "Plain share")
                                        .font(.footnote)
                                        .foregroundStyle(WalletTheme.secondaryText)
                                }
                            }
                        }
                    }
                }
            }

            if coordinator.shareRecovery.recoveredMnemonicPhrase.isEmpty == false {
                SecretShareCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Recovery phrase reconstructed", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(WalletTheme.positive)

                        Text("You can continue to create the internal group now.")
                            .font(.subheadline)
                            .foregroundStyle(WalletTheme.secondaryText)
                    }
                }
            }

            if let errorMessage = coordinator.shareRecovery.errorMessage {
                Text(errorMessage)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(WalletTheme.negative)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $isPresentingScanner) {
            SecretShareScannerSheet { payload in
                addShare(from: payload)
            }
        }
        .sheet(item: pendingEnvelopeBinding) { envelope in
            SecretSharePasswordPromptSheet(
                envelope: envelope,
                errorMessage: coordinator.shareRecovery.errorMessage,
                onUnlock: { password in
                    unlockPendingShare(using: password)
                },
                onCancel: cancelPendingSharePasswordPrompt
            )
        }
    }

    private var pendingEnvelopeBinding: Binding<SecretShareEnvelope?> {
        Binding(
            get: { coordinator.shareRecovery.pendingEncryptedEnvelope },
            set: { updatedValue in
                coordinator.shareRecovery.pendingEncryptedEnvelope = updatedValue
                if updatedValue == nil {
                    coordinator.shareRecovery.pendingPassword = ""
                }
            }
        )
    }

    private func addShare(from input: String) {
        coordinator.shareRecovery.errorMessage = nil
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            coordinator.shareRecovery.errorMessage = SecretShareError.invalidHex.localizedDescription
            return
        }

        do {
            let envelope = try store.secretShareService.parseEnvelope(encodedPayload: trimmed)
            try validateCompatibility(of: envelope)
            coordinator.shareRecovery.shareInput = ""

            if envelope.isEncrypted {
                if let unlockedShare = try attemptUnlockWithSuccessfulPasswords(envelope) {
                    try accept(unlockedShare)
                } else {
                    coordinator.shareRecovery.pendingEncryptedEnvelope = envelope
                    coordinator.shareRecovery.pendingPassword = ""
                }
            } else {
                let collectedShare = try store.secretShareService.collectShare(from: envelope)
                try accept(collectedShare)
            }
        } catch {
            coordinator.shareRecovery.errorMessage = error.localizedDescription
        }
    }

    private func attemptUnlockWithSuccessfulPasswords(_ envelope: SecretShareEnvelope) throws -> CollectedSecretShare? {
        for password in coordinator.shareRecovery.successfulPasswords where password.isEmpty == false {
            if let collectedShare = try? store.secretShareService.collectShare(from: envelope, password: password) {
                return collectedShare
            }
        }

        return nil
    }

    private func unlockPendingShare(using password: String) {
        coordinator.shareRecovery.errorMessage = nil
        guard let pendingEnvelope = coordinator.shareRecovery.pendingEncryptedEnvelope else { return }

        do {
            let trimmedPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)
            let collectedShare = try store.secretShareService.collectShare(
                from: pendingEnvelope,
                password: trimmedPassword
            )

            if trimmedPassword.isEmpty == false,
               coordinator.shareRecovery.successfulPasswords.contains(trimmedPassword) == false {
                coordinator.shareRecovery.successfulPasswords.append(trimmedPassword)
            }

            coordinator.shareRecovery.pendingEncryptedEnvelope = nil
            coordinator.shareRecovery.pendingPassword = ""
            try accept(collectedShare)
        } catch {
            coordinator.shareRecovery.errorMessage = error.localizedDescription
        }
    }

    private func cancelPendingSharePasswordPrompt() {
        coordinator.shareRecovery.pendingEncryptedEnvelope = nil
        coordinator.shareRecovery.pendingPassword = ""
        coordinator.shareRecovery.errorMessage = nil
    }

    private func accept(_ collectedShare: CollectedSecretShare) throws {
        guard coordinator.shareRecovery.collectedShares.contains(where: { $0.shareIndex == collectedShare.shareIndex }) == false else {
            throw SecretShareError.duplicateShareIndex
        }

        coordinator.shareRecovery.collectedShares.append(collectedShare)
        coordinator.shareRecovery.collectedShares.sort { $0.shareIndex < $1.shareIndex }

        if coordinator.shareRecovery.collectedShares.count >= collectedShare.threshold {
            let recoveredPhrase = try store.secretShareService.recoverPhrase(from: coordinator.shareRecovery.collectedShares)
            let normalizedPhrase = store.derivationService.normalizedMnemonicPhrase(recoveredPhrase)
            guard store.derivationService.validateMnemonicPhrase(normalizedPhrase) else {
                throw SecretShareError.invalidRecoveredPhrase
            }
            coordinator.shareRecovery.recoveredMnemonicPhrase = normalizedPhrase
        }
    }

    private func validateCompatibility(of envelope: SecretShareEnvelope) throws {
        if let pendingEnvelope = coordinator.shareRecovery.pendingEncryptedEnvelope {
            guard
                pendingEnvelope.seedFingerprint == envelope.seedFingerprint,
                pendingEnvelope.threshold == envelope.threshold,
                pendingEnvelope.totalShares == envelope.totalShares
            else {
                throw SecretShareError.mismatchedShareSet
            }
        }

        if let firstShare = coordinator.shareRecovery.collectedShares.first {
            guard
                firstShare.seedFingerprint == envelope.seedFingerprint,
                firstShare.threshold == envelope.threshold,
                firstShare.totalShares == envelope.totalShares
            else {
                throw SecretShareError.mismatchedShareSet
            }
        }
    }
}

private struct SecretSharePasswordPromptSheet: View {
    let envelope: SecretShareEnvelope
    let errorMessage: String?
    let onUnlock: (String) -> Void
    let onCancel: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var password = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Share \(envelope.shareIndex) needs a password")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(WalletTheme.primaryText)

                SecureField("Share password", text: $password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(14)
                    .background(WalletTheme.glassFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(WalletTheme.primaryText)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(WalletTheme.negative)
                }

                Spacer()
            }
            .padding(24)
            .background(WalletTheme.panelGradient.ignoresSafeArea())
            .navigationTitle("Unlock Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        onCancel()
                        dismiss()
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Unlock") {
                        onUnlock(password)
                    }
                }
            }
        }
        .presentationDetents([.fraction(0.34)])
        .presentationDragIndicator(.visible)
    }
}
