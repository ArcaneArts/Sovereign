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
        .sheet(isPresented: rootCreationBinding) {
            WalletCreationView(coordinator: store.creationCoordinator, store: store)
        }
        .sheet(isPresented: backupRestoreBinding) {
            NavigationStack {
                BackupRestoreView(store: store)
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

    @ToolbarContentBuilder
    private func navigationToolbar() -> some ToolbarContent {
        if store.walletNavigationPath.isEmpty {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: store.presentBackupRestore) {
                    Image(systemName: "icloud")
                        .font(.headline)
                }
                .buttonStyle(.glass)
                .foregroundStyle(.primary)
                .accessibilityIdentifier("backup-restore-button")
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button(action: store.presentSwitcher) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.headline)
            }
            .buttonStyle(.glass)
            .foregroundStyle(.primary)
            .accessibilityIdentifier("wallet-switcher-button")
        }
    }

    private func secretRevealAction(for group: CustodyGroupRecord, wallet: WalletEntryRecord) -> SecretRevealAction? {
        if group.kind == .internalSeed {
            return SecretRevealAction(label: "Reveal recovery phrase", handler: revealRecoveryPhrase)
        }
        if group.kind == .imported, wallet.provisioningState == .importedBacked {
            return SecretRevealAction(label: "Reveal imported key", handler: revealImportedSecret)
        }
        return nil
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
}
