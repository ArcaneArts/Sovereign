//
//  WalletSelectionStore+Creation.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

extension WalletSelectionStore {
    func createWalletFromDraft() async -> Bool {
        guard let action = creationCoordinator.action else { return false }
        let now = Date()

        if action == .newInternal {
            guard let seedSourceMode = creationCoordinator.seedSourceMode else { return false }
            switch seedSourceMode {
            case .createNew:
                guard creationCoordinator.didConfirmGeneratedPhrase else { return false }
            case .importPhrase:
                guard derivationService.validateMnemonicPhrase(creationCoordinator.importedMnemonicPhrase) else {
                    return false
                }
            case .combineShares:
                guard derivationService.validateMnemonicPhrase(creationCoordinator.shareRecovery.recoveredMnemonicPhrase) else {
                    return false
                }
            }
        }

        if action.targetGroupKind == .imported {
            let importNetwork = resolvedCreationNetwork(for: creationCoordinator)
            guard creationCoordinator.isValidImportedSecret(using: derivationService, network: importNetwork) else {
                return false
            }
        }

        let hardwareImportPreview: HardwarePublicAccountImportPreview?
        if action.targetGroupKind == .hardware {
            do {
                hardwareImportPreview = try HardwarePublicAccountImportService().parsePayload(
                    creationCoordinator.hardwareImportPayload,
                    chain: .bitcoin,
                    network: .mainnet
                )
            } catch {
                return false
            }
        } else {
            hardwareImportPreview = nil
        }

        var newGroupBackupState = action.targetGroupKind == .hardware
            ? GroupBackupState(status: .notApplicable)
            : GroupBackupState(status: .pendingBackup)
        let group: CustodyGroupRecord
        if action.requiresNewGroup {
            let groupProvisioningState: ProvisioningState = switch action.targetGroupKind {
            case .internalSeed:
                .seedBacked
            case .imported:
                .importedBacked
            case .hardware:
                .hardwareWatchOnly
            }
            group = CustodyGroupRecord(
                name: creationCoordinator.groupName.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: action.targetGroupKind,
                detailLabel: normalizedDetailLabel(for: action),
                provisioningState: groupProvisioningState,
                backupState: newGroupBackupState,
                createdAt: now,
                lastOpenedAt: now,
                modifiedAt: now
            )
            groups.append(group)
        } else if
            let existingGroupID = creationCoordinator.existingGroupID,
            let existingGroup = groups.first(where: { $0.id == existingGroupID })
        {
            group = existingGroup
        } else {
            return false
        }

        let accountIndex = nextAccountIndex(for: action, in: group)
        let walletName = normalizedWalletName(for: action, in: group)
        let network: WalletNetwork = action.targetGroupKind == .hardware
            ? .mainnet
            : resolvedNetwork(for: action, in: group)
        let chain: WalletChain = action.targetGroupKind == .hardware
            ? .bitcoin
            : creationCoordinator.chain

        var derivedWalletMetadata: DerivedWalletMetadata?
        var importedSecretRecord: ImportedSecretRecord?
        if action.targetGroupKind == .internalSeed {
            let mnemonicPhrase: String
            if action.requiresNewGroup {
                mnemonicPhrase = normalizedMnemonicPhrase()
                do {
                    newGroupBackupState = try await seedVaultRepository.storeMnemonic(mnemonicPhrase, for: group.id)
                } catch {
                    groups.removeAll(where: { $0.id == group.id })
                    return false
                }
            } else {
                let storedMnemonic = try? await seedVaultRepository.loadMnemonic(for: group.id)
                guard let resolvedMnemonic = storedMnemonic ?? nil else {
                    return false
                }
                mnemonicPhrase = resolvedMnemonic
            }

            guard let metadata = try? derivationService.deriveWalletMetadata(
                mnemonicPhrase: mnemonicPhrase,
                chain: chain,
                accountIndex: accountIndex,
                network: network
            ) else {
                if action.requiresNewGroup {
                    groups.removeAll(where: { $0.id == group.id })
                }
                return false
            }
            derivedWalletMetadata = metadata
        } else if action.targetGroupKind == .imported {
            let trimmedSecret = creationCoordinator.importedSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                switch chain {
                case .bitcoin:
                    let importedKeyMaterial = try derivationService.deriveImportedBitcoinKeyMaterial(
                        wif: trimmedSecret,
                        network: network
                    )
                    derivedWalletMetadata = DerivedWalletMetadata(
                        activeTemplate: .bitcoinBIP84,
                        primaryReceiveAddress: importedKeyMaterial.address,
                        secondaryTemplate: nil,
                        secondaryReceiveAddress: nil
                    )
                    importedSecretRecord = ImportedSecretRecord(
                        id: UUID(),
                        chain: .bitcoin,
                        network: network,
                        normalizedSecret: trimmedSecret,
                        fingerprint: importedKeyMaterial.address,
                        createdAt: now,
                        modifiedAt: now
                    )
                case .monad:
                    let importedAccount = try derivationService.deriveImportedMonadAccount(privateKeyHex: trimmedSecret)
                    let normalizedPrivateKey = "0x" + importedAccount.privateKey.map { String(format: "%02x", $0) }.joined()
                    derivedWalletMetadata = DerivedWalletMetadata(
                        activeTemplate: .monadEvm,
                        primaryReceiveAddress: importedAccount.address,
                        secondaryTemplate: nil,
                        secondaryReceiveAddress: nil
                    )
                    importedSecretRecord = ImportedSecretRecord(
                        id: UUID(),
                        chain: .monad,
                        network: network,
                        normalizedSecret: normalizedPrivateKey,
                        fingerprint: importedAccount.address,
                        createdAt: now,
                        modifiedAt: now
                    )
                }

                if let importedSecretRecord {
                    newGroupBackupState = try await importedSecretRepository.storeSecret(importedSecretRecord)
                }
            } catch {
                if action.requiresNewGroup {
                    groups.removeAll(where: { $0.id == group.id })
                }
                return false
            }
        } else if action.targetGroupKind == .hardware {
            guard let hardwareImportPreview else {
                if action.requiresNewGroup {
                    groups.removeAll(where: { $0.id == group.id })
                }
                return false
            }

            derivedWalletMetadata = DerivedWalletMetadata(
                activeTemplate: .bitcoinBIP84,
                primaryReceiveAddress: hardwareImportPreview.receiveAddress,
                secondaryTemplate: hardwareImportPreview.changeAddress == nil ? nil : .bitcoinBIP84,
                secondaryReceiveAddress: hardwareImportPreview.changeAddress
            )
        }

