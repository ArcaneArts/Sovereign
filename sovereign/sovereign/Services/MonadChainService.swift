//
//  MonadChainService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation
import WalletKit

protocol MonadChainServicing: Sendable {
    func refreshState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService
    ) async throws -> WalletRuntimeStateRecord

    func prepareSend(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendQuote

    func send(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendResult
}

enum MonadChainError: LocalizedError {
    case invalidRecipient
    case insufficientFunds
    case gasEstimationFailed
    case signingFailed
    case invalidPreparedTransaction

    var errorDescription: String? {
        switch self {
        case .invalidRecipient:
            return "The Monad address is invalid."
        case .insufficientFunds:
            return "There are not enough MON to cover the send and gas."
        case .gasEstimationFailed:
            return "Gas estimation failed."
        case .signingFailed:
            return "The Monad transaction could not be signed."
        case .invalidPreparedTransaction:
            return "The Monad transaction could not be prepared."
        }
    }
}

actor LiveMonadChainService: MonadChainServicing {
    private let configuration: MonadRPCConfiguration
    private let historyConfiguration: MonadHistoryProviderConfiguration
    private let session: URLSession

    init(
        configuration: MonadRPCConfiguration,
        historyConfiguration: MonadHistoryProviderConfiguration,
        session: URLSession = .shared
    ) {
        self.configuration = configuration
        self.historyConfiguration = historyConfiguration
        self.session = session
    }

    func refreshState(
        wallet: WalletEntryRecord,
        cachedState: WalletRuntimeStateRecord?,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService
    ) async throws -> WalletRuntimeStateRecord {
        let account = try deriveAccount(
            secretMaterial: secretMaterial,
            wallet: wallet,
            derivationService: derivationService
        )
        let balanceHex = try await rpc("eth_getBalance", params: [.string(account.address), .string("latest")], network: wallet.network)
        let nonceHex = try await rpc("eth_getTransactionCount", params: [.string(account.address), .string("pending")], network: wallet.network)
        let blockHex = try await rpc("eth_blockNumber", params: [], network: wallet.network)

        let balanceAtomic = ChainAmount.decimalString(fromHexString: balanceHex)
        let balanceSnapshot = WalletBalanceSnapshot(
            confirmedAtomic: balanceAtomic,
            pendingAtomic: "0",
            assetSymbol: wallet.chain.assetSymbol,
            updatedAt: .now
        )

        let historyResult = try? await fetchHistory(address: account.address, network: wallet.network)
        let activityStatus: WalletRuntimeSyncStatus
        let activity: [WalletActivityRecord]
        if let historyResult {
            activityStatus = .synced
            activity = historyResult
        } else if historyBaseURL(for: wallet.network) != nil {
            activityStatus = .historyUnavailable
            activity = []
        } else {
            activityStatus = .historyUnavailable
            activity = []
        }

        return WalletRuntimeStateRecord(
            walletID: wallet.id,
            receiveAddress: account.address,
            secondaryReceiveAddress: nil,
            receiveAddressStatus: .ready,
            balanceStatus: .synced,
            activityStatus: activityStatus,
            balanceSnapshot: balanceSnapshot,
            activity: activity,
            lastDerivedAt: .now,
            lastSyncedAt: .now,
            lastSyncErrorDescription: nil,
            bitcoinExternalReceiveIndex: cachedState?.bitcoinExternalReceiveIndex ?? 0,
            bitcoinChangeIndex: cachedState?.bitcoinChangeIndex ?? 0,
            bitcoinScannedExternalUpperBound: cachedState?.bitcoinScannedExternalUpperBound ?? 0,
            bitcoinScannedChangeUpperBound: cachedState?.bitcoinScannedChangeUpperBound ?? 0,
            bitcoinLastBlockHeight: cachedState?.bitcoinLastBlockHeight,
            bitcoinLastBlockHash: cachedState?.bitcoinLastBlockHash,
            bitcoinSpendableOutputs: cachedState?.bitcoinSpendableOutputs ?? [],
            monadNextNonceHex: nonceHex,
            monadLastBlockNumberHex: blockHex,
            sendState: .idle,
            lastSendErrorDescription: nil
        )
    }

    func prepareSend(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendQuote {
        let prepared = try await prepareTransaction(
            wallet: wallet,
            runtimeState: runtimeState,
            secretMaterial: secretMaterial,
            derivationService: derivationService,
            recipient: recipient,
            amountAtomic: amountAtomic,
            useMaxAmount: useMaxAmount,
            feeTier: feeTier
        )

        return prepared.quote
    }

    func send(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> WalletSendResult {
        let prepared = try await prepareTransaction(
            wallet: wallet,
            runtimeState: runtimeState,
            secretMaterial: secretMaterial,
            derivationService: derivationService,
            recipient: recipient,
            amountAtomic: amountAtomic,
            useMaxAmount: useMaxAmount,
            feeTier: feeTier
        )

        let txid = try await rpc("eth_sendRawTransaction", params: [.string(prepared.rawTransactionHex)], network: wallet.network)
        let activity = WalletActivityRecord(
            txid: txid,
            direction: .outgoing,
            status: .pending,
            amountAtomic: prepared.quote.amountAtomic,
            counterparty: prepared.quote.recipient,
            timestamp: .now,
            subtitle: "Pending broadcast"
        )

        return WalletSendResult(txid: txid, quote: prepared.quote, activityRecord: activity)
    }

    private func prepareTransaction(
        wallet: WalletEntryRecord,
        runtimeState: WalletRuntimeStateRecord,
        secretMaterial: WalletSecretMaterial,
        derivationService: InternalWalletDerivationService,
        recipient: String,
        amountAtomic: String?,
        useMaxAmount: Bool,
        feeTier: SendFeeTier
    ) async throws -> PreparedMonadTransaction {
        let account = try deriveAccount(
            secretMaterial: secretMaterial,
            wallet: wallet,
            derivationService: derivationService
        )
        let normalizedRecipient = try validateAddress(recipient)
        let balanceAtomic = runtimeState.balanceSnapshot?.confirmedAtomic ?? "0"
        let nonceHex: String
        if let existingNonce = runtimeState.monadNextNonceHex {
            nonceHex = existingNonce
        } else {
            nonceHex = try await rpc(
                "eth_getTransactionCount",
                params: [.string(account.address), .string("pending")],
                network: wallet.network
            )
        }

        let priorityFeeHex: String
        if let suggested = try? await rpc("eth_maxPriorityFeePerGas", params: [], network: wallet.network) {
            priorityFeeHex = suggested
        } else {
            priorityFeeHex = try await rpc("eth_gasPrice", params: [], network: wallet.network)
        }
        let latestBlock = try await rpcObject(
            "eth_getBlockByNumber",
            params: [.string("latest"), .bool(false)],
            network: wallet.network
        )
        let baseFeeHex = latestBlock["baseFeePerGas"]?.stringValue ?? priorityFeeHex

        let priorityFeeDecimal = ChainAmount.decimalString(fromHexString: priorityFeeHex)
        let baseFeeDecimal = ChainAmount.decimalString(fromHexString: baseFeeHex)
        let maxPriorityFee = adjustFee(decimal: priorityFeeDecimal, tier: feeTier)
        let maxFeePerGas = ChainAmount.addAtomic(adjustFee(decimal: baseFeeDecimal, tier: feeTier), maxPriorityFee)

        let placeholderValue = useMaxAmount ? "0x0" : ChainAmount.hexString(fromDecimalString: amountAtomic ?? "0")
        let gasLimitHex = try await rpc(
            "eth_estimateGas",
            params: [
                .object([
                    "from": .string(account.address),
                    "to": .string(normalizedRecipient),
                    "value": .string(placeholderValue),
                    "data": .string("0x"),
                ])
            ],
            network: wallet.network
        )
        let gasLimitDecimal = ChainAmount.decimalString(fromHexString: gasLimitHex)
        let feeAtomic = multiply(decimal: maxFeePerGas, by: gasLimitDecimal)

        let requestedAmountAtomic: String
        if useMaxAmount {
            requestedAmountAtomic = try ChainAmount.subtractAtomic(balanceAtomic, feeAtomic)
        } else if let amountAtomic {
            requestedAmountAtomic = ChainAmount.normalizedAtomic(amountAtomic)
        } else {
            throw MonadChainError.invalidPreparedTransaction
        }

        guard ChainAmount.compareAtomic(requestedAmountAtomic, "0") == .orderedDescending else {
            throw MonadChainError.insufficientFunds
        }

        let totalAtomic = ChainAmount.addAtomic(requestedAmountAtomic, feeAtomic)
        guard ChainAmount.compareAtomic(balanceAtomic, totalAtomic) != .orderedAscending else {
            throw MonadChainError.insufficientFunds
        }

        let chainIDDecimal = chainIDDecimalString(for: wallet.network)
        let rawTransactionHex = try signTransaction(
            chainIDDecimal: chainIDDecimal,
            nonceDecimal: ChainAmount.decimalString(fromHexString: nonceHex),
            maxPriorityFeePerGasDecimal: maxPriorityFee,
            maxFeePerGasDecimal: maxFeePerGas,
            gasLimitDecimal: gasLimitDecimal,
            toAddress: normalizedRecipient,
            valueDecimal: requestedAmountAtomic,
            privateKey: account.privateKey
        )

        return PreparedMonadTransaction(
            rawTransactionHex: rawTransactionHex,
            quote: WalletSendQuote(
                recipient: normalizedRecipient,
                amountAtomic: requestedAmountAtomic,
                feeAtomic: feeAtomic,
                totalAtomic: totalAtomic
            )
        )
    }

    private func deriveAccount(
        secretMaterial: WalletSecretMaterial,
        wallet: WalletEntryRecord,
        derivationService: InternalWalletDerivationService
    ) throws -> DerivedMonadAccount {
        switch secretMaterial {
        case let .mnemonicPhrase(mnemonicPhrase):
            return try derivationService.deriveMonadAccount(
                mnemonicPhrase: mnemonicPhrase,
                accountIndex: wallet.accountIndex ?? 0
            )
        case let .importedSecret(importedSecret):
            return try derivationService.deriveImportedMonadAccount(privateKeyHex: importedSecret)
        case .hardwarePublicAccount:
            throw MonadChainError.signingFailed
        }
    }

    private func signTransaction(
        chainIDDecimal: String,
        nonceDecimal: String,
        maxPriorityFeePerGasDecimal: String,
        maxFeePerGasDecimal: String,
        gasLimitDecimal: String,
        toAddress: String,
        valueDecimal: String,
        privateKey: Data
    ) throws -> String {
        let toBytes = try Data(hexString: String(toAddress.dropFirst(2)))
        let unsignedFields: [MonadRLPItem] = [
            .bytes(evmQuantityData(fromDecimalString: chainIDDecimal)),
            .bytes(evmQuantityData(fromDecimalString: nonceDecimal)),
            .bytes(evmQuantityData(fromDecimalString: maxPriorityFeePerGasDecimal)),
            .bytes(evmQuantityData(fromDecimalString: maxFeePerGasDecimal)),
            .bytes(evmQuantityData(fromDecimalString: gasLimitDecimal)),
            .bytes(toBytes),
            .bytes(evmQuantityData(fromDecimalString: valueDecimal)),
            .bytes(Data()),
            .list([]),
        ]

        let sighashPayload = Data([0x02]) + MonadRLP.encode(.list(unsignedFields))
        let messageHash = sighashPayload.keccak256
        let signature = try MonadSigner.sign(messageHash: messageHash, privateKey: privateKey)
        let signedFields = unsignedFields + [
            .bytes(evmQuantityData(fromDecimalString: String(signature.yParity))),
            .bytes(Data(signature.r)),
            .bytes(Data(signature.s)),
        ]
        return "0x" + (Data([0x02]) + MonadRLP.encode(.list(signedFields))).hexString
    }

    private func evmQuantityData(fromDecimalString value: String) -> Data {
        let normalized = ChainAmount.normalizedAtomic(value)
        guard normalized != "0" else { return Data() }
        return ChainAmount.data(fromDecimalString: normalized)
    }

    private func fetchHistory(address: String, network: WalletNetwork) async throws -> [WalletActivityRecord] {
        guard let baseURL = historyBaseURL(for: network) else {
            return []
        }

        var request = URLRequest(url: baseURL.appending(path: "addresses/\(address)/transactions"))
        if let apiKey = historyConfiguration.apiKey, !apiKey.isEmpty {
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        }

        let (data, _) = try await session.data(for: request)
        let response = try JSONDecoder().decode(BlockscoutAddressTransactionsResponse.self, from: data)
        return response.items.map { item in
            let direction: WalletActivityDirection
            if item.from?.lowercased() == address.lowercased() && item.to?.lowercased() == address.lowercased() {
                direction = .selfTransfer
            } else if item.from?.lowercased() == address.lowercased() {
                direction = .outgoing
            } else {
                direction = .incoming
            }
            return WalletActivityRecord(
                txid: item.hash,
                direction: direction,
                status: item.status == "ok" ? .confirmed : .pending,
                amountAtomic: item.value.flatMap { ChainAmount.decimalString(fromHexString: $0) },
                counterparty: direction == .outgoing ? item.to : item.from,
                timestamp: item.timestamp,
                subtitle: item.status == "ok" ? "Confirmed" : "Pending"
            )
        }
    }

    private func validateAddress(_ address: String) throws -> String {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard
            trimmed.hasPrefix("0x"),
            trimmed.count == 42,
            trimmed.dropFirst(2).allSatisfy({ $0.isHexDigit })
        else {
            throw MonadChainError.invalidRecipient
        }
        return trimmed
    }

    private func adjustFee(decimal: String, tier: SendFeeTier) -> String {
        switch tier {
        case .economy:
            return decimal
        case .standard:
            return ChainAmount.multiplyAtomic(decimal, by: 2)
        case .priority:
            return ChainAmount.multiplyAtomic(decimal, by: 3)
        }
    }

    private func multiply(decimal lhs: String, by rhs: String) -> String {
        let normalizedRHS = ChainAmount.normalizedAtomic(rhs)
        guard normalizedRHS != "0" else { return "0" }
        var result = "0"
        for (offset, digitCharacter) in normalizedRHS.reversed().enumerated() {
            let digit = Int(String(digitCharacter)) ?? 0
            guard digit > 0 else { continue }
            var partial = ChainAmount.multiplyAtomic(lhs, by: digit)
            if offset > 0 {
                partial += String(repeating: "0", count: offset)
            }
            result = ChainAmount.addAtomic(result, partial)
        }
        return ChainAmount.normalizedAtomic(result)
    }

    private func chainIDDecimalString(for network: WalletNetwork) -> String {
        switch network {
        case .mainnet:
            return String(configuration.mainnetChainID)
        case .testnet:
            return String(configuration.testnetChainID ?? configuration.mainnetChainID)
        }
    }

    private func rpc(
        _ method: String,
        params: [RPCParameter],
        network: WalletNetwork
    ) async throws -> String {
        let response = try await rpcResponse(method, params: params, network: network)
        return response.result?.stringValue ?? "0x0"
    }

    private func rpcObject(
        _ method: String,
        params: [RPCParameter],
        network: WalletNetwork
    ) async throws -> [String: JSONValue] {
        let response = try await rpcResponse(method, params: params, network: network)
        return response.result?.objectValue ?? [:]
    }

    private func rpcResponse(
        _ method: String,
        params: [RPCParameter],
        network: WalletNetwork
    ) async throws -> RPCResponse {
        var request = URLRequest(url: rpcURL(for: network))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload = RPCRequest(id: 1, method: method, params: params.map(\.value))
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, _) = try await session.data(for: request)
        let response = try JSONDecoder().decode(RPCResponse.self, from: data)
        if let error = response.error {
            throw NSError(domain: "MonadRPC", code: error.code, userInfo: [NSLocalizedDescriptionKey: error.message])
        }
        return response
    }

    private func rpcURL(for network: WalletNetwork) -> URL {
        switch network {
        case .mainnet:
            return configuration.mainnetURL
        case .testnet:
            return configuration.testnetURL ?? configuration.mainnetURL
        }
    }

    private func historyBaseURL(for network: WalletNetwork) -> URL? {
        switch network {
        case .mainnet:
            return historyConfiguration.mainnetBaseURL
        case .testnet:
            return historyConfiguration.testnetBaseURL
        }
    }
}

private struct PreparedMonadTransaction {
    let rawTransactionHex: String
    let quote: WalletSendQuote
}

private enum MonadSigner {
    struct SignatureParts {
        let r: [UInt8]
        let s: [UInt8]
        let yParity: Int
    }

    static func sign(messageHash: Data, privateKey: Data) throws -> SignatureParts {
        guard
            privateKey.count == 32,
            messageHash.count == 32,
            let context = secp256k1_context_create(UInt32(SECP256K1_CONTEXT_SIGN))
        else {
            throw MonadChainError.signingFailed
        }

        defer { secp256k1_context_destroy(context) }

        var signature = secp256k1_ecdsa_recoverable_signature()
        let signed = privateKey.withUnsafeBytes { privateBytes in
            messageHash.withUnsafeBytes { hashBytes in
                secp256k1_ecdsa_sign_recoverable(
                    context,
                    &signature,
                    hashBytes.bindMemory(to: UInt8.self).baseAddress!,
                    privateBytes.bindMemory(to: UInt8.self).baseAddress!,
                    nil,
                    nil
                )
            }
        }
        guard signed == 1 else {
            throw MonadChainError.signingFailed
        }

        var compact = [UInt8](repeating: 0, count: 64)
        var recoveryID: Int32 = 0
        let serialized = secp256k1_ecdsa_recoverable_signature_serialize_compact(
            context,
            &compact,
            &recoveryID,
            &signature
        )
        guard serialized == 1 else {
            throw MonadChainError.signingFailed
        }

        return SignatureParts(
            r: Array(compact[0..<32]),
            s: Array(compact[32..<64]),
            yParity: Int(recoveryID)
        )
    }
}

private struct RPCRequest: Encodable {
    let jsonrpc = "2.0"
    let id: Int
    let method: String
    let params: [JSONValue]
}

private struct RPCResponse: Decodable {
    let result: JSONValue?
    let error: RPCError?
}

private struct RPCError: Decodable {
    let code: Int
    let message: String
}

private enum RPCParameter: Sendable {
    case string(String)
    case object([String: RPCParameter])
    case array([RPCParameter])
    case bool(Bool)

    var value: JSONValue {
        switch self {
        case let .string(value):
            return .string(value)
        case let .object(value):
            return .object(value.mapValues(\.value))
        case let .array(value):
            return .array(value.map(\.value))
        case let .bool(value):
            return .bool(value)
        }
    }
}

private enum JSONValue: Codable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value):
            try container.encode(value)
        case let .number(value):
            try container.encode(value)
        case let .bool(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }

    var stringValue: String? {
        if case let .string(value) = self {
            return value
        }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case let .object(value) = self {
            return value
        }
        return nil
    }
}

