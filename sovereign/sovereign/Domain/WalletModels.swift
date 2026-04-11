//
//  WalletModels.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

enum CustodyGroupKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case internalSeed
    case hardware
    case imported

    var id: String { rawValue }

    var label: String {
        switch self {
        case .internalSeed:
            return "Internal"
        case .hardware:
            return "Hardware"
        case .imported:
            return "Imported"
        }
    }

    var systemImage: String {
        switch self {
        case .internalSeed:
            return "key.horizontal.fill"
        case .hardware:
            return "externaldrive.fill.badge.checkmark"
        case .imported:
            return "square.and.arrow.down.fill"
        }
    }
}

enum WalletChain: String, Codable, CaseIterable, Identifiable, Sendable {
    case bitcoin
    case monad

    var id: String { rawValue }

    nonisolated var label: String {
        switch self {
        case .bitcoin:
            return "Bitcoin"
        case .monad:
            return "Monad"
        }
    }

    nonisolated var shortLabel: String {
        switch self {
        case .bitcoin:
            return "BTC"
        case .monad:
            return "MON"
        }
    }

    nonisolated var systemImage: String {
        switch self {
        case .bitcoin:
            return "bitcoinsign.circle.fill"
        case .monad:
            return "hexagon.fill"
        }
    }

    nonisolated var decimals: Int {
        switch self {
        case .bitcoin:
            return 8
        case .monad:
            return 18
        }
    }

    nonisolated var assetSymbol: String {
        shortLabel
    }
}

enum WalletNetwork: String, Codable, CaseIterable, Identifiable, Sendable {
    case mainnet
    case testnet

    var id: String { rawValue }

    nonisolated var label: String {
        switch self {
        case .mainnet:
            return "Mainnet"
        case .testnet:
            return "Testnet"
        }
    }

    nonisolated var badgeLabel: String {
        switch self {
        case .mainnet:
            return "MAIN"
        case .testnet:
            return "TEST"
        }
    }

    nonisolated var bitcoinHRP: String {
        switch self {
        case .mainnet:
            return "bc"
        case .testnet:
            return "tb"
        }
    }

    nonisolated var bitcoinCoinType: UInt32 {
        switch self {
        case .mainnet:
            return 0
        case .testnet:
            return 1
        }
    }

    nonisolated var evmChainLabel: String {
        switch self {
        case .mainnet:
            return "Monad Mainnet"
        case .testnet:
            return "Monad Testnet"
        }
    }
}

enum AppRoute: Hashable, Codable, Sendable {
    case overview
    case wallet(UUID)
}

enum ChartRange: String, Codable, CaseIterable, Identifiable, Sendable {
    case oneHour
    case oneDay
    case oneWeek
    case oneMonth
    case oneYear
    case yearToDate

    var id: String { rawValue }

    nonisolated var label: String {
        switch self {
        case .oneHour:
            return "1H"
        case .oneDay:
            return "1D"
        case .oneWeek:
            return "1W"
        case .oneMonth:
            return "1M"
        case .oneYear:
            return "1Y"
        case .yearToDate:
            return "YTD"
        }
    }

    nonisolated func startDate(relativeTo now: Date = .now) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        switch self {
        case .oneHour:
            return now.addingTimeInterval(-60 * 60)
        case .oneDay:
            return now.addingTimeInterval(-24 * 60 * 60)
        case .oneWeek:
            return now.addingTimeInterval(-7 * 24 * 60 * 60)
        case .oneMonth:
            return calendar.date(byAdding: .month, value: -1, to: now) ?? now.addingTimeInterval(-30 * 24 * 60 * 60)
        case .oneYear:
            return calendar.date(byAdding: .year, value: -1, to: now) ?? now.addingTimeInterval(-365 * 24 * 60 * 60)
        case .yearToDate:
            let components = calendar.dateComponents([.year], from: now)
            return calendar.date(from: components) ?? now
        }
    }

    nonisolated var suggestedStepCount: Int {
        switch self {
        case .oneHour:
            return 12
        case .oneDay:
            return 24
        case .oneWeek:
            return 28
        case .oneMonth:
            return 30
        case .oneYear:
            return 52
        case .yearToDate:
            return 36
        }
    }
}

enum ProvisioningState: String, Codable, Sendable {
    case stub
    case seedBacked
    case importedBacked
    case hardwareWatchOnly
}

enum WalletProvenanceKind: String, Codable, Sendable {
    case internalDerived
    case hardwareAccount
    case importedSecret
}

enum WalletDerivationTemplate: String, Codable, Sendable {
    case bitcoinBIP84
    case bitcoinBIP86
    case monadEvm

