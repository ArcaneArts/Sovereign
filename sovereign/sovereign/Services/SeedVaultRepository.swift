//
//  SeedVaultRepository.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CloudKit
import CryptoKit
import Foundation
import LocalAuthentication
import Security

struct InternalSeedVaultPayload: Codable, Hashable, Sendable {
    let groupID: UUID
    let mnemonicPhrase: String
    let createdAt: Date

    nonisolated init(groupID: UUID, mnemonicPhrase: String, createdAt: Date) {
        self.groupID = groupID
        self.mnemonicPhrase = mnemonicPhrase
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case groupID
        case mnemonicPhrase
        case createdAt
    }

    nonisolated init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        groupID = try container.decode(UUID.self, forKey: .groupID)
        mnemonicPhrase = try container.decode(String.self, forKey: .mnemonicPhrase)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(groupID, forKey: .groupID)
        try container.encode(mnemonicPhrase, forKey: .mnemonicPhrase)
        try container.encode(createdAt, forKey: .createdAt)
    }
}

struct EncryptedSeedVaultEnvelope: Codable, Hashable, Sendable {
    let groupID: UUID
    let ciphertext: Data
    let nonce: Data
    let tag: Data
    let modifiedAt: Date
}

protocol SeedVaultBackingUp: Sendable {
    func fetchEnvelope(groupID: UUID) async throws -> EncryptedSeedVaultEnvelope?
    func saveEnvelope(_ envelope: EncryptedSeedVaultEnvelope) async throws
    func deleteEnvelope(groupID: UUID) async throws
}

protocol VaultKeyStoring: Sendable {
    nonisolated func loadOrCreateMasterKey() throws -> Data
}

protocol DeviceAuthenticating: Sendable {
    func authenticate(reason: String) async -> Bool
}

struct NoOpSeedVaultBackup: SeedVaultBackingUp {
    func fetchEnvelope(groupID: UUID) async throws -> EncryptedSeedVaultEnvelope? { nil }
    func saveEnvelope(_ envelope: EncryptedSeedVaultEnvelope) async throws {}
    func deleteEnvelope(groupID: UUID) async throws {}
}

struct ImmediateDeviceAuthenticator: DeviceAuthenticating {
    func authenticate(reason: String) async -> Bool { true }
}

struct LocalDeviceAuthenticator: DeviceAuthenticating {
    func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return false
        }

        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

struct InMemoryVaultKeyStore: VaultKeyStoring {
    private let masterKey: Data

    nonisolated init(masterKey: Data = Data((0..<32).map { _ in UInt8.random(in: 0...255) })) {
        self.masterKey = masterKey
    }

    nonisolated func loadOrCreateMasterKey() throws -> Data {
        masterKey
    }
}

struct KeychainVaultKeyStore: VaultKeyStoring {

    nonisolated func loadOrCreateMasterKey() throws -> Data {
        if let existing = try loadQuery(synchronizable: true) {
            return existing
        }

        let newKey = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        do {
            try save(data: newKey, synchronizable: true)
        } catch {
            try save(data: newKey, synchronizable: false)
        }
        return newKey
    }

    private nonisolated func loadQuery(synchronizable: Bool) throws -> Data? {
        var query = baseQuery(synchronizable: synchronizable)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            return result as? Data
        case errSecItemNotFound:
            return nil
        default:
            throw VaultStorageError.keychainFailure(status)
        }
    }

    private nonisolated func save(data: Data, synchronizable: Bool) throws {
        var query = baseQuery(synchronizable: synchronizable)
        let updateStatus = SecItemUpdate(
            query as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )

        switch updateStatus {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw VaultStorageError.keychainFailure(addStatus)
            }
        default:
            throw VaultStorageError.keychainFailure(updateStatus)
        }
    }

    private nonisolated func baseQuery(synchronizable: Bool) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "art.arcane.sovereign.seed-vault",
            kSecAttrAccount as String: "master-wrapping-key",
            kSecAttrSynchronizable as String: synchronizable ? kCFBooleanTrue as Any : kCFBooleanFalse as Any,
        ]
    }
}

