//
//  ImportedSecretRepository.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CloudKit
import CryptoKit
import Foundation

struct ImportedSecretRecord: Codable, Hashable, Sendable {
    let id: UUID
    let chain: WalletChain
    let network: WalletNetwork
    let normalizedSecret: String
    let fingerprint: String
    let createdAt: Date
    let modifiedAt: Date

    nonisolated init(
        id: UUID,
        chain: WalletChain,
        network: WalletNetwork,
        normalizedSecret: String,
        fingerprint: String,
        createdAt: Date,
        modifiedAt: Date
    ) {
        self.id = id
        self.chain = chain
        self.network = network
        self.normalizedSecret = normalizedSecret
        self.fingerprint = fingerprint
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

struct EncryptedImportedSecretEnvelope: Codable, Hashable, Sendable {
    let secretID: UUID
    let ciphertext: Data
    let nonce: Data
    let tag: Data
    let modifiedAt: Date
}

protocol ImportedSecretBackingUp: Sendable {
    func fetchEnvelope(secretID: UUID) async throws -> EncryptedImportedSecretEnvelope?
    func saveEnvelope(_ envelope: EncryptedImportedSecretEnvelope) async throws
    func deleteEnvelope(secretID: UUID) async throws
}

struct NoOpImportedSecretBackup: ImportedSecretBackingUp {
    func fetchEnvelope(secretID: UUID) async throws -> EncryptedImportedSecretEnvelope? { nil }
    func saveEnvelope(_ envelope: EncryptedImportedSecretEnvelope) async throws {}
    func deleteEnvelope(secretID: UUID) async throws {}
}

actor LocalImportedSecretStore {
    private let fileManager: FileManager
    private let fileURL: URL

    init(fileManager: FileManager = .default, fileURL: URL = LocalImportedSecretStore.defaultFileURL()) {
        self.fileManager = fileManager
        self.fileURL = fileURL
    }

    func loadAll(resetIfRequested: Bool) async -> [EncryptedImportedSecretEnvelope] {
        if resetIfRequested {
            try? fileManager.removeItem(at: fileURL)
            return []
        }

        guard fileManager.fileExists(atPath: fileURL.path) else {
            return []
        }

        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode([EncryptedImportedSecretEnvelope].self, from: data)
        } catch {
            return []
        }
    }

    func loadEnvelope(secretID: UUID) async -> EncryptedImportedSecretEnvelope? {
        await loadAll(resetIfRequested: false).first(where: { $0.secretID == secretID })
    }

    func saveEnvelope(_ envelope: EncryptedImportedSecretEnvelope) async throws {
        var envelopes = await loadAll(resetIfRequested: false)
        if let index = envelopes.firstIndex(where: { $0.secretID == envelope.secretID }) {
            envelopes[index] = envelope
        } else {
            envelopes.append(envelope)
        }
        try await saveAll(envelopes)
    }

    func deleteEnvelope(secretID: UUID) async throws {
        let envelopes = await loadAll(resetIfRequested: false)
            .filter { $0.secretID != secretID }
        try await saveAll(envelopes)
    }

    private func saveAll(_ envelopes: [EncryptedImportedSecretEnvelope]) async throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(envelopes.sorted { $0.secretID.uuidString < $1.secretID.uuidString })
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
            .appendingPathComponent("imported-secrets.json")
    }
}