    nonisolated var label: String {
        switch self {
        case .bitcoinBIP84:
            return "BIP84"
        case .bitcoinBIP86:
            return "BIP86"
        case .monadEvm:
            return "EVM"
        }
    }
}

enum WalletReceiveAddressStatus: String, Codable, Sendable {
    case loading
    case ready
    case unavailable
    case notProvisioned
}

enum WalletRuntimeSyncStatus: String, Codable, Sendable {
    case loading
    case synced
    case unavailable
    case historyUnavailable
    case failed
    case notProvisioned

    init(legacyRawValue: String?) {
        switch legacyRawValue {
        case "loading":
            self = .loading
        case "pendingNetworkSync":
            self = .loading
        case "notProvisioned":
            self = .notProvisioned
        case "unavailable":
            self = .unavailable
        case "historyUnavailable":
            self = .historyUnavailable
        case "failed":
            self = .failed
        case "synced":
            self = .synced
        default:
            self = .unavailable
        }
    }
}

enum WalletActivityDirection: String, Codable, Sendable {
    case incoming
    case outgoing
    case selfTransfer
    case unknown

    var label: String {
        switch self {
        case .incoming:
            return "Received"
        case .outgoing:
            return "Sent"
        case .selfTransfer:
            return "Moved"
        case .unknown:
            return "Activity"
        }
    }
}

enum WalletActivityStatus: String, Codable, Sendable {
    case pending
    case confirmed
    case failed
}

enum WalletActivityTransport: String, Codable, Sendable {
    case onChain
    case lightning

    var label: String {
        switch self {
        case .onChain:
            return "On-chain"
        case .lightning:
            return "Lightning"
        }
    }
}

enum WalletSendState: String, Codable, Sendable {
    case idle
    case preparing
    case signing
    case broadcasting
    case failed
}

enum GroupBackupStatus: String, Codable, Sendable {
    case backedUp
    case pendingBackup
    case backupFailed
    case cloudUnavailable
    case restoring
    case notApplicable

    var label: String {
        switch self {
        case .backedUp:
            return "Backed up"
        case .pendingBackup:
            return "Pending backup"
        case .backupFailed:
            return "Backup failed"
        case .cloudUnavailable:
            return "Cloud unavailable"
        case .restoring:
            return "Restoring"
        case .notApplicable:
            return "Not applicable"
        }
    }

    var shortLabel: String {
        switch self {
        case .backedUp:
            return "Backed Up"
        case .pendingBackup:
            return "Backup pending"
        case .backupFailed:
            return "Backup failed"
        case .cloudUnavailable:
            return "Cloud unavailable"
        case .restoring:
            return "Restoring"
        case .notApplicable:
            return "Backup N/A"
        }
    }
}

struct GroupBackupState: Codable, Hashable, Sendable {
    var status: GroupBackupStatus
    var message: String?
    var recoveryHint: String?
    var lastAttemptedAt: Date?
    var lastSuccessfulAt: Date?

    nonisolated init(
        status: GroupBackupStatus,
        message: String? = nil,
        recoveryHint: String? = nil,
        lastAttemptedAt: Date? = nil,
        lastSuccessfulAt: Date? = nil
    ) {
        self.status = status
        self.message = message
        self.recoveryHint = recoveryHint
        self.lastAttemptedAt = lastAttemptedAt
        self.lastSuccessfulAt = lastSuccessfulAt
    }

    nonisolated init(legacyStatus: GroupBackupStatus) {
        self.init(status: legacyStatus)
    }

    var label: String { status.label }
    var shortLabel: String { status.shortLabel }
}

enum CloudBackupAvailabilityStatus: String, Codable, Sendable {
    case available
    case unavailable
}

struct CloudBackupAvailabilityState: Codable, Hashable, Sendable {
    var status: CloudBackupAvailabilityStatus
    var message: String
    var recoveryHint: String?

    nonisolated init(status: CloudBackupAvailabilityStatus, message: String, recoveryHint: String? = nil) {
        self.status = status
        self.message = message
        self.recoveryHint = recoveryHint
    }

    nonisolated(unsafe) static let available = CloudBackupAvailabilityState(
        status: .available,
        message: "Signed in and ready to back up encrypted wallet secrets."
    )

    nonisolated(unsafe) static let unavailable = CloudBackupAvailabilityState(
        status: .unavailable,
        message: "Sign in to iCloud to enable encrypted wallet backup and restore.",
        recoveryHint: "Open Settings and sign in to iCloud, then reopen Sovereign."
    )
}