        let provisioningState: ProvisioningState = switch action.targetGroupKind {
        case .internalSeed:
            .seedBacked
        case .imported:
            .importedBacked
        case .hardware:
            .hardwareWatchOnly
        }
        let wallet = WalletEntryRecord(
            groupID: group.id,
            chain: chain,
            network: network,
            name: walletName,
            provenanceKind: provenance(for: action),
            supportsSigning: action.targetGroupKind != .hardware,
            requiresHardwareSigner: action.targetGroupKind == .hardware,
            isWatchOnly: action.targetGroupKind == .hardware,
            provisioningState: provisioningState,
            importedSecretID: importedSecretRecord?.id,
            accountIndex: action.targetGroupKind == .internalSeed
                ? accountIndex
                : action.targetGroupKind == .hardware ? hardwareImportPreview?.metadata.accountIndex : nil,
            derivationTemplate: derivedWalletMetadata?.activeTemplate,
            primaryReceiveAddress: derivedWalletMetadata?.primaryReceiveAddress,
            secondaryDerivationTemplate: derivedWalletMetadata?.secondaryTemplate,
            secondaryReceiveAddress: derivedWalletMetadata?.secondaryReceiveAddress,
            hardwarePublicAccount: hardwareImportPreview?.metadata,
            createdAt: now,
            lastOpenedAt: now,
            modifiedAt: now
        )

        wallets.append(wallet)
        selectedWalletID = wallet.id
        selectionModifiedAt = now

        if let groupIndex = groups.firstIndex(where: { $0.id == group.id }) {
            groups[groupIndex].lastOpenedAt = now
            groups[groupIndex].modifiedAt = now
            groups[groupIndex].provisioningState = provisioningState
            groups[groupIndex].backupState = resolvedBackupStateAfterCreation(
                for: groups[groupIndex],
                latestState: newGroupBackupState
            )
            if groups[groupIndex].detailLabel == nil {
                groups[groupIndex].detailLabel = normalizedDetailLabel(for: action)
            }
        }

