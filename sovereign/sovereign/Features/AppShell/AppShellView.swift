//
//  AppShellView.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct AppShellView: View {
    @Bindable var store: WalletSelectionStore
    @State private var revealedSecret: RevealedSecretPayload?
    @State private var isRevealingPhrase = false
    @State private var qrCodeAddress: QRCodePayload?
    @State private var secretShareExportPayload: SecretShareExportPayload?

    var body: some View {
        NavigationStack(path: navigationPathBinding) {
            ZStack {
                WalletTheme.shellGradient.ignoresSafeArea()

                OverviewView(store: store)
            }
            .toolbar(content: navigationToolbar)
            .navigationDestination(for: UUID.self) { walletID in
                walletDestination(for: walletID)
            }
        }
        .onChange(of: store.walletNavigationPath) { _, _ in
            store.syncNavigationState()
        }
        .sheet(isPresented: switcherBinding) {
            WalletSwitcherView(store: store)
        }
        .sheet(isPresented: settingsBinding) {
            NavigationStack {
                SettingsView(store: store)
            }
        }
        .sheet(isPresented: rootCreationBinding) {
            WalletCreationView(coordinator: store.creationCoordinator, store: store)
        }
        .sheet(isPresented: backupRestoreBinding) {
            NavigationStack {
                BackupRestoreView(store: store, onDone: store.dismissBackupRestore)
            }
        }
        .sheet(isPresented: sendComposerBinding) {
            SendComposerView(store: store)
        }
        .sheet(item: revealedSecretBinding) { payload in
            RevealedSecretSheet(payload: payload)
        }
        .sheet(item: qrCodeBinding) { payload in
            ReceiveQRCodeSheet(address: payload.address, title: payload.title)
        }
        .sheet(item: secretShareExportBinding) { payload in
            SecretShareExportView(payload: payload, secretShareService: store.secretShareService)
        }
    }

    private var navigationPathBinding: Binding<[UUID]> {
        Binding(
            get: { store.walletNavigationPath },
            set: { store.walletNavigationPath = $0 }
        )
    }

    @ViewBuilder
    private func walletDestination(for walletID: UUID) -> some View {
        ZStack {
            WalletTheme.shellGradient.ignoresSafeArea()

            if
                let wallet = store.wallets.first(where: { $0.id == walletID }),
                let group = store.groups.first(where: { $0.id == wallet.groupID })
            {
                SelectedWalletView(
                    store: store,
                    wallet: wallet,
                    group: group,
                    runtimeState: store.runtimeState(for: walletID),
                    walletValueSeries: store.portfolioOverview.series(for: walletID),
                    isSyncing: store.isSyncing(walletID: wallet.id),
                    secretRevealAction: secretRevealAction(for: group, wallet: wallet),
                    secretShareExportAction: secretShareExportAction(for: group, wallet: wallet),
                    onShowQRCode: { address in
                        qrCodeAddress = QRCodePayload(address: address, title: wallet.name)
                    }
                )
            } else {
                EmptyWalletStateView()
            }
        }
    }

    private var switcherBinding: Binding<Bool> {
        Binding(
            get: { store.switcherState.isPresented },
            set: { store.switcherState.isPresented = $0 }
        )
    }

    private var rootCreationBinding: Binding<Bool> {
        Binding(
            get: { store.isPresentingRootCreation },
            set: { store.isPresentingRootCreation = $0 }
        )
    }

    private var settingsBinding: Binding<Bool> {
        Binding(
            get: { store.isPresentingSettings },
            set: { store.isPresentingSettings = $0 }
        )
    }

    private var backupRestoreBinding: Binding<Bool> {
        Binding(
            get: { store.isPresentingBackupRestore },
            set: { store.isPresentingBackupRestore = $0 }
        )
    }

    private var sendComposerBinding: Binding<Bool> {
        Binding(
            get: { store.sendComposer.isPresented },
            set: {
                if !$0 {
                    store.dismissSendComposer()
                } else {
                    store.presentSendComposer()
                }
            }
        )
    }

    private var revealedSecretBinding: Binding<RevealedSecretPayload?> {
        Binding(
            get: { revealedSecret },
            set: { revealedSecret = $0 }
        )
    }

    private var qrCodeBinding: Binding<QRCodePayload?> {
        Binding(
            get: { qrCodeAddress },
            set: { qrCodeAddress = $0 }
        )
    }

    private var secretShareExportBinding: Binding<SecretShareExportPayload?> {
        Binding(
            get: { secretShareExportPayload },
            set: { secretShareExportPayload = $0 }
        )
    }

    @ToolbarContentBuilder
    private func navigationToolbar() -> some ToolbarContent {
        if store.walletNavigationPath.isEmpty {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: store.presentSwitcher) {
                    WalletIconGlassLabel(systemName: "square.stack.3d.up.fill")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("wallet-switcher-button")
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button(action: store.presentSettings) {
                    WalletIconGlassLabel(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-button")
            }
        }
    }

    private func secretRevealAction(for group: CustodyGroupRecord, wallet: WalletEntryRecord) -> SecretMenuAction? {
        if group.kind == .internalSeed {
            return SecretMenuAction(label: "Reveal recovery phrase", handler: revealRecoveryPhrase)
        }
        if group.kind == .imported, wallet.provisioningState == .importedBacked {
            return SecretMenuAction(label: "Reveal imported key", handler: revealImportedSecret)
        }
        return nil
    }

    private func secretShareExportAction(for group: CustodyGroupRecord, wallet: WalletEntryRecord) -> SecretMenuAction? {
        guard group.kind == .internalSeed, wallet.provisioningState == .seedBacked else {
            return nil
        }
        return SecretMenuAction(label: "Export secret shares", handler: exportSecretShares)
    }

    private func revealRecoveryPhrase() {
        guard !isRevealingPhrase else { return }
        isRevealingPhrase = true

        Task {
            let phrase = await store.revealRecoveryPhraseForSelectedWallet()
            await MainActor.run {
                revealedSecret = phrase.map { RevealedSecretPayload(title: "Recovery phrase", secretValue: $0) }
                isRevealingPhrase = false
            }
        }
    }

    private func revealImportedSecret() {
        guard !isRevealingPhrase else { return }
        isRevealingPhrase = true

        Task {
            let secret = await store.revealImportedSecretForSelectedWallet()
            await MainActor.run {
                revealedSecret = secret.map { RevealedSecretPayload(title: "Imported private key", secretValue: $0) }
                isRevealingPhrase = false
            }
        }
    }

    private func exportSecretShares() {
        guard !isRevealingPhrase else { return }
        guard let selectedGroup = store.selectedGroup else { return }
        isRevealingPhrase = true

        Task {
            let phrase = await store.revealRecoveryPhraseForSelectedWallet()
            await MainActor.run {
                secretShareExportPayload = phrase.map {
                    SecretShareExportPayload(groupName: selectedGroup.name, normalizedPhrase: $0)
                }
                isRevealingPhrase = false
            }
        }
    }
}