struct CustodyGroupRecord: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var kind: CustodyGroupKind
    var detailLabel: String?
    var provisioningState: ProvisioningState
    var isArchived: Bool
    var archivedAt: Date?
    var backupState: GroupBackupState
    var createdAt: Date
    var lastOpenedAt: Date?
    var modifiedAt: Date

    nonisolated init(
        id: UUID = UUID(),
        name: String,
        kind: CustodyGroupKind,
        detailLabel: String? = nil,
        provisioningState: ProvisioningState = .stub,
        isArchived: Bool = false,
        archivedAt: Date? = nil,
        backupState: GroupBackupState? = nil,
        createdAt: Date = .now,
        lastOpenedAt: Date? = nil,
        modifiedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.detailLabel = detailLabel
        self.provisioningState = provisioningState
        self.isArchived = isArchived
        self.archivedAt = archivedAt
        self.backupState = backupState ?? Self.defaultBackupState(kind: kind, provisioningState: provisioningState)
        self.createdAt = createdAt
        self.lastOpenedAt = lastOpenedAt
        self.modifiedAt = modifiedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case detailLabel
        case provisioningState
        case isArchived
        case archivedAt
        case backupState
        case backupStatus
        case backupMessage
        case backupRecoveryHint
        case backupLastAttemptedAt
        case backupLastSuccessfulAt
        case createdAt
        case lastOpenedAt
        case modifiedAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(CustodyGroupKind.self, forKey: .kind)
        detailLabel = try container.decodeIfPresent(String.self, forKey: .detailLabel)
        provisioningState = try container.decodeIfPresent(ProvisioningState.self, forKey: .provisioningState) ?? .stub
        isArchived = try container.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        archivedAt = try container.decodeIfPresent(Date.self, forKey: .archivedAt)
        if let decodedState = try container.decodeIfPresent(GroupBackupState.self, forKey: .backupState) {
            backupState = decodedState
        } else if let legacyStatus = try container.decodeIfPresent(GroupBackupStatus.self, forKey: .backupStatus) {
            backupState = GroupBackupState(
                status: legacyStatus,
                message: try container.decodeIfPresent(String.self, forKey: .backupMessage),
                recoveryHint: try container.decodeIfPresent(String.self, forKey: .backupRecoveryHint),
                lastAttemptedAt: try container.decodeIfPresent(Date.self, forKey: .backupLastAttemptedAt),
                lastSuccessfulAt: try container.decodeIfPresent(Date.self, forKey: .backupLastSuccessfulAt)
            )
        } else {
            backupState = Self.defaultBackupState(kind: kind, provisioningState: provisioningState)
        }
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        lastOpenedAt = try container.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(detailLabel, forKey: .detailLabel)
        try container.encode(provisioningState, forKey: .provisioningState)
        try container.encode(isArchived, forKey: .isArchived)
        try container.encodeIfPresent(archivedAt, forKey: .archivedAt)
        try container.encode(backupState, forKey: .backupState)
        try container.encode(backupState.status, forKey: .backupStatus)
        try container.encodeIfPresent(backupState.message, forKey: .backupMessage)
        try container.encodeIfPresent(backupState.recoveryHint, forKey: .backupRecoveryHint)
        try container.encodeIfPresent(backupState.lastAttemptedAt, forKey: .backupLastAttemptedAt)
        try container.encodeIfPresent(backupState.lastSuccessfulAt, forKey: .backupLastSuccessfulAt)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(lastOpenedAt, forKey: .lastOpenedAt)
        try container.encode(modifiedAt, forKey: .modifiedAt)
    }

    private nonisolated static func defaultBackupState(
        kind: CustodyGroupKind,
        provisioningState: ProvisioningState
    ) -> GroupBackupState {
        switch kind {
        case .hardware:
            return GroupBackupState(status: .notApplicable)
        case .internalSeed, .imported:
            switch provisioningState {
            case .stub:
                return GroupBackupState(status: .pendingBackup)
            case .seedBacked, .importedBacked, .hardwareWatchOnly:
                return GroupBackupState(status: .backedUp)
            }
        }
    }
}

