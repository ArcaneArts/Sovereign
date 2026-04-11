//
//  WalletCreationCoordinator.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation
import Observation

@MainActor
@Observable
final class WalletCreationCoordinator {
    enum EntryPoint {
        case emptyState
        case switcher
    }

    enum GroupMode: String, CaseIterable, Identifiable {
        case newGroup
        case existingGroup

        var id: String { rawValue }

        var title: String {
            switch self {
            case .newGroup:
                return "New group"
            case .existingGroup:
                return "Existing group"
            }
        }

        var subtitle: String {
            switch self {
            case .newGroup:
                return "Create a fresh internal, hardware, or imported group."
            case .existingGroup:
                return "Add another wallet or account to a compatible group."
            }
        }
    }

    enum ActionKind: String, CaseIterable, Identifiable {
        case newInternal
        case newHardware
        case newImported
        case addInternalWallet
        case addHardwareAccount
        case addImportedSecret

        var id: String { rawValue }

        var title: String {
            switch self {
            case .newInternal:
                return "Internal group"
            case .newHardware:
                return "Hardware group"
            case .newImported:
                return "Imported group"
            case .addInternalWallet:
                return "Add wallet"
            case .addHardwareAccount:
                return "Add hardware account"
            case .addImportedSecret:
                return "Add imported wallet"
            }
        }

        var subtitle: String {
            switch self {
            case .newInternal:
                return "Create a new internal seed group and its first wallet."
            case .newHardware:
                return "Import a Bitcoin watch-only hardware account from a descriptor or xpub."
            case .newImported:
                return "Create an imported group and add its first imported wallet."
            case .addInternalWallet:
                return "Create another derived wallet inside an internal group."
            case .addHardwareAccount:
                return "Import another Bitcoin watch-only account into an existing hardware group."
            case .addImportedSecret:
                return "Add another imported wallet to an imported group."
            }
        }

        var requiresNewGroup: Bool {
            switch self {
            case .newInternal, .newHardware, .newImported:
                return true
            case .addInternalWallet, .addHardwareAccount, .addImportedSecret:
                return false
            }
        }

        var targetGroupKind: CustodyGroupKind {
            switch self {
            case .newInternal, .addInternalWallet:
                return .internalSeed
            case .newHardware, .addHardwareAccount:
                return .hardware
            case .newImported, .addImportedSecret:
                return .imported
            }
        }
    }

    enum Step: Int {
        case groupMode
        case action
        case groupDetails
        case seedDetails
        case shareRecovery
        case walletDetails
    }

    var step: Step = .groupMode
    var entryPoint: EntryPoint = .emptyState
    var groupMode: GroupMode?
    var action: ActionKind?
    var existingGroupID: UUID?
    var groupName = ""
    var groupDetailLabel = ""
    var seedSourceMode: InternalSeedSourceMode?
    var generatedMnemonicPhrase = ""
    var importedMnemonicPhrase = ""
    var didConfirmGeneratedPhrase = false
    var shareRecovery = SecretShareRecoveryState()
    var importedSecret = ""
    var hardwareImportPayload = ""
    var hardwareImportPreview: HardwarePublicAccountImportPreview?
    var hardwareImportValidationError: String?
    var walletName = ""
    var chain: WalletChain = .bitcoin

    func begin(entryPoint: EntryPoint) {
        self.entryPoint = entryPoint
        step = .groupMode
        groupMode = nil
        action = nil
        existingGroupID = nil
        groupName = ""
        groupDetailLabel = ""
        seedSourceMode = nil
        generatedMnemonicPhrase = ""
        importedMnemonicPhrase = ""
        didConfirmGeneratedPhrase = false
        shareRecovery.reset()
        importedSecret = ""
        hardwareImportPayload = ""
        hardwareImportPreview = nil
        hardwareImportValidationError = nil
        walletName = ""
        chain = .bitcoin
    }

    func availableGroupModes(hasExistingGroups: Bool) -> [GroupMode] {
        hasExistingGroups ? GroupMode.allCases : [.newGroup]
    }