        runtimeStates = await runtimeCoordinator.seedStatesIfNeeded(
            groups: groups,
            wallets: wallets,
            existingStates: runtimeStates
        )

        if let derivedWalletMetadata {
            upsertRuntimeState(
                WalletRuntimeStateRecord(
                    walletID: wallet.id,
                    receiveAddress: derivedWalletMetadata.primaryReceiveAddress,
                    secondaryReceiveAddress: derivedWalletMetadata.secondaryReceiveAddress,
                    receiveAddressStatus: .ready,
                    balanceStatus: .loading,
                    activityStatus: .loading,
                    lastDerivedAt: now
                )
            )
        }

        persistMetadata()
        await persistLocalOnly()

        if action.targetGroupKind == .internalSeed {
            await discoverInternalAccountsIfNeeded(for: group.id)
        }

        if creationCoordinator.entryPoint == .emptyState {
            dismissRootCreation()
        } else {
            dismissSwitcherCreation()
            dismissSwitcher()
        }

        walletNavigationPath = [wallet.id]
        route = .wallet(wallet.id)
        scheduleRefreshes()
        await refreshPortfolioOverview()
        return true
    }

    func resolvedCreationNetwork(for coordinator: WalletCreationCoordinator) -> WalletNetwork {
        if
            coordinator.action?.requiresNewGroup == false,
            let existingGroupID = coordinator.existingGroupID,
            let existingGroup = groups.first(where: { $0.id == existingGroupID })
        {
            return resolvedNetwork(for: coordinator.action!, in: existingGroup)
        }

        return launchConfiguration.defaultNetwork
    }

    func normalizedDetailLabel(for action: WalletCreationCoordinator.ActionKind) -> String? {
        let trimmed = creationCoordinator.groupDetailLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            switch action.targetGroupKind {
            case .hardware:
                return creationCoordinator.hardwareImportPreview?.summaryLine ?? "Watch-only hardware"
            case .imported:
                return action.requiresNewGroup ? "Encrypted import vault" : nil
            case .internalSeed:
                return action.requiresNewGroup ? "Seed vault" : nil
            }
        }

        return trimmed
    }

    func normalizedMnemonicPhrase() -> String {
        switch creationCoordinator.seedSourceMode {
        case .createNew:
            return derivationService.normalizedMnemonicPhrase(creationCoordinator.generatedMnemonicPhrase)
        case .importPhrase:
            return derivationService.normalizedMnemonicPhrase(creationCoordinator.importedMnemonicPhrase)
        case .combineShares:
            return derivationService.normalizedMnemonicPhrase(creationCoordinator.shareRecovery.recoveredMnemonicPhrase)
        case nil:
            return ""
        }
    }

    func nextAccountIndex(
        for action: WalletCreationCoordinator.ActionKind,
        in group: CustodyGroupRecord
    ) -> Int {
        guard action.targetGroupKind == .internalSeed else {
            return 0
        }

        let existingIndexes = wallets
            .filter { $0.groupID == group.id && $0.chain == creationCoordinator.chain && $0.provenanceKind == .internalDerived }
            .compactMap(\.accountIndex)
        return (existingIndexes.max() ?? -1) + 1
    }

    func normalizedWalletName(
        for action: WalletCreationCoordinator.ActionKind,
        in group: CustodyGroupRecord
    ) -> String {
        let trimmed = creationCoordinator.walletName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }

        let chain: WalletChain = action.targetGroupKind == .hardware ? .bitcoin : creationCoordinator.chain
        let count = wallets.filter { $0.groupID == group.id && $0.chain == chain }.count + 1
        return "\(chain.label) \(count)"
    }

    func provenance(for action: WalletCreationCoordinator.ActionKind) -> WalletProvenanceKind {
        switch action.targetGroupKind {
        case .internalSeed:
            return .internalDerived
        case .hardware:
            return .hardwareAccount
        case .imported:
            return .importedSecret
        }
    }

    func resolvedNetwork(
        for action: WalletCreationCoordinator.ActionKind,
        in group: CustodyGroupRecord
    ) -> WalletNetwork {
        if action.requiresNewGroup {
            return launchConfiguration.defaultNetwork
        }

        if let existing = wallets.first(where: { $0.groupID == group.id }) {
            return existing.network
        }

        return launchConfiguration.defaultNetwork
    }
}
