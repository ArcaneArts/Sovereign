//
//  WalletCreationStepViews.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI
import UIKit

struct GroupModeStepView: View {
    @Bindable var coordinator: WalletCreationCoordinator
    let hasExistingGroups: Bool
    let onSelectMode: (WalletCreationCoordinator.GroupMode) -> Void

    var body: some View {
        VStack(spacing: 12) {
            ForEach(coordinator.availableGroupModes(hasExistingGroups: hasExistingGroups)) { mode in
                SelectableCard(
                    title: mode.title,
                    subtitle: mode.subtitle,
                    icon: mode == .newGroup ? "plus.circle.fill" : "arrow.triangle.branch",
                    isSelected: false,
                    showsSelectionIndicator: false
                ) {
                    onSelectMode(mode)
                }
                .accessibilityIdentifier("group-mode-\(mode.rawValue)")
            }
        }
    }
}

struct ActionStepView: View {
    @Bindable var coordinator: WalletCreationCoordinator
    let groups: [CustodyGroupRecord]
    let onSelectAction: (WalletCreationCoordinator.ActionKind) -> Void

    var body: some View {
        VStack(spacing: 12) {
            if let mode = coordinator.groupMode {
                ForEach(coordinator.availableActions(for: mode, groups: groups)) { action in
                    SelectableCard(
                        title: action.title,
                        subtitle: action.subtitle,
                        icon: action.targetGroupKind.systemImage,
                        isSelected: false,
                        showsSelectionIndicator: false
                    ) {
                        onSelectAction(action)
                    }
                    .accessibilityIdentifier("action-\(action.rawValue)")
                }
            }
        }
    }
}

struct GroupDetailsStepView: View {
    @Bindable var coordinator: WalletCreationCoordinator
    let focusedField: FocusState<CreationFocusedField?>.Binding

    var body: some View {
        Form {
            TextField("Group name", text: $coordinator.groupName)
                .textInputAutocapitalization(.words)
                .foregroundStyle(WalletTheme.primaryText)
                .focused(focusedField, equals: .groupName)
                .accessibilityIdentifier("group-name-field")

            if let detailPrompt = coordinator.detailPrompt {
                TextField(detailPrompt, text: $coordinator.groupDetailLabel)
                    .textInputAutocapitalization(.words)
                    .foregroundStyle(WalletTheme.primaryText)
                    .accessibilityIdentifier("group-detail-field")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .foregroundStyle(WalletTheme.primaryText)
        .listRowBackground(WalletTheme.cardFill)
    }
}

struct SeedDetailsStepView: View {
    @Bindable var coordinator: WalletCreationCoordinator
    @Bindable var store: WalletSelectionStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(InternalSeedSourceMode.allCases) { mode in
                    SelectableCard(
                        title: mode.title,
                        subtitle: mode == .createNew
                            ? "Generate a new 12-word phrase for this internal group."
                            : mode == .importPhrase
                                ? "Bring an existing 12-word or 24-word phrase into the vault."
                                : "Reconstruct the recovery phrase from exported secret shares.",
                        icon: mode == .createNew
                            ? "sparkles.rectangle.stack.fill"
                            : mode == .importPhrase
                                ? "square.and.arrow.down.on.square.fill"
                                : "square.stack.3d.up.fill",
                        isSelected: coordinator.seedSourceMode == mode
                    ) {
                        coordinator.selectSeedSource(mode, derivationService: store.derivationService)
                    }
                    .accessibilityIdentifier("seed-source-\(mode.rawValue)")
                }

                if coordinator.seedSourceMode == .createNew {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Recovery phrase")
                            .font(.headline)
                            .foregroundStyle(WalletTheme.primaryText)

                        Text(coordinator.generatedMnemonicPhrase)
                            .font(.body.monospaced())
                            .foregroundStyle(WalletTheme.primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(WalletTheme.cardFill)
                            )
                            .textSelection(.enabled)
                            .accessibilityIdentifier("generated-mnemonic-text")

                        HStack(spacing: 12) {
                            Button("Copy Phrase") {
                                UIPasteboard.general.string = coordinator.generatedMnemonicPhrase
                            }
                            .buttonStyle(.glass)

                            Spacer()
                        }

                        Toggle(isOn: $coordinator.didConfirmGeneratedPhrase) {
                            Text("I confirmed this recovery phrase")
                                .foregroundStyle(WalletTheme.primaryText)
                        }
                        .toggleStyle(.switch)
                        .accessibilityIdentifier("generated-mnemonic-confirm")
                    }
                }

                if coordinator.seedSourceMode == .importPhrase {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Recovery phrase")
                            .font(.headline)
                            .foregroundStyle(WalletTheme.primaryText)

                        TextEditor(text: $coordinator.importedMnemonicPhrase)
                            .scrollContentBackground(.hidden)
                            .padding(12)
                            .frame(minHeight: 140)
                            .background(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(WalletTheme.cardFill)
                            )
                            .foregroundStyle(WalletTheme.primaryText)
                            .accessibilityIdentifier("import-mnemonic-field")

                        Text(store.derivationService.validateMnemonicPhrase(coordinator.importedMnemonicPhrase) ? "Phrase looks valid." : "Enter a valid 12-word or 24-word BIP39 phrase.")
                            .font(.footnote)
                            .foregroundStyle(
                                store.derivationService.validateMnemonicPhrase(coordinator.importedMnemonicPhrase)
                                    ? WalletTheme.positive
                                    : WalletTheme.secondaryText
                            )
                    }
                }