actor CloudKitEncryptedImportedSecretBackup: ImportedSecretBackingUp {
    enum Constants {
        static let containerIdentifier = "iCloud.art.arcane.sovereign"
        static let recordType = "ImportedSecretEnvelope"
    }

    private let database: CKDatabase

    init(containerIdentifier: String = Constants.containerIdentifier) {
        self.database = CKContainer(identifier: containerIdentifier).privateCloudDatabase
    }

    func fetchEnvelope(secretID: UUID) async throws -> EncryptedImportedSecretEnvelope? {
        let recordID = recordID(for: secretID)
        do {
            let record = try await database.record(for: recordID)
            return makeEnvelope(from: record)
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    func saveEnvelope(_ envelope: EncryptedImportedSecretEnvelope) async throws {
        let record = CKRecord(recordType: Constants.recordType, recordID: recordID(for: envelope.secretID))
        record["secretID"] = envelope.secretID.uuidString as CKRecordValue
        record["ciphertext"] = envelope.ciphertext as CKRecordValue
        record["nonce"] = envelope.nonce as CKRecordValue
        record["tag"] = envelope.tag as CKRecordValue
        record["modifiedAt"] = envelope.modifiedAt as NSDate
        _ = try await database.save(record)
    }

    func deleteEnvelope(secretID: UUID) async throws {
        do {
            _ = try await database.deleteRecord(withID: recordID(for: secretID))
        } catch let error as CKError where error.code == .unknownItem {
            return
        }
    }

    private func recordID(for secretID: UUID) -> CKRecord.ID {
        CKRecord.ID(recordName: "importedSecret.\(secretID.uuidString)")
    }

    private func makeEnvelope(from record: CKRecord) -> EncryptedImportedSecretEnvelope? {
        guard
            let secretIDString = record["secretID"] as? String,
            let secretID = UUID(uuidString: secretIDString),
            let ciphertext = record["ciphertext"] as? Data,
            let nonce = record["nonce"] as? Data,
            let tag = record["tag"] as? Data,
            let modifiedAt = record["modifiedAt"] as? Date
        else {
            return nil
        }

        return EncryptedImportedSecretEnvelope(
            secretID: secretID,
            ciphertext: ciphertext,
            nonce: nonce,
            tag: tag,
            modifiedAt: modifiedAt
        )
    }
}

actor ImportedSecretRepository {
    private let localStore: LocalImportedSecretStore
    private let keyStore: any VaultKeyStoring
    private let backup: any ImportedSecretBackingUp

    init(
        localStore: LocalImportedSecretStore,
        keyStore: any VaultKeyStoring,
        backup: any ImportedSecretBackingUp
    ) {
        self.localStore = localStore
        self.keyStore = keyStore
        self.backup = backup
    }

    @MainActor
    static func live(cloudSyncEnabled: Bool) -> ImportedSecretRepository {
        ImportedSecretRepository(
            localStore: LocalImportedSecretStore(),
            keyStore: KeychainVaultKeyStore(),
            backup: cloudSyncEnabled ? CloudKitEncryptedImportedSecretBackup() : NoOpImportedSecretBackup()
        )
    }

    func start(resetIfRequested: Bool) async {
        _ = await localStore.loadAll(resetIfRequested: resetIfRequested)
    }

    func storeSecret(_ record: ImportedSecretRecord) async throws -> GroupBackupState {
        let now = Date()
        let envelope = try encryptPayload(record)
        try await localStore.saveEnvelope(envelope)
        do {
            try await backup.saveEnvelope(envelope)
            return GroupBackupState(status: .backedUp, lastAttemptedAt: now, lastSuccessfulAt: now)
        } catch {
            return GroupBackupState(
                status: .backupFailed,
                message: "Encrypted imported-key backup could not be uploaded to iCloud.",
                recoveryHint: "Try again when iCloud is available.",
                lastAttemptedAt: now
            )
        }
    }

    func loadRecord(for secretID: UUID) async throws -> ImportedSecretRecord? {
        if let local = await localStore.loadEnvelope(secretID: secretID) {
            return try decryptRecord(from: local)
        }

        guard let remote = try? await backup.fetchEnvelope(secretID: secretID) else {
            return nil
        }

        try await localStore.saveEnvelope(remote)
        return try decryptRecord(from: remote)
    }

    func revealSecret(
        for secretID: UUID,
        authenticator: any DeviceAuthenticating
    ) async throws -> ImportedSecretRecord? {
        guard await authenticator.authenticate(reason: "Authenticate to reveal the imported key.") else {
            return nil
        }

        return try await loadRecord(for: secretID)
    }

    func retryBackup(for secretID: UUID) async -> GroupBackupState {
        let now = Date()
        guard let envelope = await localStore.loadEnvelope(secretID: secretID) else {
            return GroupBackupState(
                status: .backupFailed,
                message: "No local imported key was available to back up.",
                recoveryHint: "Restore the wallet first, then retry backup.",
                lastAttemptedAt: now
            )
        }

        do {
            try await backup.saveEnvelope(envelope)
            return GroupBackupState(status: .backedUp, lastAttemptedAt: now, lastSuccessfulAt: now)
        } catch {
            return GroupBackupState(
                status: .backupFailed,
                message: "Encrypted imported-key backup could not be uploaded to iCloud.",
                recoveryHint: "Check iCloud availability and retry.",
                lastAttemptedAt: now
            )
        }
    }

    func restoreFromBackup(for secretID: UUID) async -> GroupBackupState {
        let now = Date()

        do {
            guard let remote = try await backup.fetchEnvelope(secretID: secretID) else {
                return GroupBackupState(
                    status: .pendingBackup,
                    message: "No iCloud backup was found for this imported key.",
                    recoveryHint: "Back up this group from a signed-in device.",
                    lastAttemptedAt: now
                )
            }

            try await localStore.saveEnvelope(remote)
            _ = try decryptRecord(from: remote)
            return GroupBackupState(
                status: .backedUp,
                message: "Recovered from iCloud backup.",
                lastAttemptedAt: now,
                lastSuccessfulAt: remote.modifiedAt
            )
        } catch {
            return GroupBackupState(
                status: .backupFailed,
                message: "Imported key restore failed.",
                recoveryHint: "Try again when iCloud is available.",
                lastAttemptedAt: now
            )
        }
    }

    func deleteSecret(for secretID: UUID) async throws {
        try await backup.deleteEnvelope(secretID: secretID)
        try await localStore.deleteEnvelope(secretID: secretID)
    }

    private func encryptPayload(_ payload: ImportedSecretRecord) throws -> EncryptedImportedSecretEnvelope {
        let plaintext = try JSONEncoder().encode(payload)
        let masterKey = SymmetricKey(data: try keyStore.loadOrCreateMasterKey())
        let sealedBox = try AES.GCM.seal(plaintext, using: masterKey)

        return EncryptedImportedSecretEnvelope(
            secretID: payload.id,
            ciphertext: sealedBox.ciphertext,
            nonce: Data(sealedBox.nonce),
            tag: sealedBox.tag,
            modifiedAt: payload.modifiedAt
        )
    }

    private func decryptRecord(from envelope: EncryptedImportedSecretEnvelope) throws -> ImportedSecretRecord {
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

        return try JSONDecoder().decode(ImportedSecretRecord.self, from: plaintext)
    }
}