actor LocalSeedVaultStore {
    private let fileManager: FileManager
    private let fileURL: URL

    init(fileManager: FileManager = .default, fileURL: URL = LocalSeedVaultStore.defaultFileURL()) {
        self.fileManager = fileManager
        self.fileURL = fileURL
    }

    func loadAll(resetIfRequested: Bool) async -> [EncryptedSeedVaultEnvelope] {
        if resetIfRequested {
            try? fileManager.removeItem(at: fileURL)
            return []
        }

        guard fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }

        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode([EncryptedSeedVaultEnvelope].self, from: data)
        } catch {
            return []
        }
    }

    func loadEnvelope(groupID: UUID) async -> EncryptedSeedVaultEnvelope? {
        await loadAll(resetIfRequested: false).first(where: { $0.groupID == groupID })
    }

    func saveEnvelope(_ envelope: EncryptedSeedVaultEnvelope) async throws {
        var envelopes = await loadAll(resetIfRequested: false)
        if let index = envelopes.firstIndex(where: { $0.groupID == envelope.groupID }) {
            envelopes[index] = envelope
        } else {
            envelopes.append(envelope)
        }
        try await saveAll(envelopes)
    }

    func deleteEnvelope(groupID: UUID) async throws {
        let envelopes = await loadAll(resetIfRequested: false)
            .filter { $0.groupID != groupID }
        try await saveAll(envelopes)
    }

    private func saveAll(_ envelopes: [EncryptedSeedVaultEnvelope]) async throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(envelopes.sorted { $0.groupID.uuidString < $1.groupID.uuidString })
        try data.write(to: fileURL, options: .atomic)
    }

    static func defaultFileURL() -> URL {
        let supportURL = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )

        return (supportURL ?? URL(fileURLWithPath: NSTemporaryDirectory()))
            .appendingPathComponent("Sovereign", isDirectory: true)
            .appendingPathComponent("seed-vaults.json")
    }
}

