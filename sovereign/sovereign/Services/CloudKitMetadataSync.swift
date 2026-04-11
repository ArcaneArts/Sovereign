//
//  CloudKitMetadataSync.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CloudKit
import Foundation

protocol WalletMetadataSyncing: Sendable {
    func fetchSnapshot() async throws -> WalletMetadataSnapshot
    func push(snapshot: WalletMetadataSnapshot) async throws
}

struct NoOpMetadataSync: WalletMetadataSyncing {
    func fetchSnapshot() async throws -> WalletMetadataSnapshot {
        WalletMetadataSnapshot()
    }

    func push(snapshot: WalletMetadataSnapshot) async throws {}
}

actor CloudKitMetadataSync: WalletMetadataSyncing {
    enum Constants {
        static let containerIdentifier = "iCloud.art.arcane.sovereign"
        static let groupRecordType = "CustodyGroup"
        static let walletRecordType = "WalletEntry"
        static let selectionRecordType = "WalletSelection"
        static let selectionRecordName = "walletSelection.current"
        static let availabilityCacheTTL: TimeInterval = 300
    }

    private enum Availability {
        case available
        case unavailable
    }

    private let container: CKContainer
    private let database: CKDatabase
    private var cachedAvailability: Availability?
    private var availabilityCheckedAt: Date?

    init(containerIdentifier: String = Constants.containerIdentifier) {
        let container = CKContainer(identifier: containerIdentifier)
        self.container = container
        self.database = container.privateCloudDatabase
    }

    func fetchSnapshot() async throws -> WalletMetadataSnapshot {
        guard await isCloudAccessAvailable() else {
            return WalletMetadataSnapshot()
        }

        do {
            let groupRecords = try await fetchAllRecords(recordType: Constants.groupRecordType)
            let walletRecords = try await fetchAllRecords(recordType: Constants.walletRecordType)
            let selectionRecords = try await fetchAllRecords(recordType: Constants.selectionRecordType)

            let groups = groupRecords.compactMap(makeGroup)
            let wallets = walletRecords.compactMap(makeWallet)
            let selection = selectionRecords.compactMap(makeSelection).max(by: { $0.modifiedAt < $1.modifiedAt })
                ?? WalletSelectionRecord(selectedWalletID: nil)

            return WalletMetadataSnapshot(groups: groups, wallets: wallets, selection: selection)
        } catch {
            if await swallowIfUnavailable(error) {
                return WalletMetadataSnapshot()
            }
            throw error
        }
    }

    func push(snapshot: WalletMetadataSnapshot) async throws {
        guard await isCloudAccessAvailable() else {
            return
        }

        let groupIDs = Set(snapshot.groups.map(groupRecordID))
        let walletIDs = Set(snapshot.wallets.map(walletRecordID))
        let selectionID = selectionRecordID()

        do {
            let remoteGroupIDs = Set(try await fetchAllRecords(recordType: Constants.groupRecordType).map(\.recordID))
            let remoteWalletIDs = Set(try await fetchAllRecords(recordType: Constants.walletRecordType).map(\.recordID))
            let remoteSelectionIDs = Set(try await fetchAllRecords(recordType: Constants.selectionRecordType).map(\.recordID))

            let recordsToSave = snapshot.groups.map(makeGroupRecord)
                + snapshot.wallets.map(makeWalletRecord)
                + [makeSelectionRecord(snapshot.selection)]

            let deletions = Array(remoteGroupIDs.subtracting(groupIDs))
                + Array(remoteWalletIDs.subtracting(walletIDs))
                + Array(remoteSelectionIDs.subtracting([selectionID]))

            guard !recordsToSave.isEmpty || !deletions.isEmpty else {
                return
            }

            try await modifyRecords(saving: recordsToSave, deleting: deletions)
        } catch {
            if await swallowIfUnavailable(error) {
                return
            }
            throw error
        }
    }

    private func fetchAllRecords(recordType: String) async throws -> [CKRecord] {
        var cursor: CKQueryOperation.Cursor?
        var records: [CKRecord] = []

        repeat {
            let page = try await fetchPage(recordType: recordType, cursor: cursor)
            records.append(contentsOf: page.records)
            cursor = page.cursor
        } while cursor != nil

        return records
    }

    private func fetchPage(
        recordType: String,
        cursor: CKQueryOperation.Cursor?
    ) async throws -> (records: [CKRecord], cursor: CKQueryOperation.Cursor?) {
        try await withCheckedThrowingContinuation { continuation in
            var records: [CKRecord] = []
            let operation: CKQueryOperation

            if let cursor {
                operation = CKQueryOperation(cursor: cursor)
            } else {
                operation = CKQueryOperation(query: CKQuery(recordType: recordType, predicate: NSPredicate(value: true)))
            }

            operation.recordMatchedBlock = { _, result in
                if case let .success(record) = result {
                    records.append(record)
                }
            }

            operation.queryResultBlock = { result in
                switch result {
                case let .success(nextCursor):
                    continuation.resume(returning: (records, nextCursor))
                case let .failure(error):
                    continuation.resume(throwing: error)
                }
            }

            database.add(operation)
        }
    }

    private func modifyRecords(saving: [CKRecord], deleting: [CKRecord.ID]) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let operation = CKModifyRecordsOperation(recordsToSave: saving, recordIDsToDelete: deleting)
            operation.modifyRecordsResultBlock = { result in
                switch result {
                case .success:
                    continuation.resume()
                case let .failure(error):
                    continuation.resume(throwing: error)
                }
            }
            operation.savePolicy = .allKeys
            operation.isAtomic = false
            database.add(operation)
        }
    }

    private func groupRecordID(for id: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: "custodyGroup.\(id.uuidString)")
    }

    private func walletRecordID(for id: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: "walletEntry.\(id.uuidString)")
    }

    private func selectionRecordID() -> CKRecord.ID {
        CKRecord.ID(recordName: Constants.selectionRecordName)
    }

    private func groupRecordID(for record: CustodyGroupRecord) -> CKRecord.ID {
        groupRecordID(for: record.id)
    }

    private func walletRecordID(for record: WalletEntryRecord) -> CKRecord.ID {
        walletRecordID(for: record.id)
    }

    private func makeGroupRecord(_ group: CustodyGroupRecord) -> CKRecord {
        let record = CKRecord(recordType: Constants.groupRecordType, recordID: groupRecordID(for: group))
        record["id"] = group.id.uuidString as CKRecordValue
        record["name"] = group.name as CKRecordValue
        record["kind"] = group.kind.rawValue as CKRecordValue
        record["detailLabel"] = group.detailLabel as? CKRecordValue
        record["provisioningState"] = group.provisioningState.rawValue as CKRecordValue
        record["isArchived"] = group.isArchived as CKRecordValue
        record["archivedAt"] = group.archivedAt as NSDate?
        record["backupStatus"] = group.backupState.status.rawValue as CKRecordValue
        record["backupMessage"] = group.backupState.message as? CKRecordValue
        record["backupRecoveryHint"] = group.backupState.recoveryHint as? CKRecordValue
        record["backupLastAttemptedAt"] = group.backupState.lastAttemptedAt as NSDate?
        record["backupLastSuccessfulAt"] = group.backupState.lastSuccessfulAt as NSDate?
        record["createdAt"] = group.createdAt as NSDate
        record["lastOpenedAt"] = group.lastOpenedAt as NSDate?
        record["modifiedAt"] = group.modifiedAt as NSDate
        return record
    }

    private func makeWalletRecord(_ wallet: WalletEntryRecord) -> CKRecord {
        let record = CKRecord(recordType: Constants.walletRecordType, recordID: walletRecordID(for: wallet))
        record["id"] = wallet.id.uuidString as CKRecordValue
        record["groupID"] = wallet.groupID.uuidString as CKRecordValue
        record["chain"] = wallet.chain.rawValue as CKRecordValue
        record["network"] = wallet.network.rawValue as CKRecordValue
        record["name"] = wallet.name as CKRecordValue
        record["provenanceKind"] = wallet.provenanceKind.rawValue as CKRecordValue
        record["supportsSigning"] = wallet.supportsSigning as CKRecordValue
        record["requiresHardwareSigner"] = wallet.requiresHardwareSigner as CKRecordValue
        record["isWatchOnly"] = wallet.isWatchOnly as CKRecordValue
        record["provisioningState"] = wallet.provisioningState.rawValue as CKRecordValue
        record["importedSecretID"] = wallet.importedSecretID?.uuidString as? CKRecordValue
        record["accountIndex"] = wallet.accountIndex as? CKRecordValue
        record["derivationTemplate"] = wallet.derivationTemplate?.rawValue as? CKRecordValue
        record["primaryReceiveAddress"] = wallet.primaryReceiveAddress as? CKRecordValue
        record["secondaryDerivationTemplate"] = wallet.secondaryDerivationTemplate?.rawValue as? CKRecordValue
        record["secondaryReceiveAddress"] = wallet.secondaryReceiveAddress as? CKRecordValue
        record["hardwareImportKind"] = wallet.hardwarePublicAccount?.importKind.rawValue as? CKRecordValue
        record["hardwareNormalizedPayload"] = wallet.hardwarePublicAccount?.normalizedPayload as? CKRecordValue
        record["hardwareAccountXpub"] = wallet.hardwarePublicAccount?.accountXpub as? CKRecordValue
        record["hardwareAccountFingerprint"] = wallet.hardwarePublicAccount?.accountFingerprint as? CKRecordValue
        record["hardwareAccountIndex"] = wallet.hardwarePublicAccount?.accountIndex as? CKRecordValue
        record["hardwareReceiveDescriptor"] = wallet.hardwarePublicAccount?.receiveDescriptor as? CKRecordValue
        record["hardwareChangeDescriptor"] = wallet.hardwarePublicAccount?.changeDescriptor as? CKRecordValue
        record["isArchived"] = wallet.isArchived as CKRecordValue
        record["archivedAt"] = wallet.archivedAt as NSDate?
        record["createdAt"] = wallet.createdAt as NSDate
        record["lastOpenedAt"] = wallet.lastOpenedAt as NSDate?
        record["modifiedAt"] = wallet.modifiedAt as NSDate
        return record
    }

    private func makeSelectionRecord(_ selection: WalletSelectionRecord) -> CKRecord {
        let record = CKRecord(recordType: Constants.selectionRecordType, recordID: selectionRecordID())
        record["selectedWalletID"] = selection.selectedWalletID?.uuidString as? CKRecordValue
        record["modifiedAt"] = selection.modifiedAt as NSDate
        return record
    }

    private func makeGroup(from record: CKRecord) -> CustodyGroupRecord? {
        guard
            let idString = record["id"] as? String,
            let id = UUID(uuidString: idString),
            let name = record["name"] as? String,
            let kindRawValue = record["kind"] as? String,
            let kind = CustodyGroupKind(rawValue: kindRawValue),
            let provisioningRawValue = record["provisioningState"] as? String,
            let provisioningState = ProvisioningState(rawValue: provisioningRawValue),
            let createdAt = record["createdAt"] as? Date,
            let modifiedAt = record["modifiedAt"] as? Date
        else {
            return nil
        }

        return CustodyGroupRecord(
            id: id,
            name: name,
            kind: kind,
            detailLabel: record["detailLabel"] as? String,
            provisioningState: provisioningState,
            isArchived: boolValue(from: record["isArchived"]),
            archivedAt: record["archivedAt"] as? Date,
            backupState: makeBackupState(from: record),
            createdAt: createdAt,
            lastOpenedAt: record["lastOpenedAt"] as? Date,
            modifiedAt: modifiedAt
        )
    }

    private func makeWallet(from record: CKRecord) -> WalletEntryRecord? {
        guard
            let idString = record["id"] as? String,
            let id = UUID(uuidString: idString),
            let groupIDString = record["groupID"] as? String,
            let groupID = UUID(uuidString: groupIDString),
            let chainRawValue = record["chain"] as? String,
            let chain = WalletChain(rawValue: chainRawValue)
        else {
            return nil
        }

        let networkRawValue = (record["network"] as? String) ?? WalletNetwork.mainnet.rawValue

        guard
            let network = WalletNetwork(rawValue: networkRawValue),
            let name = record["name"] as? String,
            let provenanceRawValue = record["provenanceKind"] as? String,
            let provenanceKind = WalletProvenanceKind(rawValue: provenanceRawValue),
            let provisioningRawValue = record["provisioningState"] as? String,
            let provisioningState = ProvisioningState(rawValue: provisioningRawValue),
            let createdAt = record["createdAt"] as? Date,
            let modifiedAt = record["modifiedAt"] as? Date
        else {
            return nil
        }

        return WalletEntryRecord(
            id: id,
            groupID: groupID,
            chain: chain,
            network: network,
            name: name,
            provenanceKind: provenanceKind,
            supportsSigning: boolValue(from: record["supportsSigning"]),
            requiresHardwareSigner: boolValue(from: record["requiresHardwareSigner"]),
            isWatchOnly: boolValue(from: record["isWatchOnly"]),
            provisioningState: provisioningState,
            importedSecretID: (record["importedSecretID"] as? String).flatMap(UUID.init(uuidString:)),
            accountIndex: record["accountIndex"] as? Int,
            derivationTemplate: (record["derivationTemplate"] as? String).flatMap(WalletDerivationTemplate.init(rawValue:)),
            primaryReceiveAddress: record["primaryReceiveAddress"] as? String,
            secondaryDerivationTemplate: (record["secondaryDerivationTemplate"] as? String).flatMap(WalletDerivationTemplate.init(rawValue:)),
            secondaryReceiveAddress: record["secondaryReceiveAddress"] as? String,
            hardwarePublicAccount: makeHardwarePublicAccount(from: record),
            isArchived: boolValue(from: record["isArchived"]),
            archivedAt: record["archivedAt"] as? Date,
            createdAt: createdAt,
            lastOpenedAt: record["lastOpenedAt"] as? Date,
            modifiedAt: modifiedAt
        )
    }

    private func isCloudAccessAvailable(forceRefresh: Bool = false) async -> Bool {
        let now = Date()
        if
            forceRefresh == false,
            let cachedAvailability,
            let availabilityCheckedAt,
            now.timeIntervalSince(availabilityCheckedAt) < Constants.availabilityCacheTTL
        {
            return cachedAvailability == .available
        }

        let availability = await refreshCloudAvailability()
        cachedAvailability = availability
        availabilityCheckedAt = now
        return availability == .available
    }

    private func refreshCloudAvailability() async -> Availability {
        guard FileManager.default.ubiquityIdentityToken != nil else {
            return .unavailable
        }

        do {
            let status = try await fetchAccountStatus()
            return status == .available ? .available : .unavailable
        } catch {
            return .unavailable
        }
    }

    private func fetchAccountStatus() async throws -> CKAccountStatus {
        try await withCheckedThrowingContinuation { continuation in
            container.accountStatus { status, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: status)
                }
            }
        }
    }

    private func swallowIfUnavailable(_ error: any Error) async -> Bool {
        guard let ckError = error as? CKError else {
            return false
        }

        switch ckError.code {
        case .notAuthenticated, .permissionFailure, .networkUnavailable, .networkFailure, .serviceUnavailable:
            cachedAvailability = .unavailable
            availabilityCheckedAt = .now
            return true
        default:
            return false
        }
    }

    private func boolValue(from rawValue: Any?) -> Bool {
        switch rawValue {
        case let value as Int:
            return value != 0
        case let value as Bool:
            return value
        case let value as NSNumber:
            return value.boolValue
        default:
            return false
        }
    }

    private func makeBackupState(from record: CKRecord) -> GroupBackupState? {
        guard
            let rawStatus = record["backupStatus"] as? String,
            let status = GroupBackupStatus(rawValue: rawStatus)
        else {
            return nil
        }

        return GroupBackupState(
            status: status,
            message: record["backupMessage"] as? String,
            recoveryHint: record["backupRecoveryHint"] as? String,
            lastAttemptedAt: record["backupLastAttemptedAt"] as? Date,
            lastSuccessfulAt: record["backupLastSuccessfulAt"] as? Date
        )
    }

    private func makeSelection(from record: CKRecord) -> WalletSelectionRecord? {
        guard let modifiedAt = record["modifiedAt"] as? Date else {
            return nil
        }

        let selectedWalletID = (record["selectedWalletID"] as? String).flatMap(UUID.init(uuidString:))
        return WalletSelectionRecord(selectedWalletID: selectedWalletID, modifiedAt: modifiedAt)
    }

    private func makeHardwarePublicAccount(from record: CKRecord) -> HardwarePublicAccountMetadata? {
        guard
            let rawImportKind = record["hardwareImportKind"] as? String,
            let importKind = HardwarePublicAccountImportKind(rawValue: rawImportKind),
            let normalizedPayload = record["hardwareNormalizedPayload"] as? String,
            let accountXpub = record["hardwareAccountXpub"] as? String
        else {
            return nil
        }

        return HardwarePublicAccountMetadata(
            importKind: importKind,
            normalizedPayload: normalizedPayload,
            accountXpub: accountXpub,
            accountFingerprint: record["hardwareAccountFingerprint"] as? String,
            accountIndex: record["hardwareAccountIndex"] as? Int,
            receiveDescriptor: record["hardwareReceiveDescriptor"] as? String,
            changeDescriptor: record["hardwareChangeDescriptor"] as? String
        )
    }
}
