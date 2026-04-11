//
//  WalletCreationView.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

enum CreationFocusedField: Hashable {
    case groupName
    case walletName
}

struct WalletCreationView: View {
    @Bindable var coordinator: WalletCreationCoordinator
    @Bindable var store: WalletSelectionStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: CreationFocusedField?
    @State private var isCreatingWallet = false
    @State private var creationErrorMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                header

                Group {
                    switch coordinator.step {
                    case .groupMode:
                        GroupModeStepView(
                            coordinator: coordinator,
                            hasExistingGroups: coordinator.hasCompatibleExistingGroups(in: store.groups),
                            onSelectMode: handleGroupModeSelection
                        )
                    case .action:
                        ActionStepView(
                            coordinator: coordinator,
                            groups: store.groups,
                            onSelectAction: handleActionSelection
                        )
                    case .groupDetails:
                        GroupDetailsStepView(coordinator: coordinator, focusedField: $focusedField)
                    case .seedDetails:
                        SeedDetailsStepView(coordinator: coordinator, store: store)
                    case .shareRecovery:
                        SecretShareRecoveryStepView(coordinator: coordinator, store: store)
                    case .walletDetails:
                        WalletDetailsStepView(
                            coordinator: coordinator,
                            store: store,
                            groups: store.groups,
                            focusedField: $focusedField
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                if let creationErrorMessage {
                    Text(creationErrorMessage)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(WalletTheme.negative)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity)
                }

                footer
            }
            .padding(24)
            .background(backgroundGradient)
            .navigationTitle("New Wallet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel", action: cancel)
                        .accessibilityIdentifier("creation-cancel")
                }
            }
        }
        .presentationDetents([.fraction(0.72), .large])
        .onAppear(perform: updateFocus)
        .onChange(of: coordinator.step) { _, _ in
            updateFocus()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titleForCurrentStep)
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)
            Text(subtitleForCurrentStep)
                .font(.subheadline)
                .foregroundStyle(WalletTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack {
            if coordinator.step != .groupMode {
                Button("Back", action: back)
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("creation-back")
            }

            Spacer()

            if showsFooterPrimaryAction {
                Button(action: advance) {
                    if isCreatingWallet {
                        ProgressView()
                            .tint(WalletTheme.accent)
                    } else {
                        Text(buttonTitle)
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(!canAdvance || isCreatingWallet)
                .accessibilityIdentifier("creation-continue")
            }
        }
    }

    private var titleForCurrentStep: String {
        switch coordinator.step {
        case .groupMode:
            return "Choose a starting point"
        case .action:
            return "Choose the wallet path"
        case .groupDetails:
            return "Name the group"
        case .seedDetails:
            return "Set up the seed"
        case .shareRecovery:
            return "Add secret shares"
        case .walletDetails:
            return "Create the wallet"
        }
    }

    private var subtitleForCurrentStep: String {
        switch coordinator.step {
        case .groupMode:
            return "Start a new custody group or add to a compatible one."
        case .action:
            return "Pick the custody flow that matches the wallet you want to provision."
        case .groupDetails:
            return "Set up the group first, then we’ll create its first wallet."
        case .seedDetails:
            return "Create, import, or reconstruct the recovery phrase for this internal group."
        case .shareRecovery:
            return "Scan or paste share codes until the recovery phrase is reconstructed."
        case .walletDetails:
            if coordinator.action?.targetGroupKind == .hardware {
                return "Paste or scan Bitcoin public account metadata to create a watch-only hardware wallet."
            }
            return "Finish the wallet details for the selected chain."
        }
    }

    private var buttonTitle: String {
        switch coordinator.step {
        case .walletDetails:
            return "Create Wallet"
        default:
            return "Continue"
        }
    }

    private var showsFooterPrimaryAction: Bool {
        switch coordinator.step {
        case .groupMode, .action:
            return false
        case .groupDetails, .seedDetails, .shareRecovery, .walletDetails:
            return true
        }
    }

    private var canAdvance: Bool {
        switch coordinator.step {
        case .groupMode:
            return coordinator.canAdvanceFromGroupMode
        case .action:
            return coordinator.canAdvanceFromAction
        case .groupDetails:
            return coordinator.canAdvanceFromGroupDetails
        case .seedDetails:
            if coordinator.seedSourceMode == .importPhrase {
                return store.derivationService.validateMnemonicPhrase(coordinator.importedMnemonicPhrase)
            }
            return coordinator.canAdvanceFromSeedDetails
        case .shareRecovery:
            return coordinator.canAdvanceFromShareRecovery
        case .walletDetails:
            if coordinator.action?.targetGroupKind == .imported {
                return coordinator.canCreate
                    && coordinator.isValidImportedSecret(
                        using: store.derivationService,
                        network: store.resolvedCreationNetwork(for: coordinator)
                    )
            }
            if coordinator.action?.targetGroupKind == .hardware {
                return coordinator.canCreate && coordinator.hardwareImportPreview != nil
            }
            return coordinator.canCreate
        }
    }

    private var backgroundGradient: some View {
        WalletTheme.panelGradient.ignoresSafeArea()
    }

    private func advance() {
        creationErrorMessage = nil

        switch coordinator.step {
        case .groupMode:
            coordinator.step = .action
        case .action:
            coordinator.step = coordinator.action?.requiresNewGroup == true ? .groupDetails : .walletDetails
        case .groupDetails:
            coordinator.step = coordinator.action == .newInternal ? .seedDetails : .walletDetails
        case .seedDetails:
            coordinator.step = coordinator.seedSourceMode == .combineShares ? .shareRecovery : .walletDetails
        case .shareRecovery:
            coordinator.step = .walletDetails
        case .walletDetails:
            isCreatingWallet = true
            Task {
                let didCreate = await store.createWalletFromDraft()
                await MainActor.run {
                    isCreatingWallet = false
                    if didCreate {
                        dismiss()
                    } else {
                        creationErrorMessage = "Couldn't create the wallet. This group may not be fully provisioned yet."
                    }
                }
            }
        }
    }

    private func back() {
        creationErrorMessage = nil
        switch coordinator.step {
        case .groupMode:
            break
        case .action:
            coordinator.step = .groupMode
        case .groupDetails:
            coordinator.step = .action
        case .seedDetails:
            coordinator.step = .groupDetails
        case .shareRecovery:
            coordinator.step = .seedDetails
        case .walletDetails:
            if coordinator.action == .newInternal, coordinator.seedSourceMode == .combineShares {
                coordinator.step = .shareRecovery
            } else if coordinator.action == .newInternal {
                coordinator.step = .seedDetails
            } else {
                coordinator.step = coordinator.action?.requiresNewGroup == true ? .groupDetails : .action
            }
        }
    }

    private func cancel() {
        creationErrorMessage = nil
        if coordinator.entryPoint == .emptyState {
            store.dismissRootCreation()
        } else {
            store.dismissSwitcherCreation()
        }
        dismiss()
    }

    private func handleGroupModeSelection(_ mode: WalletCreationCoordinator.GroupMode) {
        creationErrorMessage = nil
        coordinator.groupMode = mode
        coordinator.action = nil
        coordinator.existingGroupID = nil
        coordinator.groupDetailLabel = ""
        coordinator.seedSourceMode = nil
        coordinator.generatedMnemonicPhrase = ""
        coordinator.importedMnemonicPhrase = ""
        coordinator.didConfirmGeneratedPhrase = false
        coordinator.shareRecovery.reset()
        coordinator.importedSecret = ""
        coordinator.updateHardwareImportPayload("")
        coordinator.chain = .bitcoin
        coordinator.step = .action
    }

    private func handleActionSelection(_ action: WalletCreationCoordinator.ActionKind) {
        creationErrorMessage = nil
        coordinator.action = action
        coordinator.existingGroupID = nil
        coordinator.seedSourceMode = nil
        coordinator.generatedMnemonicPhrase = ""
        coordinator.importedMnemonicPhrase = ""
        coordinator.didConfirmGeneratedPhrase = false
        coordinator.shareRecovery.reset()
        coordinator.importedSecret = ""
        coordinator.updateHardwareImportPayload("")
        coordinator.chain = action.targetGroupKind == .hardware ? .bitcoin : coordinator.chain
        if action.requiresNewGroup == false {
            coordinator.groupDetailLabel = ""
        }
        coordinator.step = action.requiresNewGroup ? .groupDetails : .walletDetails
    }

    private func updateFocus() {
        Task { @MainActor in
            switch coordinator.step {
            case .groupDetails:
                focusedField = .groupName
            case .walletDetails:
                focusedField = .walletName
            case .groupMode, .action, .seedDetails, .shareRecovery:
                focusedField = nil
            }
        }
    }
}