                if coordinator.seedSourceMode == .combineShares {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Secret shares")
                            .font(.headline)
                            .foregroundStyle(WalletTheme.primaryText)

                        Text("Continue to add share codes, scan QR codes, and reconstruct the recovery phrase.")
                            .font(.subheadline)
                            .foregroundStyle(WalletTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(WalletTheme.cardFill)
                            )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct WalletDetailsStepView: View {
    @Bindable var coordinator: WalletCreationCoordinator
    @Bindable var store: WalletSelectionStore
    let groups: [CustodyGroupRecord]
    let focusedField: FocusState<CreationFocusedField?>.Binding
    @State private var isPresentingHardwareScanner = false

    var body: some View {
        Form {
            if coordinator.action?.requiresNewGroup == false {
                Picker("Existing group", selection: $coordinator.existingGroupID) {
                    Text("Select a group").tag(Optional<UUID>.none)
                    ForEach(coordinator.compatibleGroups(from: groups)) { group in
                        Text(group.name).tag(Optional(group.id))
                    }
                }
                .accessibilityIdentifier("existing-group-picker")
            }

            if isHardwareAction {
                hardwareImportSection
            } else {
                Picker("Chain", selection: $coordinator.chain) {
                    ForEach(WalletChain.allCases) { chain in
                        Text(chain.label).tag(chain)
                    }
                }
                .accessibilityIdentifier("chain-picker")
            }

            if coordinator.action?.targetGroupKind == .imported {
                TextField(coordinator.importedSecretPrompt(for: coordinator.chain), text: $coordinator.importedSecret, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(WalletTheme.primaryText)
                    .accessibilityIdentifier("imported-secret-field")

                Text(importValidationText)
                    .font(.footnote)
                    .foregroundStyle(importValidationColor)
            }

            TextField("Wallet name (optional)", text: $coordinator.walletName)
                .textInputAutocapitalization(.words)
                .foregroundStyle(WalletTheme.primaryText)
                .focused(focusedField, equals: .walletName)
                .accessibilityIdentifier("wallet-name-field")
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .foregroundStyle(WalletTheme.primaryText)
        .listRowBackground(WalletTheme.cardFill)
        .sheet(isPresented: $isPresentingHardwareScanner) {
            SecretShareScannerSheet(
                title: "Scan Public Account",
                unavailableTitle: "QR scanning is unavailable on this device right now.",
                unavailableDetail: "Paste the descriptor or xpub instead."
            ) { payload in
                coordinator.updateHardwareImportPayload(payload)
            }
        }
    }

    private var isHardwareAction: Bool {
        coordinator.action?.targetGroupKind == .hardware
    }

    private var hardwarePayloadBinding: Binding<String> {
        Binding(
            get: { coordinator.hardwareImportPayload },
            set: { coordinator.updateHardwareImportPayload($0) }
        )
    }

    @ViewBuilder
    private var hardwareImportSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Chain", value: "Bitcoin")
            LabeledContent("Network", value: "Mainnet")

            Text("Public account")
                .font(.headline)
                .foregroundStyle(WalletTheme.primaryText)

            TextEditor(text: hardwarePayloadBinding)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 140)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(WalletTheme.cardFill)
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
                .foregroundStyle(WalletTheme.primaryText)
                .accessibilityIdentifier("hardware-public-account-field")

            HStack(spacing: 12) {
                Button("Paste") {
                    if let clipboard = UIPasteboard.general.string {
                        coordinator.updateHardwareImportPayload(clipboard)
                    }
                }
                .buttonStyle(.glass)

                Button("Scan QR") {
                    isPresentingHardwareScanner = true
                }
                .buttonStyle(.glass)
            }

            if let preview = coordinator.hardwareImportPreview {
                VStack(alignment: .leading, spacing: 8) {
                    Text(preview.summaryLine)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WalletTheme.positive)

                    Text("Receive: \(preview.receiveAddress)")
                        .font(.caption.monospaced())
                        .foregroundStyle(WalletTheme.primaryText)
                        .textSelection(.enabled)

                    if let changeAddress = preview.changeAddress {
                        Text("Change: \(changeAddress)")
                            .font(.caption.monospaced())
                            .foregroundStyle(WalletTheme.secondaryText)
                            .textSelection(.enabled)
                    } else {
                        Text("This import does not include change metadata yet, so receive-only scanning will be used.")
                            .font(.caption)
                            .foregroundStyle(WalletTheme.secondaryText)
                    }
                }
            } else {
                Text(coordinator.hardwareImportValidationError ?? "Paste a BIP84 descriptor or account xpub to create a watch-only hardware wallet.")
                    .font(.footnote)
                    .foregroundStyle(coordinator.hardwareImportValidationError == nil ? WalletTheme.secondaryText : WalletTheme.negative)
            }
        }
        .padding(.vertical, 8)
    }

