//
//  WalletShellScreens.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct EmptyWalletStateView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Spacer(minLength: 120)

                Text("No wallet selected")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(WalletTheme.primaryText)
                    .accessibilityIdentifier("empty-wallet-title")

                Text("Create or import your first wallet group to start syncing a real wallet.")
                    .font(.title3)
                    .foregroundStyle(WalletTheme.secondaryText)

                Spacer(minLength: 120)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .walletScrollContentLayout()
    }
}

struct SelectedWalletView: View {
    @Bindable var store: WalletSelectionStore
    let wallet: WalletEntryRecord
    let group: CustodyGroupRecord
    let runtimeState: WalletRuntimeStateRecord?
    let walletValueSeries: WalletValueSeries?
    let isSyncing: Bool
    let secretRevealAction: SecretRevealAction?
    let onShowQRCode: (String) -> Void
    @State private var renameTarget: WalletDetailRenameTarget?
    @State private var renameDraft = ""
    @State private var destructiveAction: WalletDetailDestructiveAction?
    @State private var managementErrorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                WalletHeroCard(
                    store: store,
                    wallet: wallet,
                    group: group,
                    runtimeState: runtimeState,
                    isSyncing: isSyncing
                )

                if let walletValueSeries {
                    WalletValueChartCard(store: store, series: walletValueSeries)
                }

                if wallet.isLiveProvisioned && group.kind != .hardware {
                    WalletAccessCard(
                        store: store,
                        runtimeState: runtimeState,
                        onShowQRCode: onShowQRCode
                    )
                }

                WalletActivityCard(store: store, wallet: wallet, runtimeState: runtimeState)

                if let secretRevealAction {
                    Button(action: secretRevealAction.handler) {
                        Label(secretRevealAction.label, systemImage: "eye.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("reveal-recovery-phrase")
                }
            }
        }
        .walletScrollContentLayout()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Rename Wallet") {
                        renameTarget = WalletDetailRenameTarget(kind: .wallet, entityID: wallet.id, currentName: wallet.name)
                        renameDraft = wallet.name
                    }

                    Button("Archive Wallet", role: .destructive) {
                        destructiveAction = .archiveWallet(wallet)
                    }

                    if let secretRevealAction {
                        Button(secretRevealAction.label) {
                            secretRevealAction.handler()
                        }
                    }

                    Menu("Group") {
                        Button("Rename Group") {
                            renameTarget = WalletDetailRenameTarget(kind: .group, entityID: group.id, currentName: group.name)
                            renameDraft = group.name
                        }

                        if group.kind != .hardware {
                            Label("Backup: \(store.backupStatusLabel(for: group))", systemImage: "icloud")
                                .disabled(true)

                            if store.shouldOfferBackupRetry(for: group) {
                                Button("Retry Backup") {
                                    Task {
                                        await store.retryBackup(for: group.id)
                                    }
                                }
                            }

                            Button("Open Backup & Restore") {
                                store.presentBackupRestore()
                            }
                        }

                        if group.isArchived {
                            Button("Restore Group") {
                                Task {
                                    await store.restoreGroup(group.id)
                                }
                            }

                            Button("Delete Group", role: .destructive) {
                                destructiveAction = .deleteGroup(group)
                            }
                        } else {
                            Button("Archive Group", role: .destructive) {
                                destructiveAction = .archiveGroup(group)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                }
                .buttonStyle(.plain)
            }
        }
        .alert(renameTarget?.title ?? "Rename", isPresented: renameBinding) {
            TextField("Name", text: $renameDraft)
            Button("Cancel", role: .cancel) {
                renameTarget = nil
                renameDraft = ""
            }
            Button("Save") {
                applyRename()
            }
            .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text(renameTarget?.message ?? "")
        }
        .confirmationDialog(
            destructiveAction?.title ?? "",
            isPresented: destructiveBinding,
            titleVisibility: .visible
        ) {
            if let destructiveAction {
                Button(destructiveAction.buttonTitle, role: .destructive) {
                    performDestructiveAction(destructiveAction)
                }
                Button("Cancel", role: .cancel) {
                    self.destructiveAction = nil
                }
            }
        } message: {
            Text(destructiveAction?.message ?? "")
        }
        .alert("Management Error", isPresented: managementErrorBinding) {
            Button("OK", role: .cancel) {
                managementErrorMessage = nil
            }
        } message: {
            Text(managementErrorMessage ?? "")
        }
    }

    private var renameBinding: Binding<Bool> {
        Binding(
            get: { renameTarget != nil },
            set: { isPresented in
                if !isPresented {
                    renameTarget = nil
                    renameDraft = ""
                }
            }
        )
    }

    private var destructiveBinding: Binding<Bool> {
        Binding(
            get: { destructiveAction != nil },
            set: { isPresented in
                if !isPresented {
                    destructiveAction = nil
                }
            }
        )
    }

    private var managementErrorBinding: Binding<Bool> {
        Binding(
            get: { managementErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    managementErrorMessage = nil
                }
            }
        )
    }

    private func applyRename() {
        guard let renameTarget else { return }
        let proposedName = renameDraft
        self.renameTarget = nil
        renameDraft = ""

        Task {
            switch renameTarget.kind {
            case .group:
                await store.renameGroup(renameTarget.entityID, to: proposedName)
            case .wallet:
                await store.renameWallet(renameTarget.entityID, to: proposedName)
            }
        }
    }

    private func performDestructiveAction(_ action: WalletDetailDestructiveAction) {
        destructiveAction = nil

        Task {
            do {
                switch action {
                case let .archiveWallet(wallet):
                    await store.archiveWallet(wallet.id)
                case let .archiveGroup(group):
                    await store.archiveGroup(group.id)
                case let .deleteGroup(group):
                    try await store.permanentlyDeleteGroup(group.id)
                }
            } catch {
                await MainActor.run {
                    managementErrorMessage = error.localizedDescription
                }
            }
        }
    }
}

