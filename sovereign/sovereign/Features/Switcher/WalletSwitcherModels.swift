//
//  WalletSwitcherModels.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

struct WalletSwitcherHandlers {
    let onRenameGroup: (CustodyGroupRecord) -> Void
    let onRenameWallet: (WalletEntryRecord) -> Void
    let onConfirmArchiveGroup: (CustodyGroupRecord) -> Void
    let onConfirmArchiveWallet: (WalletEntryRecord) -> Void
    let onRestoreGroup: (CustodyGroupRecord) -> Void
    let onRestoreWallet: (WalletEntryRecord) -> Void
    let onConfirmDeleteGroup: (CustodyGroupRecord) -> Void
    let onConfirmDeleteWallet: (WalletEntryRecord) -> Void
    let onRetryBackup: (CustodyGroupRecord) -> Void
}

struct SwitcherRenameTarget: Identifiable {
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

enum SwitcherDestructiveAction: Identifiable {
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
            return "This will hide the wallet from active lists until you restore it."
        case let .deleteGroup(group):
            switch group.kind {
            case .internalSeed:
                return "This will permanently remove the group, all child wallets, and the encrypted recovery-phrase backup."
            case .imported:
                return "This will permanently remove the group, all child wallets, and every encrypted imported secret."
            case .hardware:
                return "This will permanently remove the hardware group and its watch-only metadata."
            }
        case let .deleteWallet(wallet):
            if wallet.provenanceKind == .importedSecret {
                return "This will permanently remove the wallet and its encrypted imported secret."
            }
            return "This will permanently remove the wallet and its local runtime state."
        }
    }
}
