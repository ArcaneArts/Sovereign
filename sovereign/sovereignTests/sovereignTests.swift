//
//  sovereignTests.swift
//  sovereignTests
//
//  Created by OpenAI Codex.
//

import Foundation
import Testing
import WalletKit
@testable import sovereign

struct sovereignTests {

    @Test
    func metadataMergePrefersNewestRecord() {
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 2_000)
        let groupID = UUID()

        let local = WalletMetadataSnapshot(
            groups: [CustodyGroupRecord(id: groupID, name: "Local", kind: .internalSeed, createdAt: older, modifiedAt: older)],
            wallets: [],
            selection: WalletSelectionRecord(selectedWalletID: nil, modifiedAt: older)
        )

        let remote = WalletMetadataSnapshot(
            groups: [CustodyGroupRecord(id: groupID, name: "Remote", kind: .internalSeed, createdAt: older, modifiedAt: newer)],
            wallets: [],
            selection: WalletSelectionRecord(selectedWalletID: nil, modifiedAt: newer)
        )

        let merged = local.merged(with: remote)

        #expect(merged.groups.count == 1)
        #expect(merged.groups[0].name == "Remote")
        #expect(merged.selection.modifiedAt == newer)
    }

    @MainActor
    @Test
    func walletEntryDecodingMigratesMissingNetworkToMainnet() throws {
        let json = """
        {
          "id": "\(UUID())",
          "groupID": "\(UUID())",
          "chain": "bitcoin",
          "name": "Legacy",
          "provenanceKind": "internalDerived",
          "supportsSigning": true,
          "requiresHardwareSigner": false,
          "isWatchOnly": false,
          "provisioningState": "seedBacked",
          "createdAt": "2026-04-06T12:00:00Z",
          "modifiedAt": "2026-04-06T12:00:00Z"
        }
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let wallet = try decoder.decode(WalletEntryRecord.self, from: Data(json.utf8))

        #expect(wallet.network == .mainnet)
    }

    @Test
    func monadRLPEncodesNestedAccessListsAndZeroIntegersCorrectly() {
        let encodedZero = MonadRLP.encode(.bytes(Data()))
        let encodedNestedList = MonadRLP.encode(.list([.bytes(Data()), .list([])]))

        #expect(testHex(encodedZero) == "80")
        #expect(testHex(encodedNestedList) == "c280c0")
    }

    @MainActor
    @Test
    func creationCoordinatorHidesExistingGroupModeWhenNoGroupsExist() {
        let coordinator = WalletCreationCoordinator()
        #expect(coordinator.availableGroupModes(hasExistingGroups: false) == [.newGroup])
    }

    @MainActor
    @Test
    func creationCoordinatorTreatsStubInternalGroupsAsIncompatibleForExistingWalletAdds() {
        let coordinator = WalletCreationCoordinator()
        let groups = [
            CustodyGroupRecord(
                name: "Legacy Internal",
                kind: .internalSeed,
                provisioningState: .stub
            )
        ]

        #expect(coordinator.hasCompatibleExistingGroups(in: groups) == false)
        #expect(coordinator.availableActions(for: .existingGroup, groups: groups).isEmpty)
    }

    @MainActor
    @Test
    func mnemonicValidationAcceptsKnownPhrase() {
        let derivationService = InternalWalletDerivationService()
        let validPhrase = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
        let invalidPhrase = "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon"

        #expect(derivationService.validateMnemonicPhrase(validPhrase))
        #expect(derivationService.validateMnemonicPhrase(invalidPhrase) == false)
    }

    @MainActor
    @Test
    func createInternalSeedGroupSelectsSeedBackedWallet() async throws {
        let store = makeTestStore()
        let mnemonicPhrase = try store.derivationService.generateMnemonicPhrase()

        await store.start()

        store.creationCoordinator.begin(entryPoint: WalletCreationCoordinator.EntryPoint.emptyState)
        store.creationCoordinator.groupMode = WalletCreationCoordinator.GroupMode.newGroup
        store.creationCoordinator.action = WalletCreationCoordinator.ActionKind.newInternal
        store.creationCoordinator.step = WalletCreationCoordinator.Step.walletDetails
        store.creationCoordinator.groupName = "Primary"
        store.creationCoordinator.seedSourceMode = .createNew
        store.creationCoordinator.generatedMnemonicPhrase = mnemonicPhrase
        store.creationCoordinator.didConfirmGeneratedPhrase = true
        store.creationCoordinator.walletName = "Main BTC"
        store.creationCoordinator.chain = .bitcoin

        let didCreate = await store.createWalletFromDraft()

        #expect(didCreate)
        #expect(store.groups.count == 1)
        #expect(store.wallets.count == 1)
        #expect(store.selectedWallet?.name == "Main BTC")
        #expect(store.selectedGroup?.name == "Primary")
        #expect(store.selectedWallet?.provisioningState == .seedBacked)
        #expect(store.selectedWallet?.primaryReceiveAddress?.isEmpty == false)
        #expect(store.selectedWallet?.network == .mainnet)
        #expect(store.isPresentingRootCreation == false)

        let revealed = await store.revealRecoveryPhraseForSelectedWallet()
        #expect(revealed == store.derivationService.normalizedMnemonicPhrase(mnemonicPhrase))
    }

    @MainActor
    @Test
    func quickStatusTextUsesSyncedBalanceWhenAvailable() async throws {
        let store = makeTestStore()
        let mnemonicPhrase = try store.derivationService.generateMnemonicPhrase()

        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newInternal
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Sync"
        store.creationCoordinator.seedSourceMode = .createNew
        store.creationCoordinator.generatedMnemonicPhrase = mnemonicPhrase
        store.creationCoordinator.didConfirmGeneratedPhrase = true
        store.creationCoordinator.chain = .bitcoin

        _ = await store.createWalletFromDraft()
        guard let wallet = store.selectedWallet else {
            Issue.record("Expected created wallet")
            return
        }

        for _ in 0..<20 {
            if store.runtimeState(for: wallet.id)?.balanceStatus == .synced {
                break
            }
            try? await Task.sleep(for: .milliseconds(50))
        }

        let statusText = store.quickStatusText(for: wallet)
        #expect(statusText.contains("BTC"))
    }

    @MainActor
    @Test
    func prepareSendQuoteProducesReviewTotals() async throws {
        let store = makeTestStore()
        let mnemonicPhrase = try store.derivationService.generateMnemonicPhrase()

        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newInternal
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Send"
        store.creationCoordinator.seedSourceMode = .createNew
        store.creationCoordinator.generatedMnemonicPhrase = mnemonicPhrase
        store.creationCoordinator.didConfirmGeneratedPhrase = true
        store.creationCoordinator.chain = .monad
        _ = await store.createWalletFromDraft()

        store.presentSendComposer()
        store.sendComposer.recipient = "0x1111111111111111111111111111111111111111"
        store.sendComposer.amountText = "1.25"
        await store.prepareSendQuote()

        #expect(store.sendComposer.quote != nil)
        #expect(store.sendComposer.errorMessage == nil)
    }

    @MainActor
    @Test
    func importedBitcoinWalletCreationStoresSecretAndAllowsReveal() async throws {
        let store = makeTestStore()
        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newImported
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Cold Imports"
        store.creationCoordinator.chain = .bitcoin
        store.creationCoordinator.walletName = "Imported BTC"
        store.creationCoordinator.importedSecret = "KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn"

        let didCreate = await store.createWalletFromDraft()

        #expect(didCreate)
        #expect(store.selectedWallet?.provenanceKind == .importedSecret)
        #expect(store.selectedWallet?.provisioningState == .importedBacked)
        #expect(store.selectedWallet?.importedSecretID != nil)
        #expect(store.selectedWallet?.primaryReceiveAddress?.hasPrefix("bc1") == true)

        let revealed = await store.revealImportedSecretForSelectedWallet()
        #expect(revealed == "KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn")
    }

    @MainActor
    @Test
    func importedMonadWalletCanPrepareSendQuote() async throws {
        let store = makeTestStore()
        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newImported
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "MON Imports"
        store.creationCoordinator.chain = .monad
        store.creationCoordinator.importedSecret = "0x4c0883a69102937d6231471b5dbb6204fe512961708279ad9d4f0f8c1227bc5f"
        _ = await store.createWalletFromDraft()

        store.presentSendComposer()
        store.sendComposer.recipient = "0x1111111111111111111111111111111111111111"
        store.sendComposer.amountText = "0.5"
        await store.prepareSendQuote()

        #expect(store.sendComposer.quote != nil)
        #expect(store.sendComposer.errorMessage == nil)
    }

    @MainActor
    @Test
    func successfulMonadSendShowsExplorerAction() async throws {
        let store = makeTestStore()
        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newImported
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "MON Imports"
        store.creationCoordinator.chain = .monad
        store.creationCoordinator.importedSecret = "0x4c0883a69102937d6231471b5dbb6204fe512961708279ad9d4f0f8c1227bc5f"
        _ = await store.createWalletFromDraft()

        store.presentSendComposer()
        store.sendComposer.recipient = "0x1111111111111111111111111111111111111111"
        store.sendComposer.amountText = "0.5"
        await store.prepareSendQuote()
        await store.submitSend()

        #expect(store.sendComposer.submittedTransaction?.txid == "mon-send")
        #expect(store.sendComposer.submittedTransaction?.explorerLabel == "View on MonadScan")
        #expect(store.sendComposer.submittedTransaction?.explorerURL?.absoluteString == "https://monadscan.com/tx/mon-send")
    }

    @MainActor
    @Test
    func renameGroupAndWalletUpdatesStoreState() async throws {
        let store = makeTestStore()
        let mnemonicPhrase = try store.derivationService.generateMnemonicPhrase()

        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newInternal
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Primary"
        store.creationCoordinator.seedSourceMode = .createNew
        store.creationCoordinator.generatedMnemonicPhrase = mnemonicPhrase
        store.creationCoordinator.didConfirmGeneratedPhrase = true
        store.creationCoordinator.walletName = "Wallet A"
        store.creationCoordinator.chain = .bitcoin
        _ = await store.createWalletFromDraft()

        guard let groupID = store.selectedGroup?.id, let walletID = store.selectedWallet?.id else {
            Issue.record("Expected created wallet and group")
            return
        }

        await store.renameGroup(groupID, to: "Main Group")
        await store.renameWallet(walletID, to: "Renamed Wallet")

        #expect(store.groups.first(where: { $0.id == groupID })?.name == "Main Group")
        #expect(store.wallets.first(where: { $0.id == walletID })?.name == "Renamed Wallet")
    }

    @MainActor
    @Test
    func archivingSelectedWalletFallsBackToAnotherActiveWallet() async throws {
        let store = makeTestStore()
        let mnemonicPhrase = try store.derivationService.generateMnemonicPhrase()

        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newInternal
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Primary"
        store.creationCoordinator.seedSourceMode = .createNew
        store.creationCoordinator.generatedMnemonicPhrase = mnemonicPhrase
        store.creationCoordinator.didConfirmGeneratedPhrase = true
        store.creationCoordinator.walletName = "Wallet A"
        store.creationCoordinator.chain = .bitcoin
        _ = await store.createWalletFromDraft()

        guard let groupID = store.selectedGroup?.id, let firstWalletID = store.selectedWallet?.id else {
            Issue.record("Expected first created wallet")
            return
        }

        store.creationCoordinator.begin(entryPoint: .switcher)
        store.creationCoordinator.groupMode = .existingGroup
        store.creationCoordinator.action = .addInternalWallet
        store.creationCoordinator.existingGroupID = groupID
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.walletName = "Wallet B"
        store.creationCoordinator.chain = .bitcoin
        _ = await store.createWalletFromDraft()

        guard let secondWalletID = store.selectedWallet?.id else {
            Issue.record("Expected second created wallet")
            return
        }

        await store.archiveWallet(secondWalletID)

        #expect(store.selectedWalletID == firstWalletID)
        #expect(store.wallets.first(where: { $0.id == secondWalletID })?.isArchived == true)
        #expect(store.archivedSections.flatMap(\.wallets).contains(where: { $0.id == secondWalletID }))
    }

    @MainActor
    @Test
    func importedGroupCreationMarksBackupStatusBackedUp() async throws {
        let store = makeTestStore()
        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newImported
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Imports"
        store.creationCoordinator.chain = .bitcoin
        store.creationCoordinator.walletName = "Imported BTC"
        store.creationCoordinator.importedSecret = "KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn"

        _ = await store.createWalletFromDraft()

        #expect(store.selectedGroup?.backupState.status == .backedUp)
    }

    @Test
    func hardwarePublicAccountImportParsesDescriptorAndXpub() throws {
        let service = HardwarePublicAccountImportService()
        let descriptorPayload = try makeHardwareDescriptor(accountIndex: 0)
        let xpubPayload = try makeHardwareAccountXpub(accountIndex: 0)

        let descriptorPreview = try service.parsePayload(descriptorPayload)
        let xpubPreview = try service.parsePayload(xpubPayload)

        #expect(descriptorPreview.metadata.importKind == .descriptor)
        #expect(xpubPreview.metadata.importKind == .xpub)
        #expect(descriptorPreview.receiveAddress == xpubPreview.receiveAddress)
        #expect(descriptorPreview.changeAddress == xpubPreview.changeAddress)
        #expect(descriptorPreview.metadata.accountIndex == 0)
        #expect(xpubPreview.metadata.accountIndex == 0)
    }

    @MainActor
    @Test
    func hardwareGroupCreationFromDescriptorCreatesLiveWatchOnlyWallet() async throws {
        let store = makeTestStore()
        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newHardware
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Coldcard"
        store.creationCoordinator.walletName = "Vault BTC"
        store.creationCoordinator.updateHardwareImportPayload(try makeHardwareDescriptor(accountIndex: 0))

        let didCreate = await store.createWalletFromDraft()

        #expect(didCreate)
        #expect(store.selectedGroup?.kind == .hardware)
        #expect(store.selectedGroup?.provisioningState == .hardwareWatchOnly)
        #expect(store.selectedGroup?.backupState.status == .notApplicable)
        #expect(store.selectedWallet?.provenanceKind == .hardwareAccount)
        #expect(store.selectedWallet?.provisioningState == .hardwareWatchOnly)
        #expect(store.selectedWallet?.isWatchOnly == true)
        #expect(store.selectedWallet?.supportsSigning == false)
        #expect(store.selectedWallet?.requiresHardwareSigner == true)
        #expect(store.selectedWallet?.hardwarePublicAccount?.importKind == .descriptor)

        guard let selectedWallet = store.selectedWallet else {
            Issue.record("Expected selected hardware wallet")
            return
        }

        await store.refresh(wallet: selectedWallet, showLoading: false)

        #expect(store.runtimeState(for: selectedWallet.id)?.balanceStatus == .synced)
        #expect(store.runtimeState(for: selectedWallet.id)?.receiveAddress?.hasPrefix("bc1") == true)
        #expect(store.canSendSelectedWallet == false)
    }

    @MainActor
    @Test
    func addHardwareAccountToExistingGroupUsesXpubFallback() async throws {
        let store = makeTestStore()
        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newHardware
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Hardware"
        store.creationCoordinator.walletName = "Account Zero"
        store.creationCoordinator.updateHardwareImportPayload(try makeHardwareDescriptor(accountIndex: 0))
        _ = await store.createWalletFromDraft()

        guard let groupID = store.selectedGroup?.id else {
            Issue.record("Expected hardware group")
            return
        }

        store.creationCoordinator.begin(entryPoint: .switcher)
        store.creationCoordinator.groupMode = .existingGroup
        store.creationCoordinator.action = .addHardwareAccount
        store.creationCoordinator.existingGroupID = groupID
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.walletName = "Account One"
        store.creationCoordinator.updateHardwareImportPayload(try makeHardwareAccountXpub(accountIndex: 1))

        let didCreate = await store.createWalletFromDraft()

        #expect(didCreate)
        #expect(store.wallets.filter { $0.groupID == groupID }.count == 2)
        #expect(store.selectedWallet?.hardwarePublicAccount?.importKind == .xpub)
        #expect(store.selectedWallet?.accountIndex == 1)
    }

    @MainActor
    @Test
    func portfolioOverviewDeduplicatesImportedWalletsAcrossGroups() async throws {
        let store = makeTestStore()
        await store.start()

        let duplicatedSecret = "0x4c0883a69102937d6231471b5dbb6204fe512961708279ad9d4f0f8c1227bc5f"

        for groupName in ["Imports A", "Imports B"] {
            store.creationCoordinator.begin(entryPoint: .emptyState)
            store.creationCoordinator.groupMode = .newGroup
            store.creationCoordinator.action = .newImported
            store.creationCoordinator.step = .walletDetails
            store.creationCoordinator.groupName = groupName
            store.creationCoordinator.chain = .monad
            store.creationCoordinator.walletName = "Shared MON"
            store.creationCoordinator.importedSecret = duplicatedSecret
            _ = await store.createWalletFromDraft()
        }

        for wallet in store.wallets {
            await store.refresh(wallet: wallet, showLoading: false)
        }

        guard let snapshot = store.portfolioOverview.snapshot else {
            Issue.record("Expected portfolio snapshot")
            return
        }

        #expect(store.wallets.count == 2)
        #expect(snapshot.walletSeries.count == 2)
        #expect(snapshot.slices.count == 1)

        let singleSliceValue = snapshot.slices.first?.currentValueUSD ?? 0
        #expect(abs(snapshot.totalValueUSD - singleSliceValue) < 0.0001)
        #expect(abs((snapshot.totalSeries.last?.valueUSD ?? 0) - singleSliceValue) < 0.0001)
    }

    @MainActor
    @Test
    func manualRestoreReplacesLocalInternalSeedWithCloudBackup() async throws {
        let seedBackup = MemorySeedVaultBackup()
        let harness = makeTestHarness(
            seedBackup: seedBackup,
            cloudSyncEnabled: true,
            cloudAvailability: { .available }
        )
        let store = harness.store
        await store.start()

        let localPhrase = try store.derivationService.generateMnemonicPhrase()
        let cloudPhrase = try store.derivationService.generateMnemonicPhrase()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newInternal
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Primary"
        store.creationCoordinator.seedSourceMode = .importPhrase
        store.creationCoordinator.importedMnemonicPhrase = localPhrase
        store.creationCoordinator.walletName = "Main BTC"
        store.creationCoordinator.chain = .bitcoin

        _ = await store.createWalletFromDraft()

        guard let groupID = store.selectedGroup?.id else {
            Issue.record("Expected internal group")
            return
        }

        let remoteRepository = SeedVaultRepository(
            localStore: LocalSeedVaultStore(fileURL: harness.directoryURL.appendingPathComponent("remote-seed-vaults.json")),
            keyStore: harness.seedKeyStore,
            backup: seedBackup
        )
        _ = try await remoteRepository.storeMnemonic(cloudPhrase, for: groupID)

        await store.restoreFromICloud()
        let restoredPhrase = try await harness.seedVaultRepository.loadMnemonic(for: groupID)

        #expect(restoredPhrase == cloudPhrase)
    }

    @MainActor
    @Test
    func manualRestoreReplacesLocalImportedSecretWithCloudBackup() async throws {
        let importedBackup = MemoryImportedSecretBackup()
        let harness = makeTestHarness(
            importedBackup: importedBackup,
            cloudSyncEnabled: true,
            cloudAvailability: { .available }
        )
        let store = harness.store
        await store.start()

        let localSecret = "0x0000000000000000000000000000000000000000000000000000000000000001"
        let cloudSecret = "0x0000000000000000000000000000000000000000000000000000000000000002"

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newImported
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Imported"
        store.creationCoordinator.chain = .monad
        store.creationCoordinator.walletName = "MON"
        store.creationCoordinator.importedSecret = localSecret

        _ = await store.createWalletFromDraft()

        guard let secretID = store.selectedWallet?.importedSecretID else {
            Issue.record("Expected imported secret")
            return
        }

        let cloudAccount = try store.derivationService.deriveImportedMonadAccount(privateKeyHex: cloudSecret)
        let remoteRepository = ImportedSecretRepository(
            localStore: LocalImportedSecretStore(fileURL: harness.directoryURL.appendingPathComponent("remote-imported-secrets.json")),
            keyStore: harness.importedKeyStore,
            backup: importedBackup
        )
        _ = try await remoteRepository.storeSecret(
            ImportedSecretRecord(
                id: secretID,
                chain: .monad,
                network: .mainnet,
                normalizedSecret: cloudSecret,
                fingerprint: cloudAccount.address,
                createdAt: .now,
                modifiedAt: .now
            )
        )

        await store.restoreFromICloud()
        let restoredRecord = try await harness.importedSecretRepository.loadRecord(for: secretID)

        #expect(restoredRecord?.normalizedSecret == cloudSecret)
    }

    @MainActor
    @Test
    func archivedGroupsAreExcludedFromExistingGroupCompatibility() {
        let coordinator = WalletCreationCoordinator()
        let groups = [
            CustodyGroupRecord(
                name: "Archived Internal",
                kind: .internalSeed,
                provisioningState: .seedBacked,
                isArchived: true
            )
        ]

        #expect(coordinator.hasCompatibleExistingGroups(in: groups) == false)
        #expect(coordinator.availableActions(for: .existingGroup, groups: groups).isEmpty)
    }

    @MainActor
    @Test
    func permanentlyDeletingArchivedImportedWalletRemovesItFromStore() async throws {
        let store = makeTestStore()
        await store.start()

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newImported
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Cold Imports"
        store.creationCoordinator.chain = .bitcoin
        store.creationCoordinator.walletName = "Imported BTC"
        store.creationCoordinator.importedSecret = "KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn"
        _ = await store.createWalletFromDraft()

        guard let walletID = store.selectedWallet?.id else {
            Issue.record("Expected imported wallet")
            return
        }

        await store.archiveWallet(walletID)
        try await store.permanentlyDeleteWallet(walletID)

        #expect(store.wallets.contains(where: { $0.id == walletID }) == false)
    }

    @Test
    func secretShareEvaluateMatchesKnownLinearVector() {
        let service = SecretShareService()

        #expect(service.evaluate(coefficients: Data(), x: 91) == 0)
        #expect(service.evaluate(coefficients: Data([0x05]), x: 0xC7) == 0x05)
        #expect(service.evaluate(coefficients: Data([0x07, 0x57]), x: 0x13) == 0xF9)
    }

    @Test
    func secretShareEncodingProducesStableDeterministicVector() throws {
        let service = SecretShareService()
        let shares = try service.encodeShares(
            secretBytes: Data([1, 2, 3, 4]),
            threshold: 3,
            totalShares: 5,
            deterministicSeed: 1337
        )

        #expect(shares.map(testHex) == [
            "01c33a5e74",
            "021e250954",
            "03dc1d5424",
            "04090be152",
            "05cb33bc22",
        ])
    }

    @Test
    func secretShareExportDefaultsToThreeOfFiveAndRoundTripsFromThresholdSubset() throws {
        let service = SecretShareService()
        let phrase = normalizedKnownMnemonic()
        let exported = try service.exportShares(
            normalizedPhrase: phrase,
            configuration: SecretShareExportConfiguration(),
            sharePasswords: Array(repeating: nil, count: SecretShareExportConfiguration.defaultTotalShares)
        )

        #expect(exported.count == 5)
        #expect(exported.first?.envelope.threshold == 3)
        #expect(exported.first?.envelope.totalShares == 5)

        let collected = try [0, 2, 4].map { try service.collectShare(from: exported[$0].envelope) }
        let recovered = try service.recoverPhrase(from: collected)

        #expect(recovered == phrase)
        #expect(exported.first?.exportPayload.contains("|") == false)
        #expect(exported.first?.exportPayload.contains("=") == false)
    }

    @Test
    func secretShareParsingAcceptsBase64URLAndLegacyHexPayloads() throws {
        let service = SecretShareService()
        let phrase = normalizedKnownMnemonic()
        let exported = try service.exportShares(
            normalizedPhrase: phrase,
            configuration: SecretShareExportConfiguration(threshold: 2, totalShares: 3),
            sharePasswords: [nil, nil, nil]
        )

        let base64Envelope = try service.parseEnvelope(encodedPayload: exported[0].exportPayload)
        let legacyHexEnvelope = try service.parseEnvelope(encodedPayload: exported[0].envelope.encodedHex)

        #expect(base64Envelope.version == legacyHexEnvelope.version)
        #expect(base64Envelope.seedFingerprint == legacyHexEnvelope.seedFingerprint)
        #expect(base64Envelope.threshold == legacyHexEnvelope.threshold)
        #expect(base64Envelope.totalShares == legacyHexEnvelope.totalShares)
        #expect(base64Envelope.shareIndex == legacyHexEnvelope.shareIndex)
        #expect(base64Envelope.encodedString == legacyHexEnvelope.encodedString)
        #expect(base64Envelope.seedFingerprint == exported[0].envelope.seedFingerprint)
    }

    @Test
    func encryptedSecretShareRequiresCorrectPassword() throws {
        let service = SecretShareService()
        let phrase = normalizedKnownMnemonic()
        let exported = try service.exportShares(
            normalizedPhrase: phrase,
            configuration: SecretShareExportConfiguration(threshold: 2, totalShares: 3),
            sharePasswords: ["amber", nil, nil]
        )

        let parsed = try service.parseEnvelope(encodedPayload: exported[0].exportPayload)
        #expect(parsed.isEncrypted)

        do {
            _ = try service.collectShare(from: parsed)
            Issue.record("Expected missing password error")
        } catch SecretShareError.missingPassword {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        do {
            _ = try service.collectShare(from: parsed, password: "wrong")
            Issue.record("Expected invalid password error")
        } catch SecretShareError.invalidPassword {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        let collected = try service.collectShare(from: parsed, password: "amber")
        #expect(collected.wasEncrypted)

        let plainCollected = try service.collectShare(from: exported[1].envelope)
        let recovered = try service.recoverPhrase(from: [collected, plainCollected])
        #expect(recovered == phrase)
    }

    @Test
    func secretShareRecoveryRejectsMixedSetsAndDuplicateIndexes() throws {
        let service = SecretShareService()
        let phraseA = normalizedKnownMnemonic()
        let phraseB = "legal winner thank year wave sausage worth useful legal winner thank yellow"
        let normalizedB = InternalWalletDerivationService().normalizedMnemonicPhrase(phraseB)

        let exportedA = try service.exportShares(
            normalizedPhrase: phraseA,
            configuration: SecretShareExportConfiguration(threshold: 2, totalShares: 3),
            sharePasswords: [nil, nil, nil]
        )
        let exportedB = try service.exportShares(
            normalizedPhrase: normalizedB,
            configuration: SecretShareExportConfiguration(threshold: 2, totalShares: 3),
            sharePasswords: [nil, nil, nil]
        )

        let a0 = try service.collectShare(from: exportedA[0].envelope)
        let a1 = try service.collectShare(from: exportedA[1].envelope)
        let b0 = try service.collectShare(from: exportedB[0].envelope)

        do {
            _ = try service.recoverPhrase(from: [a0, b0])
            Issue.record("Expected mismatched share set error")
        } catch SecretShareError.mismatchedShareSet {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        do {
            _ = try service.recoverPhrase(from: [a0, a0, a1])
            Issue.record("Expected duplicate share index error")
        } catch SecretShareError.duplicateShareIndex {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test
    func secretShareEncodingRejectsOutOfRangeThresholdsAndShareCounts() {
        let service = SecretShareService()

        do {
            _ = try service.encodeShares(secretBytes: Data([1]), threshold: 0, totalShares: 2, deterministicSeed: 7)
            Issue.record("Expected invalid threshold error")
        } catch SecretShareError.invalidThreshold {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        do {
            _ = try service.encodeShares(secretBytes: Data([1]), threshold: 3, totalShares: 2, deterministicSeed: 7)
            Issue.record("Expected invalid share count error")
        } catch SecretShareError.invalidShareCount {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @MainActor
    @Test
    func combineSharesRecoveredPhraseCreatesInternalSeedGroup() async throws {
        let store = makeTestStore()
        await store.start()

        let phrase = normalizedKnownMnemonic()
        let exported = try store.secretShareService.exportShares(
            normalizedPhrase: phrase,
            configuration: SecretShareExportConfiguration(),
            sharePasswords: ["north", nil, nil, nil, nil]
        )

        let collected = try [
            store.secretShareService.collectShare(from: exported[0].envelope, password: "north"),
            store.secretShareService.collectShare(from: exported[2].envelope),
            store.secretShareService.collectShare(from: exported[4].envelope),
        ]
        let recovered = try store.secretShareService.recoverPhrase(from: collected)

        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newInternal
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Shares"
        store.creationCoordinator.walletName = "Shared BTC"
        store.creationCoordinator.chain = .bitcoin
        store.creationCoordinator.seedSourceMode = .combineShares
        store.creationCoordinator.shareRecovery.collectedShares = collected
        store.creationCoordinator.shareRecovery.recoveredMnemonicPhrase = recovered

        let didCreate = await store.createWalletFromDraft()

        #expect(didCreate)
        #expect(store.selectedGroup?.name == "Shares")
        #expect(store.selectedWallet?.name == "Shared BTC")
        #expect(await store.revealRecoveryPhraseForSelectedWallet() == phrase)
    }

    @MainActor
    @Test
    func restoredInternalGroupDiscoveryFindsMonadWhenBitcoinFirstAccountIsEmpty() async throws {
        let store = makeTestHarness(
            bitcoinInternalActiveAccountIndexes: [],
            monadInternalActiveAccountIndexes: [0]
        ).store
        await store.start()

        let phrase = normalizedKnownMnemonic()
        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newInternal
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Recovered"
        store.creationCoordinator.seedSourceMode = .importPhrase
        store.creationCoordinator.importedMnemonicPhrase = phrase
        store.creationCoordinator.walletName = "Recovered BTC"
        store.creationCoordinator.chain = .bitcoin

        let didCreate = await store.createWalletFromDraft()

        #expect(didCreate)
        let hasBitcoinAccountZero = store.wallets.contains { wallet in
            wallet.chain == .bitcoin && wallet.accountIndex == 0
        }
        let hasMonadAccountZero = store.wallets.contains { wallet in
            wallet.chain == .monad && wallet.accountIndex == 0
        }

        #expect(hasBitcoinAccountZero)
        #expect(hasMonadAccountZero)
    }

    @MainActor
    @Test
    func recurringInternalDiscoveryPersistsNewlyFoundAccounts() async throws {
        let harness = makeTestHarness(
            bitcoinInternalActiveAccountIndexes: [0],
            monadInternalActiveAccountIndexes: []
        )
        let store = harness.store
        await store.start()

        let phrase = normalizedKnownMnemonic()
        store.creationCoordinator.begin(entryPoint: .emptyState)
        store.creationCoordinator.groupMode = .newGroup
        store.creationCoordinator.action = .newInternal
        store.creationCoordinator.step = .walletDetails
        store.creationCoordinator.groupName = "Discovery"
        store.creationCoordinator.seedSourceMode = .importPhrase
        store.creationCoordinator.importedMnemonicPhrase = phrase
        store.creationCoordinator.walletName = "Discovery BTC"
        store.creationCoordinator.chain = .bitcoin
        _ = await store.createWalletFromDraft()

        let hasAnyMonadWallet = store.wallets.contains { wallet in
            wallet.chain == .monad
        }
        #expect(hasAnyMonadWallet == false)

        await harness.accountProfile.setActiveAccounts([0], for: .monad)
        await store.discoverInternalAccountsIfNeeded()

        let hasDiscoveredMonadAccountZero = store.wallets.contains { wallet in
            wallet.chain == .monad && wallet.accountIndex == 0
        }
        #expect(hasDiscoveredMonadAccountZero)
    }

    @MainActor
    private func makeTestStore() -> WalletSelectionStore {
        makeTestHarness().store
    }

    private func makeHardwareAccountXpub(accountIndex: Int) throws -> String {
        let mnemonic = try Mnemonic(seedPhrase: "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about")
        let seed = try mnemonic.seed().get()
        let account = try ExtendedKey(seedData: seed, version: .mainnet(.private))
            .privateKey(atIndex: .hardened(84))
            .privateKey(atIndex: .hardened(0))
            .privateKey(atIndex: .hardened(accountIndex))
            .publicKey()
        return account.description
    }

    private func makeHardwareDescriptor(accountIndex: Int) throws -> String {
        let xpub = try makeHardwareAccountXpub(accountIndex: accountIndex)
        return [
            "wpkh([d34db33f/84h/0h/\(accountIndex)h]\(xpub)/0/*)",
            "wpkh([d34db33f/84h/0h/\(accountIndex)h]\(xpub)/1/*)"
        ]
        .joined(separator: "\n")
    }

    @MainActor
    private func makeTestHarness(
        seedBackup: (any SeedVaultBackingUp)? = nil,
        importedBackup: (any ImportedSecretBackingUp)? = nil,
        cloudSyncEnabled: Bool = false,
        cloudAvailability: @escaping @Sendable () async -> CloudBackupAvailabilityState = { .available },
        bitcoinInternalActiveAccountIndexes: Set<Int> = [0],
        monadInternalActiveAccountIndexes: Set<Int> = []
    ) -> TestHarness {
        let directoryURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let metadataURL = directoryURL.appendingPathComponent("wallet-metadata.json")
        let vaultURL = directoryURL.appendingPathComponent("seed-vaults.json")
        let importedSecretsURL = directoryURL.appendingPathComponent("imported-secrets.json")
        let marketPricesURL = directoryURL.appendingPathComponent("market-prices.json")
        let seedKeyStore = InMemoryVaultKeyStore(masterKey: Data(repeating: 7, count: 32))
        let importedKeyStore = InMemoryVaultKeyStore(masterKey: Data(repeating: 3, count: 32))
        let resolvedSeedBackup = seedBackup ?? NoOpSeedVaultBackup()
        let resolvedImportedBackup = importedBackup ?? NoOpImportedSecretBackup()

        let seedVaultRepository = SeedVaultRepository(
            localStore: LocalSeedVaultStore(fileURL: vaultURL),
            keyStore: seedKeyStore,
            backup: resolvedSeedBackup
        )
        let importedSecretRepository = ImportedSecretRepository(
            localStore: LocalImportedSecretStore(fileURL: importedSecretsURL),
            keyStore: importedKeyStore,
            backup: resolvedImportedBackup
        )
        let backupRestoreService = BackupRestoreService(
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository,
            cloudSyncEnabled: cloudSyncEnabled,
            availabilityProvider: cloudAvailability
        )
        let derivationService = InternalWalletDerivationService()
        let accountProfile = MockInternalAccountProfile(
            bitcoinActiveAccountIndexes: bitcoinInternalActiveAccountIndexes,
            monadActiveAccountIndexes: monadInternalActiveAccountIndexes
        )
        let bitcoinService = MockBitcoinChainService(accountProfile: accountProfile)
        let monadService = MockMonadChainService(accountProfile: accountProfile)
        let marketPriceSession = URLSession(configuration: {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [MockMarketPriceURLProtocol.self]
            return configuration
        }())
        let marketPriceService = MarketPriceService(
            configuration: MarketPriceConfiguration(
                baseURL: URL(string: "https://example.com/api")!,
                bitcoinAssetID: "bitcoin",
                monadAssetID: "monad",
                apiKey: nil
            ),
            localStore: LocalMarketPriceStore(fileURL: marketPricesURL),
            session: marketPriceSession
        )
        let portfolioOverview = PortfolioOverviewStore(
            aggregationService: PortfolioAggregationService(marketPriceService: marketPriceService)
        )
        let syncService = WalletSyncService(
            bitcoinService: bitcoinService,
            monadService: monadService,
            derivationService: derivationService,
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository
        )
        let discoveryService = InternalAccountDiscoveryService(
            syncService: syncService,
            defaultNetwork: .mainnet
        )
        let secretShareService = SecretShareService()
        let sendService = WalletSendService(
            bitcoinService: bitcoinService,
            monadService: monadService,
            derivationService: derivationService,
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository
        )

        let store = WalletSelectionStore(
            repository: WalletMetadataRepository(
                localStore: LocalMetadataStore(fileURL: metadataURL),
                metadataSync: NoOpMetadataSync()
            ),
            backupRestoreService: backupRestoreService,
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository,
            internalAccountDiscoveryService: discoveryService,
            derivationService: derivationService,
            runtimeCoordinator: WalletRuntimeCoordinator(syncService: syncService),
            sendService: sendService,
            marketPriceService: marketPriceService,
            secretShareService: secretShareService,
            portfolioOverview: portfolioOverview,
            launchConfiguration: AppLaunchConfiguration(
                resetLocalStore: true,
                cloudSyncEnabled: cloudSyncEnabled,
                testnetEnabled: false,
                defaultNetwork: .mainnet,
                bitcoinProvider: BitcoinProviderConfiguration(
                    mainnetBaseURL: URL(string: "https://example.com")!,
                    testnetBaseURL: URL(string: "https://example.com")!
                ),
                monadRPC: MonadRPCConfiguration(
                    mainnetURL: URL(string: "https://example.com")!,
                    testnetURL: nil,
                    mainnetChainID: 143,
                    testnetChainID: nil
                ),
                monadHistory: MonadHistoryProviderConfiguration(
                    mainnetBaseURL: nil,
                    testnetBaseURL: nil,
                    apiKey: nil
                ),
                marketPrices: MarketPriceConfiguration(
                    baseURL: URL(string: "https://example.com/api")!,
                    bitcoinAssetID: "bitcoin",
                    monadAssetID: "monad",
                    apiKey: nil
                ),
                breezSpark: BreezSparkConfiguration(
                    apiKey: nil,
                    realTimeSyncServerURL: nil,
                    lnurlDomain: nil
                )
            ),
            authenticator: ImmediateDeviceAuthenticator()
        )

        return TestHarness(
            directoryURL: directoryURL,
            store: store,
            seedVaultRepository: seedVaultRepository,
            importedSecretRepository: importedSecretRepository,
            seedKeyStore: seedKeyStore,
            importedKeyStore: importedKeyStore,
            accountProfile: accountProfile
        )
    }
}

private func testHex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
}

private func normalizedKnownMnemonic() -> String {
    InternalWalletDerivationService().normalizedMnemonicPhrase(
        "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
    )
}

private struct TestHarness {
    let directoryURL: URL
    let store: WalletSelectionStore
    let seedVaultRepository: SeedVaultRepository
    let importedSecretRepository: ImportedSecretRepository
    let seedKeyStore: InMemoryVaultKeyStore
    let importedKeyStore: InMemoryVaultKeyStore
    let accountProfile: MockInternalAccountProfile
}

private actor MockInternalAccountProfile {
    private var bitcoinActiveAccountIndexes: Set<Int>
    private var monadActiveAccountIndexes: Set<Int>

    init(
        bitcoinActiveAccountIndexes: Set<Int>,
        monadActiveAccountIndexes: Set<Int>
    ) {
        self.bitcoinActiveAccountIndexes = bitcoinActiveAccountIndexes
        self.monadActiveAccountIndexes = monadActiveAccountIndexes
    }

    func isActive(chain: WalletChain, accountIndex: Int) -> Bool {
        switch chain {
        case .bitcoin:
            return bitcoinActiveAccountIndexes.contains(accountIndex)
        case .monad:
            return monadActiveAccountIndexes.contains(accountIndex)
        }
    }

    func setActiveAccounts(_ accountIndexes: Set<Int>, for chain: WalletChain) {
        switch chain {
        case .bitcoin:
            bitcoinActiveAccountIndexes = accountIndexes
        case .monad:
            monadActiveAccountIndexes = accountIndexes
        }
    }
}

private actor MemorySeedVaultBackup: SeedVaultBackingUp {
    private var envelopes: [UUID: EncryptedSeedVaultEnvelope] = [:]

    func fetchEnvelope(groupID: UUID) async throws -> EncryptedSeedVaultEnvelope? {
        envelopes[groupID]
    }

    func saveEnvelope(_ envelope: EncryptedSeedVaultEnvelope) async throws {
        let groupID = await envelope.groupID
        envelopes[groupID] = envelope
    }

    func deleteEnvelope(groupID: UUID) async throws {
        envelopes.removeValue(forKey: groupID)
    }
}

private actor MemoryImportedSecretBackup: ImportedSecretBackingUp {
    private var envelopes: [UUID: EncryptedImportedSecretEnvelope] = [:]

    func fetchEnvelope(secretID: UUID) async throws -> EncryptedImportedSecretEnvelope? {
        envelopes[secretID]
    }

    func saveEnvelope(_ envelope: EncryptedImportedSecretEnvelope) async throws {
        let secretID = await envelope.secretID
        envelopes[secretID] = envelope
    }

    func deleteEnvelope(secretID: UUID) async throws {
        envelopes.removeValue(forKey: secretID)
    }
}

private final class MockMarketPriceURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "example.com"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else { return }
        let data: Data

        if url.path.contains("simple/price") {
            data = Data(#"{"bitcoin":{"usd":65000,"usd_24h_change":2.5},"monad":{"usd":1.25,"usd_24h_change":4.2}}"#.utf8)
        } else if url.path.contains("market_chart/range") {
            let now = Date().timeIntervalSince1970 * 1_000
            let one = now - 3_600_000
            let two = now - 1_800_000
            data = Data("""
            {"prices":[[\(Int(one)),65000.0],[\(Int(two)),65100.0],[\(Int(now)),65200.0]]}
            """.utf8)
        } else {
            data = Data("{}".utf8)
        }

        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private struct MockBitcoinChainService: BitcoinChainServicing {
    let accountProfile: MockInternalAccountProfile

    func refreshState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService
    ) async throws -> WalletRuntimeStateRecord {
        let address: String
        let watchOnlySecondaryAddress: String?
        switch secretMaterial {
        case let .mnemonicPhrase(mnemonicPhrase):
            address = try derivationService.deriveWalletMetadata(
                mnemonicPhrase: mnemonicPhrase,
                chain: .bitcoin,
                accountIndex: wallet.accountIndex ?? 0,
                network: wallet.network
            ).primaryReceiveAddress
            watchOnlySecondaryAddress = nil
        case let .importedSecret(importedSecret):
            address = try derivationService.deriveImportedBitcoinKeyMaterial(
                wif: importedSecret,
                network: wallet.network
            ).address
            watchOnlySecondaryAddress = nil
        case let .hardwarePublicAccount(metadata):
            let service = HardwarePublicAccountImportService()
            address = try service.deriveAddress(
                from: metadata,
                network: wallet.network,
                branch: 0,
                index: 0
            ).address
            watchOnlySecondaryAddress = metadata.supportsChangeDerivation
                ? try service.deriveAddress(from: metadata, network: wallet.network, branch: 1, index: 0).address
                : nil
        }

        let isActiveInternalAccount: Bool
        switch secretMaterial {
        case .mnemonicPhrase:
            isActiveInternalAccount = await accountProfile.isActive(chain: .bitcoin, accountIndex: wallet.accountIndex ?? 0)
        case .importedSecret:
            isActiveInternalAccount = true
        case .hardwarePublicAccount:
            isActiveInternalAccount = await accountProfile.isActive(chain: .bitcoin, accountIndex: wallet.accountIndex ?? 0)
        }

        return WalletRuntimeStateRecord(
            walletID: wallet.id,
            receiveAddress: address,
            secondaryReceiveAddress: watchOnlySecondaryAddress,
            receiveAddressStatus: .ready,
            balanceStatus: .synced,
            activityStatus: .synced,
            balanceSnapshot: WalletBalanceSnapshot(
                confirmedAtomic: isActiveInternalAccount ? "125000000" : "0",
                pendingAtomic: isActiveInternalAccount ? "50000" : "0",
                assetSymbol: "BTC"
            ),
            activity: isActiveInternalAccount
                ? [
                    WalletActivityRecord(
                        txid: "btc-1",
                        direction: .incoming,
                        status: .confirmed,
                        amountAtomic: "125000000",
                        counterparty: "bc1qexample",
                        timestamp: .now
                    )
                ]
                : [],
            lastDerivedAt: .now,
            lastSyncedAt: .now,
            bitcoinSpendableOutputs: isActiveInternalAccount
                ? [
                    BitcoinSpendableOutput(
                        txid: "btc-utxo",
                        vout: 0,
                        valueSats: 125000000,
                        address: address,
                        branch: 0,
                        index: 0,
                        scriptPubKeyHex: "0014deadbeefdeadbeefdeadbeefdeadbeefdeadbeef",
                        confirmed: true,
                        blockHeight: 1
                    )
                ]
                : []
        )
    }

    func prepareSend(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendQuote {
        WalletSendQuote(
            recipient: recipient,
            amountAtomic: amountAtomic ?? "100000000",
            feeAtomic: "5000",
            totalAtomic: amountAtomic.map { ChainAmount.addAtomic($0, "5000") } ?? "100005000"
        )
    }

    func send(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendResult {
        let quote = try await prepareSend(
            wallet: wallet,
            runtimeState: runtimeState,
            secretMaterial: secretMaterial,
            derivationService: derivationService,
            recipient: recipient,
            amountAtomic: amountAtomic,
            useMaxAmount: useMaxAmount,
            feeTier: feeTier
        )
        return WalletSendResult(
            txid: "btc-send",
            quote: quote,
            activityRecord: WalletActivityRecord(
                txid: "btc-send",
                direction: .outgoing,
                status: .pending,
                amountAtomic: quote.amountAtomic,
                counterparty: recipient,
                timestamp: .now
            )
        )
    }
}

private struct MockMonadChainService: MonadChainServicing {
    let accountProfile: MockInternalAccountProfile

    func refreshState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService
    ) async throws -> WalletRuntimeStateRecord {
        let address: String
        switch secretMaterial {
        case let .mnemonicPhrase(mnemonicPhrase):
            address = try derivationService.deriveWalletMetadata(
                mnemonicPhrase: mnemonicPhrase,
                chain: .monad,
                accountIndex: wallet.accountIndex ?? 0,
                network: wallet.network
            ).primaryReceiveAddress
        case let .importedSecret(importedSecret):
            address = try derivationService.deriveImportedMonadAccount(privateKeyHex: importedSecret).address
        case .hardwarePublicAccount:
            throw MonadChainError.signingFailed
        }

        let isActiveInternalAccount: Bool
        switch secretMaterial {
        case .mnemonicPhrase:
            isActiveInternalAccount = await accountProfile.isActive(chain: .monad, accountIndex: wallet.accountIndex ?? 0)
        case .importedSecret:
            isActiveInternalAccount = true
        case .hardwarePublicAccount:
            isActiveInternalAccount = false
        }

        return WalletRuntimeStateRecord(
            walletID: wallet.id,
            receiveAddress: address,
            receiveAddressStatus: .ready,
            balanceStatus: .synced,
            activityStatus: .synced,
            balanceSnapshot: WalletBalanceSnapshot(
                confirmedAtomic: isActiveInternalAccount ? "5000000000000000000" : "0",
                pendingAtomic: "0",
                assetSymbol: "MON"
            ),
            activity: isActiveInternalAccount
                ? [
                    WalletActivityRecord(
                        txid: "mon-history",
                        direction: .incoming,
                        status: .confirmed,
                        amountAtomic: "5000000000000000000",
                        counterparty: "0xhistory",
                        timestamp: .now
                    )
                ]
                : [],
            lastDerivedAt: .now,
            lastSyncedAt: .now,
            monadNextNonceHex: "0x1"
        )
    }

    func prepareSend(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendQuote {
        let sendAmount = amountAtomic ?? "4990000000000000000"
        return WalletSendQuote(
            recipient: recipient,
            amountAtomic: sendAmount,
            feeAtomic: "21000000000000",
            totalAtomic: ChainAmount.addAtomic(sendAmount, "21000000000000")
        )
    }

    func send(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendResult {
        let quote = try await prepareSend(
            wallet: wallet,
            runtimeState: runtimeState,
            secretMaterial: secretMaterial,
            derivationService: derivationService,
            recipient: recipient,
            amountAtomic: amountAtomic,
            useMaxAmount: useMaxAmount,
            feeTier: feeTier
        )
        return WalletSendResult(
            txid: "mon-send",
            quote: quote,
            activityRecord: WalletActivityRecord(
                txid: "mon-send",
                direction: .outgoing,
                status: .pending,
                amountAtomic: quote.amountAtomic,
                counterparty: recipient,
                timestamp: .now
            )
        )
    }
}
