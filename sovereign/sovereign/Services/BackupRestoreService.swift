//
//  BackupRestoreService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CloudKit
import Foundation

struct BackupRestoreRefreshResult: Sendable {
    let cloudAvailability: CloudBackupAvailabilityState
    let groupStates: [UUID: GroupBackupState]
}

actor BackupRestoreService {
    private let seedVaultRepository: SeedVaultRepository
    private let importedSecretRepository: ImportedSecretRepository
    private let cloudSyncEnabled: Bool
    private let container: CKContainer
    private let availabilityProvider: (@Sendable () async -> CloudBackupAvailabilityState)?

    init(
        seedVaultRepository: SeedVaultRepository,
        importedSecretRepository: ImportedSecretRepository,
        cloudSyncEnabled: Bool,
        containerIdentifier: String = CloudKitEncryptedVaultBackup.Constants.containerIdentifier,
        availabilityProvider: (@Sendable () async -> CloudBackupAvailabilityState)? = nil
    ) {
        self.seedVaultRepository = seedVaultRepository
        self.importedSecretRepository = importedSecretRepository
        self.cloudSyncEnabled = cloudSyncEnabled
        self.container = CKContainer(identifier: containerIdentifier)
        self.availabilityProvider = availabilityProvider
    }

    func cloudAvailability() async -> CloudBackupAvailabilityState {
        if let availabilityProvider {
            return await availabilityProvider()
        }

        guard cloudSyncEnabled else {
            return CloudBackupAvailabilityState(
                status: .unavailable,
                message: "iCloud backup is disabled for this build.",
                recoveryHint: "Enable CloudKit sync in app configuration to restore encrypted secrets."
            )
        }

        do {
            let accountStatus = try await container.accountStatus()
            switch accountStatus {
            case .available:
                return .available
            case .noAccount:
                return CloudBackupAvailabilityState(
                    status: .unavailable,
                    message: "Sign in to iCloud to enable encrypted wallet backup and restore.",
                    recoveryHint: "Open Settings and sign in to iCloud, then reopen Sovereign."
                )
            case .restricted:
                return CloudBackupAvailabilityState(
                    status: .unavailable,
                    message: "iCloud backup is restricted on this device.",
                    recoveryHint: "Check Screen Time, MDM, or iCloud restrictions and try again."
                )
            case .couldNotDetermine:
                return CloudBackupAvailabilityState(
                    status: .unavailable,
                    message: "iCloud backup availability could not be determined.",
                    recoveryHint: "Try again when your network and iCloud account are available."
                )
            case .temporarilyUnavailable:
                return CloudBackupAvailabilityState(
                    status: .unavailable,
                    message: "iCloud backup is temporarily unavailable.",
                    recoveryHint: "Retry when CloudKit becomes available."
                )
            @unknown default:
                return CloudBackupAvailabilityState(
                    status: .unavailable,
                    message: "iCloud backup is currently unavailable.",
                    recoveryHint: "Retry later."
                )
            }
        } catch {
            return CloudBackupAvailabilityState(
                status: .unavailable,
                message: "iCloud backup is currently unavailable.",
                recoveryHint: "Retry later."
            )
        }
    }

    func retryBackup(
        for group: CustodyGroupRecord,
        wallets: [WalletEntryRecord]
    ) async -> (availability: CloudBackupAvailabilityState, state: GroupBackupState) {
        let availability = await cloudAvailability()
        guard availability.status == .available else {
            return (availability, Self.cloudUnavailableState(from: group.backupState, availability: availability))
        }

        let state = await persistedRetryBackupState(for: group, wallets: wallets)
        return (availability, state)
    }

    func restoreAllSecretBackedGroups(
        groups: [CustodyGroupRecord],
        wallets: [WalletEntryRecord]
    ) async -> BackupRestoreRefreshResult {
        let availability = await cloudAvailability()
        guard availability.status == .available else {
            return BackupRestoreRefreshResult(
                cloudAvailability: availability,
                groupStates: groups.reduce(into: [:]) { partial, group in
                    partial[group.id] = Self.presentableState(
                        from: group.backupState,
                        kind: group.kind,
                        availability: availability,
                        isRestoring: false
                    )
                }
            )
        }

        var states: [UUID: GroupBackupState] = [:]
        for group in groups where group.kind != .hardware {
            states[group.id] = await persistedRestoreState(for: group, wallets: wallets)
        }

        return BackupRestoreRefreshResult(cloudAvailability: availability, groupStates: states)
    }

    nonisolated func presentableState(
        for group: CustodyGroupRecord,
        availability: CloudBackupAvailabilityState,
        isRestoring: Bool
    ) -> GroupBackupState {
        Self.presentableState(from: group.backupState, kind: group.kind, availability: availability, isRestoring: isRestoring)
    }

    private func persistedRetryBackupState(
        for group: CustodyGroupRecord,
        wallets: [WalletEntryRecord]
    ) async -> GroupBackupState {
        switch group.kind {
        case .internalSeed:
            return await seedVaultRepository.retryBackup(for: group.id)
        case .imported:
            let secretIDs = wallets
                .filter { $0.groupID == group.id }
                .compactMap(\.importedSecretID)
            guard secretIDs.isEmpty == false else {
                return GroupBackupState(
                    status: .pendingBackup,
                    message: "No imported secrets are stored in this group yet."
                )
            }
            var results: [GroupBackupState] = []
            for secretID in secretIDs {
                results.append(await importedSecretRepository.retryBackup(for: secretID))
            }
            return Self.aggregateImportedStates(results)
        case .hardware:
            return GroupBackupState(status: .notApplicable)
        }
    }

    private func persistedRestoreState(
        for group: CustodyGroupRecord,
        wallets: [WalletEntryRecord]
    ) async -> GroupBackupState {
        switch group.kind {
        case .internalSeed:
            return await seedVaultRepository.restoreFromBackup(for: group.id)
        case .imported:
            let secretIDs = wallets
                .filter { $0.groupID == group.id }
                .compactMap(\.importedSecretID)
            guard secretIDs.isEmpty == false else {
                return GroupBackupState(
                    status: .pendingBackup,
                    message: "No imported secrets are stored in this group yet."
                )
            }
            var results: [GroupBackupState] = []
            for secretID in secretIDs {
                results.append(await importedSecretRepository.restoreFromBackup(for: secretID))
            }
            return Self.aggregateImportedStates(results)
        case .hardware:
            return GroupBackupState(status: .notApplicable)
        }
    }

    private static func aggregateImportedStates(_ states: [GroupBackupState]) -> GroupBackupState {
        let filtered = states.filter { $0.status != .notApplicable }
        guard filtered.isEmpty == false else {
            return GroupBackupState(status: .pendingBackup)
        }

        let lastAttemptedAt = filtered.compactMap(\.lastAttemptedAt).max()
        let lastSuccessfulAt = filtered.compactMap(\.lastSuccessfulAt).max()

        if filtered.contains(where: { $0.status == .backupFailed }) {
            return GroupBackupState(
                status: .backupFailed,
                message: "One or more imported keys failed to back up.",
                recoveryHint: "Retry backup when iCloud is available.",
                lastAttemptedAt: lastAttemptedAt,
                lastSuccessfulAt: lastSuccessfulAt
            )
        }

        if filtered.contains(where: { $0.status == .pendingBackup }) {
            return GroupBackupState(
                status: .pendingBackup,
                message: "Some imported keys still need an iCloud backup.",
                lastAttemptedAt: lastAttemptedAt,
                lastSuccessfulAt: lastSuccessfulAt
            )
        }

        return GroupBackupState(
            status: .backedUp,
            lastAttemptedAt: lastAttemptedAt,
            lastSuccessfulAt: lastSuccessfulAt
        )
    }

    private static func cloudUnavailableState(
        from baseState: GroupBackupState,
        availability: CloudBackupAvailabilityState
    ) -> GroupBackupState {
        GroupBackupState(
            status: .cloudUnavailable,
            message: availability.message,
            recoveryHint: availability.recoveryHint,
            lastAttemptedAt: baseState.lastAttemptedAt,
            lastSuccessfulAt: baseState.lastSuccessfulAt
        )
    }

    private static func presentableState(
        from baseState: GroupBackupState,
        kind: CustodyGroupKind,
        availability: CloudBackupAvailabilityState,
        isRestoring: Bool
    ) -> GroupBackupState {
        if kind == .hardware {
            return GroupBackupState(status: .notApplicable)
        }

        if isRestoring {
            return GroupBackupState(
                status: .restoring,
                message: "Encrypted wallet secrets are being restored from iCloud.",
                lastAttemptedAt: baseState.lastAttemptedAt,
                lastSuccessfulAt: baseState.lastSuccessfulAt
            )
        }

        guard availability.status == .available else {
            return cloudUnavailableState(from: baseState, availability: availability)
        }

        return baseState
    }
}