struct WalletEntryRecord: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var groupID: UUID
    var chain: WalletChain
    var network: WalletNetwork
    var name: String
    var provenanceKind: WalletProvenanceKind
    var supportsSigning: Bool
    var requiresHardwareSigner: Bool
    var isWatchOnly: Bool
    var provisioningState: ProvisioningState
    var importedSecretID: UUID?
    var accountIndex: Int?
    var derivationTemplate: WalletDerivationTemplate?
    var primaryReceiveAddress: String?
    var secondaryDerivationTemplate: WalletDerivationTemplate?
    var secondaryReceiveAddress: String?
    var hardwarePublicAccount: HardwarePublicAccountMetadata?
    var isArchived: Bool
    var archivedAt: Date?
    var createdAt: Date
    var lastOpenedAt: Date?
    var modifiedAt: Date

    nonisolated init(
        id: UUID = UUID(),
        groupID: UUID,
        chain: WalletChain,
        network: WalletNetwork = .mainnet,
        name: String,
        provenanceKind: WalletProvenanceKind,
        supportsSigning: Bool,
        requiresHardwareSigner: Bool,
        isWatchOnly: Bool,
        provisioningState: ProvisioningState = .stub,
        importedSecretID: UUID? = nil,
        accountIndex: Int? = nil,
        derivationTemplate: WalletDerivationTemplate? = nil,
        primaryReceiveAddress: String? = nil,
        secondaryDerivationTemplate: WalletDerivationTemplate? = nil,
        secondaryReceiveAddress: String? = nil,
        hardwarePublicAccount: HardwarePublicAccountMetadata? = nil,
        isArchived: Bool = false,
        archivedAt: Date? = nil,
        createdAt: Date = .now,
        lastOpenedAt: Date? = nil,
        modifiedAt: Date = .now
    ) {
        self.id = id
        self.groupID = groupID
        self.chain = chain
        self.network = network
        self.name = name
        self.provenanceKind = provenanceKind
        self.supportsSigning = supportsSigning
        self.requiresHardwareSigner = requiresHardwareSigner
        self.isWatchOnly = isWatchOnly
        self.provisioningState = provisioningState
        self.importedSecretID = importedSecretID
        self.accountIndex = accountIndex
        self.derivationTemplate = derivationTemplate
        self.primaryReceiveAddress = primaryReceiveAddress
        self.secondaryDerivationTemplate = secondaryDerivationTemplate
        self.secondaryReceiveAddress = secondaryReceiveAddress
        self.hardwarePublicAccount = hardwarePublicAccount
        self.isArchived = isArchived
        self.archivedAt = archivedAt
        self.createdAt = createdAt
        self.lastOpenedAt = lastOpenedAt
        self.modifiedAt = modifiedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case groupID
        case chain
        case network
        case name
        case provenanceKind
        case supportsSigning
        case requiresHardwareSigner
        case isWatchOnly
        case provisioningState
        case importedSecretID
        case accountIndex
        case derivationTemplate
        case primaryReceiveAddress
        case secondaryDerivationTemplate
        case secondaryReceiveAddress
        case hardwarePublicAccount
        case isArchived
        case archivedAt
        case createdAt
        case lastOpenedAt
        case modifiedAt
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        groupID = try container.decode(UUID.self, forKey: .groupID)
        chain = try container.decode(WalletChain.self, forKey: .chain)
        network = try container.decodeIfPresent(WalletNetwork.self, forKey: .network) ?? .mainnet
        name = try container.decode(String.self, forKey: .name)
        provenanceKind = try container.decode(WalletProvenanceKind.self, forKey: .provenanceKind)
        supportsSigning = try container.decode(Bool.self, forKey: .supportsSigning)
        requiresHardwareSigner = try container.decode(Bool.self, forKey: .requiresHardwareSigner)
        isWatchOnly = try container.decode(Bool.self, forKey: .isWatchOnly)
        provisioningState = try container.decodeIfPresent(ProvisioningState.self, forKey: .provisioningState) ?? .stub
        importedSecretID = try container.decodeIfPresent(UUID.self, forKey: .importedSecretID)
        accountIndex = try container.decodeIfPresent(Int.self, forKey: .accountIndex)
        derivationTemplate = try container.decodeIfPresent(WalletDerivationTemplate.self, forKey: .derivationTemplate)
        primaryReceiveAddress = try container.decodeIfPresent(String.self, forKey: .primaryReceiveAddress)
        secondaryDerivationTemplate = try container.decodeIfPresent(WalletDerivationTemplate.self, forKey: .secondaryDerivationTemplate)
        secondaryReceiveAddress = try container.decodeIfPresent(String.self, forKey: .secondaryReceiveAddress)
        hardwarePublicAccount = try container.decodeIfPresent(HardwarePublicAccountMetadata.self, forKey: .hardwarePublicAccount)
        isArchived = try container.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        archivedAt = try container.decodeIfPresent(Date.self, forKey: .archivedAt)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        lastOpenedAt = try container.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
    }
}

struct WalletSelectionRecord: Codable, Hashable, Sendable {
    var selectedWalletID: UUID?
    var modifiedAt: Date

    nonisolated init(selectedWalletID: UUID?, modifiedAt: Date = .distantPast) {
        self.selectedWalletID = selectedWalletID
        self.modifiedAt = modifiedAt
    }
}

struct WalletMetadataSnapshot: Codable, Hashable, Sendable {
    var groups: [CustodyGroupRecord]
    var wallets: [WalletEntryRecord]
    var selection: WalletSelectionRecord

