//
//  WalletShellManagementModels.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

struct WalletDetailRenameTarget: Identifiable {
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

enum WalletDetailDestructiveAction: Identifiable {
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