private struct WalletDetailRenameTarget: Identifiable {
    enum Kind {
        case group
        case wallet
    }

    let kind: Kind
    let entityID: UUID
    let currentName: String

    var id: String {
        switch kind {
        case .group:
            return "group-\(entityID.uuidString)"
        case .wallet:
            return "wallet-\(entityID.uuidString)"
        }
    }

    var title: String {
        switch kind {
        case .group:
            return "Rename Group"
        case .wallet:
            return "Rename Wallet"
        }
    }

    var message: String {
        switch kind {
        case .group:
            return "Choose a new group name."
        case .wallet:
            return "Choose a new wallet name."
        }
    }
}

private enum WalletDetailDestructiveAction: Identifiable {
    case archiveWallet(WalletEntryRecord)
    case archiveGroup(CustodyGroupRecord)
    case deleteGroup(CustodyGroupRecord)

    var id: String {
        switch self {
        case let .archiveWallet(wallet):
            return "archive-wallet-\(wallet.id.uuidString)"
        case let .archiveGroup(group):
            return "archive-group-\(group.id.uuidString)"
        case let .deleteGroup(group):
            return "delete-group-\(group.id.uuidString)"
        }
    }

    var title: String {
        switch self {
        case let .archiveWallet(wallet):
            return "Archive “\(wallet.name)”?"
        case let .archiveGroup(group):
            return "Archive “\(group.name)”?"
        case let .deleteGroup(group):
            return "Delete “\(group.name)” permanently?"
        }
    }

    var buttonTitle: String {
        switch self {
        case .archiveWallet:
            return "Archive Wallet"
        case .archiveGroup:
            return "Archive Group"
        case .deleteGroup:
            return "Delete Group"
        }
    }

    var message: String {
        switch self {
        case .archiveWallet:
            return "This wallet will move to Archived and stop appearing in active wallet lists."
        case .archiveGroup:
            return "This will archive the group and all of its wallets."
        case let .deleteGroup(group):
            switch group.kind {
            case .internalSeed:
                return "This removes the group, all child wallets, and the encrypted seed vault backup."
            case .imported:
                return "This removes the group, all child wallets, and all encrypted imported secrets."
            case .hardware:
                return "This removes the group and its watch-only metadata."
            }
        }
    }
}