    nonisolated init(
        groups: [CustodyGroupRecord] = [],
        wallets: [WalletEntryRecord] = [],
        selection: WalletSelectionRecord = WalletSelectionRecord(selectedWalletID: nil)
    ) {
        self.groups = groups
        self.wallets = wallets
        self.selection = selection
    }
}

struct WalletBalanceSnapshot: Codable, Hashable, Sendable {
    var confirmedAtomic: String
    var pendingAtomic: String
    var assetSymbol: String
    var updatedAt: Date

    nonisolated init(
        confirmedAtomic: String = "0",
        pendingAtomic: String = "0",
        assetSymbol: String,
        updatedAt: Date = .now
    ) {
        self.confirmedAtomic = confirmedAtomic
        self.pendingAtomic = pendingAtomic
        self.assetSymbol = assetSymbol
        self.updatedAt = updatedAt
    }
}

struct WalletActivityRecord: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var txid: String
    var direction: WalletActivityDirection
    var status: WalletActivityStatus
    var amountAtomic: String?
    var counterparty: String?
    var timestamp: Date?
    var subtitle: String?
    var transport: WalletActivityTransport?

    nonisolated init(
        id: String? = nil,
        txid: String,
        direction: WalletActivityDirection,
        status: WalletActivityStatus,
        amountAtomic: String? = nil,
        counterparty: String? = nil,
        timestamp: Date? = nil,
        subtitle: String? = nil,
        transport: WalletActivityTransport? = nil
    ) {
        self.id = id ?? txid
        self.txid = txid
        self.direction = direction
        self.status = status
        self.amountAtomic = amountAtomic
        self.counterparty = counterparty
        self.timestamp = timestamp
        self.subtitle = subtitle
        self.transport = transport
    }
}

struct BitcoinSpendableOutput: Codable, Hashable, Sendable {
    var txid: String
    var vout: Int
    var valueSats: Int64
    var address: String
    var branch: Int
    var index: Int
    var scriptPubKeyHex: String
    var confirmed: Bool
    var blockHeight: Int?
}

struct WalletRuntimeStateRecord: Identifiable, Codable, Hashable, Sendable {
    let walletID: UUID
    var receiveAddress: String?
    var secondaryReceiveAddress: String?
    var receiveAddressStatus: WalletReceiveAddressStatus
    var balanceStatus: WalletRuntimeSyncStatus
    var activityStatus: WalletRuntimeSyncStatus
    var balanceSnapshot: WalletBalanceSnapshot?
    var onChainBalanceSnapshot: WalletBalanceSnapshot?
    var lightningBalanceSnapshot: WalletBalanceSnapshot?
    var activity: [WalletActivityRecord]
    var lightningStatus: WalletRuntimeSyncStatus
    var lightningActivity: [WalletActivityRecord]
    var lightningInvoiceRequest: String?
    var lightningReceiveStatus: WalletReceiveAddressStatus
    var lightningLastErrorDescription: String?
    var lastDerivedAt: Date?
    var lastSyncedAt: Date?
    var lastSyncErrorDescription: String?
    var bitcoinExternalReceiveIndex: Int
    var bitcoinChangeIndex: Int
    var bitcoinScannedExternalUpperBound: Int
    var bitcoinScannedChangeUpperBound: Int
    var bitcoinLastBlockHeight: Int?
    var bitcoinLastBlockHash: String?
    var bitcoinSpendableOutputs: [BitcoinSpendableOutput]
    var monadNextNonceHex: String?
    var monadLastBlockNumberHex: String?
    var sendState: WalletSendState
    var lastSendErrorDescription: String?

    var id: UUID { walletID }

