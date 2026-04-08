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
            ZStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(displayedSections) { section in
                            GroupSectionView(
                                section: section,
                                store: store,
                                isArchivedSection: store.switcherState.selectedSegment == .archived,
                                handlers: handlers
                            )
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 72)
                    .padding(.bottom, 120)
                }
                .background(backgroundGradient)

                VStack {
                    WalletSwitcherSegmentControl(selection: $store.switcherState.selectedSegment)
                        .padding(.top, 8)
                    Spacer()
                    SearchField(text: $store.switcherState.searchText)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 16)
                        .accessibilityIdentifier("switcher-search")
                }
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
                        WalletIconGlassLabel(systemName: "plus", font: .headline.weight(.bold))
                    }
                    .buttonStyle(.plain)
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

    private var displayedSections: [WalletSelectionStore.GroupSection] {
        switch store.switcherState.selectedSegment {
        case .active:
            return store.visibleSections
        case .archived:
            return store.archivedSections
        }
    }

    private var handlers: WalletSwitcherHandlers {
        WalletSwitcherHandlers(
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