    func availableActions(for mode: GroupMode, groups: [CustodyGroupRecord]) -> [ActionKind] {
        switch mode {
        case .newGroup:
            return [.newInternal, .newHardware, .newImported]
        case .existingGroup:
            return [
                groups.contains(where: isCompatibleExistingInternalGroup) ? .addInternalWallet : nil,
                groups.contains(where: { $0.kind == .hardware && $0.isArchived == false }) ? .addHardwareAccount : nil,
                groups.contains(where: { $0.kind == .imported && $0.isArchived == false }) ? .addImportedSecret : nil,
            ]
            .compactMap { $0 }
        }
    }

    func compatibleGroups(from groups: [CustodyGroupRecord]) -> [CustodyGroupRecord] {
        guard let action else { return [] }
        return groups.filter { isCompatible($0, for: action) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func hasCompatibleExistingGroups(in groups: [CustodyGroupRecord]) -> Bool {
        availableActions(for: .existingGroup, groups: groups).isEmpty == false
    }

    var detailPrompt: String? {
        guard let action else { return nil }
        guard action.requiresNewGroup else { return nil }

        switch action.targetGroupKind {
        case .internalSeed:
            return nil
        case .hardware:
            return "Hardware label"
        case .imported:
            return "Import label"
        }
    }

    var canAdvanceFromGroupMode: Bool {
        groupMode != nil
    }

    var canAdvanceFromAction: Bool {
        action != nil
    }

    var canAdvanceFromGroupDetails: Bool {
        guard let action else { return false }
        guard action.requiresNewGroup else { return true }

        return !groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canAdvanceFromSeedDetails: Bool {
        guard action == .newInternal, let seedSourceMode else {
            return true
        }

        switch seedSourceMode {
        case .createNew:
            return !generatedMnemonicPhrase.isEmpty && didConfirmGeneratedPhrase
        case .importPhrase:
            return !importedMnemonicPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .combineShares:
            return true
        }
    }

    var canAdvanceFromShareRecovery: Bool {
        !shareRecovery.recoveredMnemonicPhrase.isEmpty
    }

    var canCreate: Bool {
        guard let action else { return false }

        if action.requiresNewGroup {
            return true
        }

        return existingGroupID != nil
    }

    func updateHardwareImportPayload(_ payload: String) {
        hardwareImportPayload = payload

        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            hardwareImportPreview = nil
            hardwareImportValidationError = nil
            return
        }

        do {
            let preview = try HardwarePublicAccountImportService().parsePayload(trimmed)
            hardwareImportPreview = preview
            hardwareImportValidationError = nil
        } catch {
            hardwareImportPreview = nil
            hardwareImportValidationError = error.localizedDescription
        }
    }

    func importedSecretPrompt(for chain: WalletChain) -> String {
        switch chain {
        case .bitcoin:
            return "Compressed WIF private key"
        case .monad:
            return "0x private key"
        }
    }

    func isValidImportedSecret(
        using derivationService: InternalWalletDerivationService,
        network: WalletNetwork
    ) -> Bool {
        let trimmed = importedSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        switch chain {
        case .bitcoin:
            return derivationService.validateImportedBitcoinWIF(trimmed, network: network)
        case .monad:
            return derivationService.validateImportedMonadPrivateKey(trimmed)
        }
    }

    func selectSeedSource(
        _ seedSourceMode: InternalSeedSourceMode,
        derivationService: InternalWalletDerivationService
    ) {
        self.seedSourceMode = seedSourceMode
        didConfirmGeneratedPhrase = false

        if seedSourceMode == .createNew, generatedMnemonicPhrase.isEmpty {
            generatedMnemonicPhrase = (try? derivationService.generateMnemonicPhrase()) ?? ""
        }
        if seedSourceMode != .combineShares {
            shareRecovery.reset()
        }
    }

    private func isCompatible(_ group: CustodyGroupRecord, for action: ActionKind) -> Bool {
        switch action {
        case .newInternal, .newHardware, .newImported:
            return group.kind == action.targetGroupKind
        case .addInternalWallet:
            return isCompatibleExistingInternalGroup(group)
        case .addHardwareAccount, .addImportedSecret:
            return group.kind == action.targetGroupKind && group.isArchived == false
        }
    }

    private func isCompatibleExistingInternalGroup(_ group: CustodyGroupRecord) -> Bool {
        group.kind == .internalSeed && group.provisioningState == .seedBacked && group.isArchived == false
    }
}