    nonisolated init(
        walletID: UUID,
        receiveAddress: String? = nil,
        secondaryReceiveAddress: String? = nil,
        receiveAddressStatus: WalletReceiveAddressStatus = .unavailable,
        balanceStatus: WalletRuntimeSyncStatus = .unavailable,
        activityStatus: WalletRuntimeSyncStatus = .unavailable,
        balanceSnapshot: WalletBalanceSnapshot? = nil,
        onChainBalanceSnapshot: WalletBalanceSnapshot? = nil,
        lightningBalanceSnapshot: WalletBalanceSnapshot? = nil,
        activity: [WalletActivityRecord] = [],
        lightningStatus: WalletRuntimeSyncStatus = .unavailable,
        lightningActivity: [WalletActivityRecord] = [],
        lightningInvoiceRequest: String? = nil,
        lightningReceiveStatus: WalletReceiveAddressStatus = .unavailable,
        lightningLastErrorDescription: String? = nil,
        lastDerivedAt: Date? = nil,
        lastSyncedAt: Date? = nil,
        lastSyncErrorDescription: String? = nil,
        bitcoinExternalReceiveIndex: Int = 0,
        bitcoinChangeIndex: Int = 0,
        bitcoinScannedExternalUpperBound: Int = 0,
        bitcoinScannedChangeUpperBound: Int = 0,
        bitcoinLastBlockHeight: Int? = nil,
        bitcoinLastBlockHash: String? = nil,
        bitcoinSpendableOutputs: [BitcoinSpendableOutput] = [],
        monadNextNonceHex: String? = nil,
        monadLastBlockNumberHex: String? = nil,
        sendState: WalletSendState = .idle,
        lastSendErrorDescription: String? = nil
    ) {
        self.walletID = walletID
        self.receiveAddress = receiveAddress
        self.secondaryReceiveAddress = secondaryReceiveAddress
        self.receiveAddressStatus = receiveAddressStatus
        self.balanceStatus = balanceStatus
        self.activityStatus = activityStatus
        self.balanceSnapshot = balanceSnapshot
        self.onChainBalanceSnapshot = onChainBalanceSnapshot
        self.lightningBalanceSnapshot = lightningBalanceSnapshot
        self.activity = activity
        self.lightningStatus = lightningStatus
        self.lightningActivity = lightningActivity
        self.lightningInvoiceRequest = lightningInvoiceRequest
        self.lightningReceiveStatus = lightningReceiveStatus
        self.lightningLastErrorDescription = lightningLastErrorDescription
        self.lastDerivedAt = lastDerivedAt
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncErrorDescription = lastSyncErrorDescription
        self.bitcoinExternalReceiveIndex = bitcoinExternalReceiveIndex
        self.bitcoinChangeIndex = bitcoinChangeIndex
        self.bitcoinScannedExternalUpperBound = bitcoinScannedExternalUpperBound
        self.bitcoinScannedChangeUpperBound = bitcoinScannedChangeUpperBound
        self.bitcoinLastBlockHeight = bitcoinLastBlockHeight
        self.bitcoinLastBlockHash = bitcoinLastBlockHash
        self.bitcoinSpendableOutputs = bitcoinSpendableOutputs
        self.monadNextNonceHex = monadNextNonceHex
        self.monadLastBlockNumberHex = monadLastBlockNumberHex
        self.sendState = sendState
        self.lastSendErrorDescription = lastSendErrorDescription
    }

    private enum CodingKeys: String, CodingKey {
        case walletID
        case receiveAddress
        case secondaryReceiveAddress
        case receiveAddressStatus
        case balanceStatus
        case activityStatus
        case balanceSnapshot
        case onChainBalanceSnapshot
        case lightningBalanceSnapshot
        case activity
        case lightningStatus
        case lightningActivity
        case lightningInvoiceRequest
        case lightningReceiveStatus
        case lightningLastErrorDescription
        case lastDerivedAt
        case lastSyncedAt
        case lastSyncErrorDescription
        case bitcoinExternalReceiveIndex
        case bitcoinChangeIndex
        case bitcoinScannedExternalUpperBound
        case bitcoinScannedChangeUpperBound
        case bitcoinLastBlockHeight
        case bitcoinLastBlockHash
        case bitcoinSpendableOutputs
        case monadNextNonceHex
        case monadLastBlockNumberHex
        case sendState
        case lastSendErrorDescription
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        walletID = try container.decode(UUID.self, forKey: .walletID)
        receiveAddress = try container.decodeIfPresent(String.self, forKey: .receiveAddress)
        secondaryReceiveAddress = try container.decodeIfPresent(String.self, forKey: .secondaryReceiveAddress)
        receiveAddressStatus = try container.decodeIfPresent(WalletReceiveAddressStatus.self, forKey: .receiveAddressStatus) ?? .unavailable

        let rawBalanceStatus = try container.decodeIfPresent(String.self, forKey: .balanceStatus)
        balanceStatus = WalletRuntimeSyncStatus(legacyRawValue: rawBalanceStatus)
        let rawActivityStatus = try container.decodeIfPresent(String.self, forKey: .activityStatus)
        activityStatus = WalletRuntimeSyncStatus(legacyRawValue: rawActivityStatus)

