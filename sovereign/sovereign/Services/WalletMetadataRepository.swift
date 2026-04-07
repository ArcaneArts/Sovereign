//
//  WalletMetadataRepository.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

actor WalletMetadataRepository {
    private let localStore: LocalMetadataStore
    private let metadataSync: any WalletMetadataSyncing

    init(
        localStore: LocalMetadataStore,
        metadataSync: any WalletMetadataSyncing
    ) {
        self.localStore = localStore
        self.metadataSync = metadataSync
    }

    func loadLocalState(resetIfRequested: Bool) async -> LocalAppSnapshot {
        await localStore.load(resetIfRequested: resetIfRequested)
    }

    func saveLocalState(_ snapshot: LocalAppSnapshot) async {
        do {
            try await localStore.save(snapshot)
        } catch {
            print("Failed to save local wallet state: \(error.localizedDescription)")
        }
    }

    func pushMetadata(_ metadata: WalletMetadataSnapshot) async {
        do {
            try await metadataSync.push(snapshot: metadata)
        } catch {
            print("Cloud metadata push failed: \(error.localizedDescription)")
        }
    }

    func synchronize(localState: LocalAppSnapshot) async -> WalletMetadataSnapshot {
        do {
            let remote = try await metadataSync.fetchSnapshot()
            let merged = localState.metadata.merged(with: remote)
            try await localStore.save(LocalAppSnapshot(metadata: merged, runtimeStates: localState.runtimeStates))
            try await metadataSync.push(snapshot: merged)
            return merged
        } catch {
            print("Cloud metadata sync failed: \(error.localizedDescription)")
            return localState.metadata
        }
    }
}