    private var importValidationText: String {
        if coordinator.importedSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            switch coordinator.chain {
            case .bitcoin:
                return "Paste a compressed WIF private key for the selected Bitcoin network."
            case .monad:
                return "Paste a 32-byte hex private key for Monad."
            }
        }

        return coordinator.isValidImportedSecret(
            using: store.derivationService,
            network: store.resolvedCreationNetwork(for: coordinator)
        )
            ? "Private key looks valid."
            : "This key format is not supported for the selected chain and network."
    }

    private var importValidationColor: Color {
        coordinator.isValidImportedSecret(
            using: store.derivationService,
            network: store.resolvedCreationNetwork(for: coordinator)
        )
            ? WalletTheme.positive
            : WalletTheme.secondaryText
    }
}

struct SelectableCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let isSelected: Bool
    let showsSelectionIndicator: Bool
    let action: () -> Void

    init(
        title: String,
        subtitle: String,
        icon: String,
        isSelected: Bool,
        showsSelectionIndicator: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.isSelected = isSelected
        self.showsSelectionIndicator = showsSelectionIndicator
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(WalletTheme.glassFill)
                        .frame(width: 42, height: 42)
                    Image(systemName: icon)
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(WalletTheme.secondaryText)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                if showsSelectionIndicator {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? WalletTheme.accent : WalletTheme.secondaryText)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(WalletTheme.secondaryText)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(isSelected ? WalletTheme.cardFillSelected : WalletTheme.cardFill)
            )
        }
        .buttonStyle(.plain)
    }
}