        balanceSnapshot = try container.decodeIfPresent(WalletBalanceSnapshot.self, forKey: .balanceSnapshot)
        onChainBalanceSnapshot = try container.decodeIfPresent(WalletBalanceSnapshot.self, forKey: .onChainBalanceSnapshot)
        lightningBalanceSnapshot = try container.decodeIfPresent(WalletBalanceSnapshot.self, forKey: .lightningBalanceSnapshot)
        activity = try container.decodeIfPresent([WalletActivityRecord].self, forKey: .activity) ?? []
        let rawLightningStatus = try container.decodeIfPresent(String.self, forKey: .lightningStatus)
        lightningStatus = WalletRuntimeSyncStatus(legacyRawValue: rawLightningStatus)
        lightningActivity = try container.decodeIfPresent([WalletActivityRecord].self, forKey: .lightningActivity) ?? []
        lightningInvoiceRequest = try container.decodeIfPresent(String.self, forKey: .lightningInvoiceRequest)
        lightningReceiveStatus = try container.decodeIfPresent(WalletReceiveAddressStatus.self, forKey: .lightningReceiveStatus) ?? .unavailable
        lightningLastErrorDescription = try container.decodeIfPresent(String.self, forKey: .lightningLastErrorDescription)
        lastDerivedAt = try container.decodeIfPresent(Date.self, forKey: .lastDerivedAt)
        lastSyncedAt = try container.decodeIfPresent(Date.self, forKey: .lastSyncedAt)
        lastSyncErrorDescription = try container.decodeIfPresent(String.self, forKey: .lastSyncErrorDescription)
        bitcoinExternalReceiveIndex = try container.decodeIfPresent(Int.self, forKey: .bitcoinExternalReceiveIndex) ?? 0
        bitcoinChangeIndex = try container.decodeIfPresent(Int.self, forKey: .bitcoinChangeIndex) ?? 0
        bitcoinScannedExternalUpperBound = try container.decodeIfPresent(Int.self, forKey: .bitcoinScannedExternalUpperBound) ?? bitcoinExternalReceiveIndex
        bitcoinScannedChangeUpperBound = try container.decodeIfPresent(Int.self, forKey: .bitcoinScannedChangeUpperBound) ?? bitcoinChangeIndex
        bitcoinLastBlockHeight = try container.decodeIfPresent(Int.self, forKey: .bitcoinLastBlockHeight)
        bitcoinLastBlockHash = try container.decodeIfPresent(String.self, forKey: .bitcoinLastBlockHash)
        bitcoinSpendableOutputs = try container.decodeIfPresent([BitcoinSpendableOutput].self, forKey: .bitcoinSpendableOutputs) ?? []
        monadNextNonceHex = try container.decodeIfPresent(String.self, forKey: .monadNextNonceHex)
        monadLastBlockNumberHex = try container.decodeIfPresent(String.self, forKey: .monadLastBlockNumberHex)
        sendState = try container.decodeIfPresent(WalletSendState.self, forKey: .sendState) ?? .idle
        lastSendErrorDescription = try container.decodeIfPresent(String.self, forKey: .lastSendErrorDescription)
    }
}

extension WalletRuntimeStateRecord {
    func withWalletID(_ walletID: UUID) -> WalletRuntimeStateRecord {
        WalletRuntimeStateRecord(
            walletID: walletID,
            receiveAddress: receiveAddress,
            secondaryReceiveAddress: secondaryReceiveAddress,
            receiveAddressStatus: receiveAddressStatus,
            balanceStatus: balanceStatus,
            activityStatus: activityStatus,
            balanceSnapshot: balanceSnapshot,
            onChainBalanceSnapshot: onChainBalanceSnapshot,
            lightningBalanceSnapshot: lightningBalanceSnapshot,
            activity: activity,
            lightningStatus: lightningStatus,
            lightningActivity: lightningActivity,
            lightningInvoiceRequest: lightningInvoiceRequest,
            lightningReceiveStatus: lightningReceiveStatus,
            lightningLastErrorDescription: lightningLastErrorDescription,
            lastDerivedAt: lastDerivedAt,
            lastSyncedAt: lastSyncedAt,
            lastSyncErrorDescription: lastSyncErrorDescription,
            bitcoinExternalReceiveIndex: bitcoinExternalReceiveIndex,
            bitcoinChangeIndex: bitcoinChangeIndex,
            bitcoinScannedExternalUpperBound: bitcoinScannedExternalUpperBound,
            bitcoinScannedChangeUpperBound: bitcoinScannedChangeUpperBound,
            bitcoinLastBlockHeight: bitcoinLastBlockHeight,
            bitcoinLastBlockHash: bitcoinLastBlockHash,
            bitcoinSpendableOutputs: bitcoinSpendableOutputs,
            monadNextNonceHex: monadNextNonceHex,
            monadLastBlockNumberHex: monadLastBlockNumberHex,
            sendState: sendState,
            lastSendErrorDescription: lastSendErrorDescription
        )
    }
}

struct MarketSpotPriceQuote: Codable, Hashable, Sendable {
    var chain: WalletChain
    var usdPrice: Double
    var usd24hChangePercentage: Double?
    var updatedAt: Date
}

struct HistoricalPricePoint: Identifiable, Codable, Hashable, Sendable {
    var timestamp: Date
    var usdPrice: Double

    var id: Date { timestamp }
}

