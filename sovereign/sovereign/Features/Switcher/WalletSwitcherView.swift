//
//  WalletSwitcherView.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct WalletSwitcherView: View {
    @Bindable var store: WalletSelectionStore
    @State private var renameTarget: SwitcherRenameTarget?
    @State private var renameDraft = ""
    @State private var destructiveAction: SwitcherDestructiveAction?
    @State private var managementErrorMessage: String?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(store.visibleSections) { section in
                            GroupSectionView(
                                section: section,
                                store: store,
                                isArchivedSection: false,
                                onRenameGroup: presentRenameGroup,
                                onRenameWallet: presentRenameWallet,
                                onConfirmArchiveGroup: confirmArchiveGroup,
                                onConfirmArchiveWallet: confirmArchiveWallet,
                                onRestoreGroup: restoreGroup,
                                onRestoreWallet: restoreWallet,
                                onConfirmDeleteGroup: confirmDeleteGroup,
                                onConfirmDeleteWallet: confirmDeleteWallet,
                                onRetryBackup: retryBackup
                            )
                        }

                        if store.hasArchivedSections {
                            ArchivedSectionView(
                                sections: store.archivedSections,
                                store: store,
                                onRenameGroup: presentRenameGroup,
                                onRenameWallet: presentRenameWallet,
                                onConfirmArchiveGroup: confirmArchiveGroup,
                                onConfirmArchiveWallet: confirmArchiveWallet,
                                onRestoreGroup: restoreGroup,
                                onRestoreWallet: restoreWallet,
                                onConfirmDeleteGroup: confirmDeleteGroup,
                                onConfirmDeleteWallet: confirmDeleteWallet,
                                onRetryBackup: retryBackup
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 120)
                }
                .background(backgroundGradient)

                SearchField(text: $store.switcherState.searchText)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .accessibilityIdentifier("switcher-search")
            }
            .navigationTitle("Wallet Switcher")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done", action: store.dismissSwitcher)
                        .accessibilityIdentifier("switcher-done")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: store.presentCreationFromSwitcher) {
                        Image(systemName: "plus")
                            .font(.headline.weight(.bold))
                    }
                    .buttonStyle(.glass)
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("switcher-new-wallet")
                }
            }
        }
        .presentationDetents([.fraction(0.62), .large])
        .sheet(isPresented: $store.switcherState.isPresentingCreation) {
            WalletCreationView(coordinator: store.creationCoordinator, store: store)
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
            isPresented: destructiveActionBinding,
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

    private var backgroundGradient: some View {
        WalletTheme.panelGradient.ignoresSafeArea()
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

    private var destructiveActionBinding: Binding<Bool> {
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

    private func presentRenameGroup(_ group: CustodyGroupRecord) {
        renameTarget = SwitcherRenameTarget(kind: .group, entityID: group.id, currentName: group.name)
        renameDraft = group.name
    }

    private func presentRenameWallet(_ wallet: WalletEntryRecord) {
        renameTarget = SwitcherRenameTarget(kind: .wallet, entityID: wallet.id, currentName: wallet.name)
        renameDraft = wallet.name
    }

    private func confirmArchiveGroup(_ group: CustodyGroupRecord) {
        destructiveAction = .archiveGroup(group)
    }

    private func confirmArchiveWallet(_ wallet: WalletEntryRecord) {
        destructiveAction = .archiveWallet(wallet)
    }

    private func confirmDeleteGroup(_ group: CustodyGroupRecord) {
        destructiveAction = .deleteGroup(group)
    }

    private func confirmDeleteWallet(_ wallet: WalletEntryRecord) {
        destructiveAction = .deleteWallet(wallet)
    }

    private func restoreGroup(_ group: CustodyGroupRecord) {
        Task {
            await store.restoreGroup(group.id)
        }
    }

    private func restoreWallet(_ wallet: WalletEntryRecord) {
        Task {
            await store.restoreWallet(wallet.id)
        }
    }

    private func retryBackup(_ group: CustodyGroupRecord) {
        Task {
            await store.retryBackup(for: group.id)
        }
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

    private func performDestructiveAction(_ action: SwitcherDestructiveAction) {
        destructiveAction = nil

        Task {
            do {
                switch action {
                case let .archiveGroup(group):
                    await store.archiveGroup(group.id)
                case let .archiveWallet(wallet):
                    await store.archiveWallet(wallet.id)
                case let .deleteGroup(group):
                    try await store.permanentlyDeleteGroup(group.id)
                case let .deleteWallet(wallet):
                    try await store.permanentlyDeleteWallet(wallet.id)
                }
            } catch {
                await MainActor.run {
                    managementErrorMessage = error.localizedDescription
                }
            }
        }
    }
}

private struct ArchivedSectionView: View {
    let sections: [WalletSelectionStore.GroupSection]
    @Bindable var store: WalletSelectionStore
    let onRenameGroup: (CustodyGroupRecord) -> Void
    let onRenameWallet: (WalletEntryRecord) -> Void
    let onConfirmArchiveGroup: (CustodyGroupRecord) -> Void
    let onConfirmArchiveWallet: (WalletEntryRecord) -> Void
    let onRestoreGroup: (CustodyGroupRecord) -> Void
    let onRestoreWallet: (WalletEntryRecord) -> Void
    let onConfirmDeleteGroup: (CustodyGroupRecord) -> Void
    let onConfirmDeleteWallet: (WalletEntryRecord) -> Void
    let onRetryBackup: (CustodyGroupRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Archived")
                .font(.title3.weight(.semibold))
                .foregroundStyle(WalletTheme.primaryText)

            ForEach(sections) { section in
                GroupSectionView(
                    section: section,
                    store: store,
                    isArchivedSection: true,
                    onRenameGroup: onRenameGroup,
                    onRenameWallet: onRenameWallet,
                    onConfirmArchiveGroup: onConfirmArchiveGroup,
                    onConfirmArchiveWallet: onConfirmArchiveWallet,
                    onRestoreGroup: onRestoreGroup,
                    onRestoreWallet: onRestoreWallet,
                    onConfirmDeleteGroup: onConfirmDeleteGroup,
                    onConfirmDeleteWallet: onConfirmDeleteWallet,
                    onRetryBackup: onRetryBackup
                )
            }
        }
    }
}

private struct GroupSectionView: View {
    let section: WalletSelectionStore.GroupSection
    @Bindable var store: WalletSelectionStore
    let isArchivedSection: Bool
    let onRenameGroup: (CustodyGroupRecord) -> Void
    let onRenameWallet: (WalletEntryRecord) -> Void
    let onConfirmArchiveGroup: (CustodyGroupRecord) -> Void
    let onConfirmArchiveWallet: (WalletEntryRecord) -> Void
    let onRestoreGroup: (CustodyGroupRecord) -> Void
    let onRestoreWallet: (WalletEntryRecord) -> Void
    let onConfirmDeleteGroup: (CustodyGroupRecord) -> Void
    let onConfirmDeleteWallet: (WalletEntryRecord) -> Void
    let onRetryBackup: (CustodyGroupRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if section.wallets.isEmpty {
                Text("No wallets in this group.")
                    .font(.subheadline)
                    .foregroundStyle(WalletTheme.secondaryText)
                    .padding(.top, 4)
            } else {
                VStack(spacing: 10) {
                    ForEach(section.wallets) { wallet in
                        WalletRowContainer(
                            wallet: wallet,
                            group: section.group,
                            store: store,
                            onRenameWallet: onRenameWallet,
                            onConfirmArchiveWallet: onConfirmArchiveWallet,
                            onRestoreWallet: onRestoreWallet,
                            onConfirmDeleteWallet: onConfirmDeleteWallet
                        )
                    }
                }
            }
        }
        .padding(16)
        .walletSectionCard(fillOpacity: 0.08)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    Label(section.group.name, systemImage: section.group.kind.systemImage)
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)

                    Text(section.group.kind.label)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(WalletTheme.glassFill, in: Capsule())

                    BackupStatusBadge(state: store.displayBackupState(for: section.group))
                }

                HStack(spacing: 8) {
                    if let detailLabel = section.group.detailLabel {
                        Text(detailLabel)
                            .font(.caption)
                            .foregroundStyle(WalletTheme.secondaryText)
                    }

                    if section.group.isArchived {
                        Text("Archived")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WalletTheme.warning)
                    }
                }
            }

            Spacer()

            Menu {
                Button("Rename Group") {
                    onRenameGroup(section.group)
                }

                if section.group.kind != .hardware {
                    Label("Backup: \(store.backupStatusLabel(for: section.group))", systemImage: "icloud")
                        .disabled(true)

                    if store.shouldOfferBackupRetry(for: section.group) {
                        Button("Retry Backup") {
                            onRetryBackup(section.group)
                        }
                    }

                    Button("Open Backup & Restore") {
                        store.presentBackupRestore()
                    }
                }

                if section.group.isArchived {
                    Button("Restore Group") {
                        onRestoreGroup(section.group)
                    }

                    Button("Delete Group", role: .destructive) {
                        onConfirmDeleteGroup(section.group)
                    }
                } else {
                    Button("Archive Group", role: .destructive) {
                        onConfirmArchiveGroup(section.group)
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(WalletTheme.secondaryText)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct WalletRowContainer: View {
    let wallet: WalletEntryRecord
    let group: CustodyGroupRecord
    @Bindable var store: WalletSelectionStore
    let onRenameWallet: (WalletEntryRecord) -> Void
    let onConfirmArchiveWallet: (WalletEntryRecord) -> Void
    let onRestoreWallet: (WalletEntryRecord) -> Void
    let onConfirmDeleteWallet: (WalletEntryRecord) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if wallet.isArchived {
                WalletRowView(
                    wallet: wallet,
                    groupKind: group.kind,
                    statusText: "Archived",
                    isSelected: false
                )
            } else {
                Button {
                    store.selectWallet(id: wallet.id)
                } label: {
                    WalletRowView(
                        wallet: wallet,
                        groupKind: group.kind,
                        statusText: store.quickStatusText(for: wallet),
                        isSelected: store.isSelected(walletID: wallet.id)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wallet-row-\(wallet.id.uuidString)")
            }

            Menu {
                if wallet.isArchived {
                    Button("Restore Wallet") {
                        onRestoreWallet(wallet)
                    }

                    Button("Delete Wallet", role: .destructive) {
                        onConfirmDeleteWallet(wallet)
                    }
                } else {
                    Button("Rename Wallet") {
                        onRenameWallet(wallet)
                    }

                    Button("Archive Wallet", role: .destructive) {
                        onConfirmArchiveWallet(wallet)
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(WalletTheme.secondaryText)
                    .frame(width: 34, height: 34)
                    .background(WalletTheme.glassFill, in: Circle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct WalletRowView: View {
    let wallet: WalletEntryRecord
    let groupKind: CustodyGroupKind
    let statusText: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(wallet.name)
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)

                    chainTag
                    if wallet.network == .testnet {
                        Text(wallet.network.badgeLabel)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(WalletTheme.accent.opacity(0.16), in: Capsule())
                    }
                }

                HStack(spacing: 8) {
                    Text(statusText)
                        .font(.subheadline)
                        .foregroundStyle(WalletTheme.primaryText)
                    Text(wallet.capabilityLabel)
                        .font(.caption)
                        .foregroundStyle(WalletTheme.secondaryText)
                }
            }

            Spacer()

            Image(systemName: isSelected ? "checkmark.circle.fill" : "chevron.right.circle.fill")
                .foregroundStyle(isSelected ? WalletTheme.accent : WalletTheme.secondaryText)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(isSelected ? WalletTheme.cardFillSelected : WalletTheme.cardFill)
        )
    }

    private var chainTag: some View {
        HStack(spacing: 4) {
            Image(systemName: wallet.chain.systemImage)
                .font(.caption)
            Text(wallet.chain.shortLabel)
                .font(.caption.weight(.bold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(WalletTheme.glassFill.opacity(groupKind == .hardware ? 1.0 : 0.9), in: Capsule())
    }
}

private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(WalletTheme.secondaryText)

            TextField(
                "",
                text: $text,
                prompt: Text("Search groups and wallets")
                    .foregroundStyle(WalletTheme.secondaryText)
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .foregroundStyle(WalletTheme.primaryText)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(WalletTheme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(searchBackground)
    }

    @ViewBuilder
    private var searchBackground: some View {
        if #available(iOS 26.0, *) {
            Capsule()
                .fill(WalletTheme.glassFill)
                .glassEffect(.regular.interactive(), in: .capsule)
                .shadow(color: WalletTheme.primaryText.opacity(0.08), radius: 16, y: 10)
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule()
                        .stroke(WalletTheme.glassStroke, lineWidth: 1)
                )
        }
    }
}

private struct SwitcherRenameTarget: Identifiable {
    enum Kind: String {
        case group
        case wallet
    }

    let kind: Kind
    let entityID: UUID
    let currentName: String

    var id: String { "\(kind.rawValue)-\(entityID.uuidString)" }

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

private enum SwitcherDestructiveAction: Identifiable {
    case archiveGroup(CustodyGroupRecord)
    case archiveWallet(WalletEntryRecord)
    case deleteGroup(CustodyGroupRecord)
    case deleteWallet(WalletEntryRecord)

    var id: String {
        switch self {
        case let .archiveGroup(group):
            return "archive-group-\(group.id.uuidString)"
        case let .archiveWallet(wallet):
            return "archive-wallet-\(wallet.id.uuidString)"
        case let .deleteGroup(group):
            return "delete-group-\(group.id.uuidString)"
        case let .deleteWallet(wallet):
            return "delete-wallet-\(wallet.id.uuidString)"
        }
    }

    var title: String {
        switch self {
        case let .archiveGroup(group):
            return "Archive “\(group.name)”?"
        case let .archiveWallet(wallet):
            return "Archive “\(wallet.name)”?"
        case let .deleteGroup(group):
            return "Delete “\(group.name)” permanently?"
        case let .deleteWallet(wallet):
            return "Delete “\(wallet.name)” permanently?"
        }
    }

    var buttonTitle: String {
        switch self {
        case .archiveGroup:
            return "Archive Group"
        case .archiveWallet:
            return "Archive Wallet"
        case .deleteGroup:
            return "Delete Group"
        case .deleteWallet:
            return "Delete Wallet"
        }
    }

    var message: String {
        switch self {
        case .archiveGroup:
            return "This will hide the group and its wallets from the active wallet lists until you restore it."
        case .archiveWallet:
            return "This wallet will move to the Archived section and stop appearing in active wallet lists."
        case let .deleteGroup(group):
            switch group.kind {
            case .internalSeed:
                return "This removes the group, all child wallets, local caches, and the encrypted seed vault backup."
            case .imported:
                return "This removes the group, all child wallets, and all encrypted imported key backups."
            case .hardware:
                return "This removes the group and its watch-only metadata."
            }
        case let .deleteWallet(wallet):
            switch wallet.provenanceKind {
            case .internalDerived:
                return "This removes the wallet metadata and local cache, but keeps the group’s recovery phrase."
            case .importedSecret:
                return "This removes the wallet metadata and its encrypted imported key."
            case .hardwareAccount:
                return "This removes the wallet’s watch-only metadata."
            }
        }
    }
}