actor CloudKitEncryptedVaultBackup: SeedVaultBackingUp {
    enum Constants {
        static let containerIdentifier = "iCloud.art.arcane.sovereign"
        static let recordType = "SeedVaultEnvelope"
    }

    private let database: CKDatabase

    init(containerIdentifier: String = Constants.containerIdentifier) {
        self.database = CKContainer(identifier: containerIdentifier).privateCloudDatabase
    }

    func fetchEnvelope(groupID: UUID) async throws -> EncryptedSeedVaultEnvelope? {
        let recordID = recordID(for: groupID)
        do {
            let record = try await database.record(for: recordID)
            return makeEnvelope(from: record)
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    func saveEnvelope(_ envelope: EncryptedSeedVaultEnvelope) async throws {
        let record = CKRecord(recordType: Constants.recordType, recordID: recordID(for: envelope.groupID))
        record["groupID"] = envelope.groupID.uuidString as CKRecordValue
        record["ciphertext"] = envelope.ciphertext as CKRecordValue
        record["nonce"] = envelope.nonce as CKRecordValue
        record["tag"] = envelope.tag as CKRecordValue
        record["modifiedAt"] = envelope.modifiedAt as NSDate
        _ = try await database.save(record)
    }

    func deleteEnvelope(groupID: UUID) async throws {
        do {
            _ = try await database.deleteRecord(withID: recordID(for: groupID))
        } catch let error as CKError where error.code == .unknownItem {
            return
        }
    }

    private func recordID(for groupID: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: "seedVault.\(groupID.uuidString)")
    }

    private func makeEnvelope(from record: CKRecord) -> EncryptedSeedVaultEnvelope? {
        guard
            let groupIDString = record["groupID"] as? String,
            let groupID = UUID(uuidString: groupIDString),
            let ciphertext = record["ciphertext"] as? Data,
            let nonce = record["nonce"] as? Data,
            let tag = record["tag"] as? Data,
            let modifiedAt = record["modifiedAt"] as? Date
        else {
            return nil
        }

        return EncryptedSeedVaultEnvelope(
            groupID: groupID,
            ciphertext: ciphertext,
            nonce: nonce,
            tag: tag,
            modifiedAt: modifiedAt
        )
    }
}

enum VaultStorageError: Error {
    case keychainFailure(OSStatus)
    case invalidEnvelope
    case invalidPayload
}

actor SeedVaultRepository {
    private let localStore: LocalSeedVaultStore
    private let keyStore: any VaultKeyStoring
    private let backup: any SeedVaultBackingUp

    init(
        localStore: LocalSeedVaultStore,
        keyStore: any VaultKeyStoring,
        backup: any SeedVaultBackingUp
    ) {
        self.localStore = localStore
        self.keyStore = keyStore
        self.backup = backup
    }

    @MainActor
    static func live(cloudSyncEnabled: Bool) -> SeedVaultRepository {
        SeedVaultRepository(
            localStore: LocalSeedVaultStore(),
            keyStore: KeychainVaultKeyStore(),
            backup: cloudSyncEnabled ? CloudKitEncryptedVaultBackup() : NoOpSeedVaultBackup()
        )
    }

    func start(resetIfRequested: Bool) async {
        _ = await localStore.loadAll(resetIfRequested: resetIfRequested)
    }

    func storeMnemonic(_ mnemonicPhrase: String, for groupID: UUID) async throws -> GroupBackupState {
        let now = Date()
        let envelope = try encryptVaultPayload(
            InternalSeedVaultPayload(
                groupID: groupID,
                mnemonicPhrase: mnemonicPhrase,
                createdAt: .now
            )
        )
        try await localStore.saveEnvelope(envelope)
        do {
            try await backup.saveEnvelope(envelope)
            return GroupBackupState(status: .backedUp, lastAttemptedAt: now, lastSuccessfulAt: now)
        } catch {
            return GroupBackupState(
                status: .backupFailed,
                message: "Encrypted seed backup could not be uploaded to iCloud.",
                recoveryHint: "Try again when iCloud is available.",
                lastAttemptedAt: now
            )
        }
    }

    func loadMnemonic(for groupID: UUID) async throws -> String? {
        if let local = await localStore.loadEnvelope(groupID: groupID) {
            return try decryptPhrase(from: local)
        }

        guard let remote = try? await backup.fetchEnvelope(groupID: groupID) else {
            return nil
        }

        try await localStore.saveEnvelope(remote)
        return try decryptPhrase(from: remote)
    }

    func revealMnemonic(
        for groupID: UUID,
        authenticator: any DeviceAuthenticating
    ) async throws -> String? {
        guard await authenticator.authenticate(reason: "Authenticate to reveal the recovery phrase.") else {
            return nil
        }

        return try await loadMnemonic(for: groupID)
    }

    func retryBackup(for groupID: UUID) async -> GroupBackupState {
        let now = Date()
        guard let envelope = await localStore.loadEnvelope(groupID: groupID) else {
            return GroupBackupState(
                status: .backupFailed,
                message: "No local recovery phrase was available to back up.",
                recoveryHint: "Restore the group first, then retry backup.",
                lastAttemptedAt: now
            )
        }

        do {
            try await backup.saveEnvelope(envelope)
            return GroupBackupState(status: .backedUp, lastAttemptedAt: now, lastSuccessfulAt: now)
        } catch {
            return GroupBackupState(
                status: .backupFailed,
                message: "Encrypted seed backup could not be uploaded to iCloud.",
                recoveryHint: "Check iCloud availability and retry.",
                lastAttemptedAt: now
            )
        }
    }

    func restoreFromBackup(for groupID: UUID) async -> GroupBackupState {
        let now = Date()

        do {
            guard let remote = try await backup.fetchEnvelope(groupID: groupID) else {
                return GroupBackupState(
                    status: .pendingBackup,
                    message: "No iCloud backup was found for this group.",
                    recoveryHint: "Back up this group from a signed-in device.",
                    lastAttemptedAt: now
                )
            }

            try await localStore.saveEnvelope(remote)
            _ = try decryptPhrase(from: remote)
            return GroupBackupState(
                status: .backedUp,
                message: "Recovered from iCloud backup.",
                lastAttemptedAt: now,
                lastSuccessfulAt: remote.modifiedAt
            )
        } catch {
            return GroupBackupState(
                status: .backupFailed,
                message: "Recovery phrase restore failed.",
                recoveryHint: "Try again when iCloud is available.",
                lastAttemptedAt: now
            )
        }
    }

    func deleteVault(for groupID: UUID) async throws {
        try await backup.deleteEnvelope(groupID: groupID)
        try await localStore.deleteEnvelope(groupID: groupID)
    }

    private func encryptVaultPayload(_ payload: InternalSeedVaultPayload) throws -> EncryptedSeedVaultEnvelope {
        let encoder = JSONEncoder()
        let plaintext = try encoder.encode(payload)
        let masterKey = SymmetricKey(data: try keyStore.loadOrCreateMasterKey())
        let sealedBox = try AES.GCM.seal(plaintext, using: masterKey)

        return EncryptedSeedVaultEnvelope(
            groupID: payload.groupID,
            ciphertext: sealedBox.ciphertext,
            nonce: Data(sealedBox.nonce),
            tag: sealedBox.tag,
            modifiedAt: .now
        )
    }

    private func decryptPhrase(from envelope: EncryptedSeedVaultEnvelope) throws -> String {
        let masterKey = SymmetricKey(data: try keyStore.loadOrCreateMasterKey())
        guard
            let nonce = try? AES.GCM.Nonce(data: envelope.nonce),
            let sealedBox = try? AES.GCM.SealedBox(
                nonce: nonce,
                ciphertext: envelope.ciphertext,
                tag: envelope.tag
            ),
            let plaintext = try? AES.GCM.open(sealedBox, using: masterKey)
        else {
            throw VaultStorageError.invalidEnvelope
        }

        let payload = try JSONDecoder().decode(InternalSeedVaultPayload.self, from: plaintext)
        return payload.mnemonicPhrase
    }
}