struct PortfolioValuePoint: Identifiable, Codable, Hashable, Sendable {
    var timestamp: Date
    var valueUSD: Double

    var id: Date { timestamp }
}

struct WalletValueSeries: Identifiable, Codable, Hashable, Sendable {
    var walletID: UUID
    var walletName: String
    var chain: WalletChain
    var network: WalletNetwork
    var points: [PortfolioValuePoint]
    var currentValueUSD: Double
    var currentBalanceDisplay: String
    var isPartialHistory: Bool
    var latestPriceQuote: MarketSpotPriceQuote?

    var id: UUID { walletID }
}

struct PortfolioSlice: Identifiable, Codable, Hashable, Sendable {
    var walletID: UUID
    var walletName: String
    var chain: WalletChain
    var currentValueUSD: Double
    var currentBalanceDisplay: String

    var id: UUID { walletID }
}

struct PortfolioSnapshot: Codable, Hashable, Sendable {
    var range: ChartRange
    var totalValueUSD: Double
    var total24hChangePercentage: Double?
    var slices: [PortfolioSlice]
    var totalSeries: [PortfolioValuePoint]
    var walletSeries: [WalletValueSeries]
    var updatedAt: Date
}

struct LocalAppSnapshot: Codable, Hashable, Sendable {
    var metadata: WalletMetadataSnapshot
    var runtimeStates: [WalletRuntimeStateRecord]

    init(
        metadata: WalletMetadataSnapshot = WalletMetadataSnapshot(),
        runtimeStates: [WalletRuntimeStateRecord] = []
    ) {
        self.metadata = metadata
        self.runtimeStates = runtimeStates
    }

    private enum CodingKeys: String, CodingKey {
        case metadata
        case runtimeStates
        case stubCaches
    }

    nonisolated init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        metadata = try container.decodeIfPresent(WalletMetadataSnapshot.self, forKey: .metadata) ?? WalletMetadataSnapshot()
        runtimeStates = try container.decodeIfPresent([WalletRuntimeStateRecord].self, forKey: .runtimeStates) ?? []

        // Preserve metadata when upgrading from the earlier stub-based snapshot shape.
        _ = try container.decodeIfPresent([LegacyWalletStubCacheRecord].self, forKey: .stubCaches)
    }

    nonisolated func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(metadata, forKey: .metadata)
        try container.encode(runtimeStates, forKey: .runtimeStates)
    }
}

extension WalletMetadataSnapshot {
    nonisolated func merged(with remote: WalletMetadataSnapshot) -> WalletMetadataSnapshot {
        WalletMetadataSnapshot(
            groups: mergeGroups(local: groups, remote: remote.groups),
            wallets: mergeWallets(local: wallets, remote: remote.wallets),
            selection: selection.modifiedAt >= remote.selection.modifiedAt ? selection : remote.selection
        )
    }

    private nonisolated func mergeGroups(
        local: [CustodyGroupRecord],
        remote: [CustodyGroupRecord]
    ) -> [CustodyGroupRecord] {
        var resolved = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })

        for record in remote {
            guard let existing = resolved[record.id] else {
                resolved[record.id] = record
                continue
            }

            if record.modifiedAt >= existing.modifiedAt {
                resolved[record.id] = record
            }
        }

        return resolved.values.sorted { $0.createdAt < $1.createdAt }
    }

    private nonisolated func mergeWallets(
        local: [WalletEntryRecord],
        remote: [WalletEntryRecord]
    ) -> [WalletEntryRecord] {
        var resolved = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })

        for record in remote {
            guard let existing = resolved[record.id] else {
                resolved[record.id] = record
                continue
            }

            if record.modifiedAt >= existing.modifiedAt {
                resolved[record.id] = record
            }
        }

        return resolved.values.sorted { $0.createdAt < $1.createdAt }
    }
}

extension LocalAppSnapshot {
    nonisolated static let empty = LocalAppSnapshot()
}

extension WalletEntryRecord {
    nonisolated var capabilityLabel: String {
        if isWatchOnly {
            return "Watch-only"
        }
        if requiresHardwareSigner {
            return "Hardware"
        }
        if provisioningState == .importedBacked {
            return network == .mainnet ? "Imported" : "Imported Test"
        }
        if provisioningState == .seedBacked {
            return network == .mainnet ? "Live" : "Live Test"
        }
        if supportsSigning {
            return "Ready"
        }
        return "Stub"
    }

    nonisolated var isLiveProvisioned: Bool {
        switch provisioningState {
        case .seedBacked, .importedBacked, .hardwareWatchOnly:
            return true
        case .stub:
            return false
        }
    }
}

private struct LegacyWalletStubCacheRecord: Codable, Hashable, Sendable {
    let walletID: UUID
}