private struct BlockscoutAddressTransactionsResponse: Decodable {
    let items: [BlockscoutAddressTransaction]
}

private struct BlockscoutAddressTransaction: Decodable {
    let hash: String
    let from: String?
    let to: String?
    let value: String?
    let status: String
    let timestamp: Date?

    private enum CodingKeys: String, CodingKey {
        case hash
        case from
        case to
        case value
        case status
        case timestamp = "timestamp"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hash = try container.decode(String.self, forKey: .hash)
        from = try container.decodeIfPresent(String.self, forKey: .from)
        to = try container.decodeIfPresent(String.self, forKey: .to)
        value = try container.decodeIfPresent(String.self, forKey: .value)
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "pending"
        if let isoDate = try container.decodeIfPresent(String.self, forKey: .timestamp) {
            timestamp = ISO8601DateFormatter().date(from: isoDate)
        } else {
            timestamp = nil
        }
    }
}

enum MonadRLPItem {
    case bytes(Data)
    case list([MonadRLPItem])
}

enum MonadRLP {
    static func encode(_ item: MonadRLPItem) -> Data {
        switch item {
        case let .bytes(value):
            return encodeBytes(value)
        case let .list(values):
            let payload = values.reduce(into: Data()) { $0.append(encode($1)) }
            return prefix(offset: 0xc0, payload: payload)
        }
    }

    private static func encodeBytes(_ value: Data) -> Data {
        if value.count == 1, let byte = value.first, byte < 0x80 {
            return value
        }
        return prefix(offset: 0x80, payload: value)
    }

    private static func prefix(offset: UInt8, payload: Data) -> Data {
        if payload.count <= 55 {
            return Data([offset + UInt8(payload.count)]) + payload
        }
        let lengthData = lengthBytes(payload.count)
        return Data([offset + 55 + UInt8(lengthData.count)]) + lengthData + payload
    }

    private static func lengthBytes(_ value: Int) -> Data {
        var current = value
        var bytes: [UInt8] = []
        repeat {
            bytes.insert(UInt8(current & 0xff), at: 0)
            current >>= 8
        } while current > 0
        return Data(bytes)
    }
}
