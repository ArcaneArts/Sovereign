//
//  InternalWalletDerivationService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CryptoKit
import Foundation
import WalletKit

enum InternalSeedSourceMode: String, CaseIterable, Identifiable, Sendable {
    case createNew
    case importPhrase
    case combineShares

    var id: String { rawValue }

    var title: String {
        switch self {
        case .createNew:
            return "Create new phrase"
        case .importPhrase:
            return "Import phrase"
        case .combineShares:
            return "Combine shares"
        }
    }
}

enum InternalWalletDerivationError: LocalizedError {
    case invalidMnemonic
    case invalidBitcoinKey
    case unsupportedBitcoinImportFormat
    case invalidImportedMonadKey
    case taprootTweakFailed
    case addressEncodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidMnemonic:
            return "The recovery phrase is invalid."
        case .invalidBitcoinKey:
            return "The derived Bitcoin key could not be used."
        case .unsupportedBitcoinImportFormat:
            return "Enter a compressed WIF private key for this Bitcoin network."
        case .invalidImportedMonadKey:
            return "Enter a valid 32-byte hex private key."
        case .taprootTweakFailed:
            return "The Taproot receive address could not be generated."
        case .addressEncodingFailed:
            return "The receive address could not be encoded."
        }
    }
}

struct DerivedWalletMetadata: Sendable {
    let activeTemplate: WalletDerivationTemplate
    let primaryReceiveAddress: String
    let secondaryTemplate: WalletDerivationTemplate?
    let secondaryReceiveAddress: String?
}

struct DerivedBitcoinKeyMaterial: Sendable {
    let accountIndex: Int
    let branch: Int
    let index: Int
    let address: String
    let privateKey: Data
    let compressedPublicKey: Data
    let publicKeyHash: Data
    let scriptPubKey: Data
}

struct DerivedMonadAccount: Sendable {
    let accountIndex: Int
    let address: String
    let privateKey: Data
}

struct InternalWalletDerivationService: Sendable {
    nonisolated func generateMnemonicPhrase() throws -> String {
        try Mnemonic(strength: .weakest, in: .english).phrase
    }

    nonisolated func validateMnemonicPhrase(_ phrase: String) -> Bool {
        let words = normalizedMnemonicWords(from: phrase)
        guard words.count == 12 || words.count == 24 else {
            return false
        }

        let vocabulary = MnemonicWordList_English
        let indexes = words.compactMap { vocabulary.firstIndex(of: $0) }
        guard indexes.count == words.count else {
            return false
        }

        let bitString = indexes.map { String($0, radix: 2).leftPadded(to: 11) }.joined()
        let checksumLength = bitString.count / 33
        let entropyLength = bitString.count - checksumLength

        guard entropyLength % 8 == 0 else {
            return false
        }

        let entropyBits = String(bitString.prefix(entropyLength))
        let checksumBits = String(bitString.suffix(checksumLength))
        guard let entropy = Data(binaryString: entropyBits) else {
            return false
        }

        let digest = SHA256.hash(data: entropy)
        let digestBits = Data(digest).binaryString
        return checksumBits == String(digestBits.prefix(checksumLength))
    }

    nonisolated func normalizedMnemonicPhrase(_ phrase: String) -> String {
        normalizedMnemonicWords(from: phrase).joined(separator: " ")
    }

    nonisolated func validateImportedBitcoinWIF(_ wif: String, network: WalletNetwork) -> Bool {
        (try? deriveImportedBitcoinKeyMaterial(wif: wif, network: network)) != nil
    }

    nonisolated func validateImportedMonadPrivateKey(_ privateKey: String) -> Bool {
        (try? normalizeImportedMonadPrivateKey(privateKey)) != nil
    }

    nonisolated func deriveWalletMetadata(
        mnemonicPhrase: String,
        chain: WalletChain,
        accountIndex: Int,
        network: WalletNetwork = .mainnet
    ) throws -> DerivedWalletMetadata {
        guard validateMnemonicPhrase(mnemonicPhrase) else {
            throw InternalWalletDerivationError.invalidMnemonic
        }

        switch chain {
        case .bitcoin:
            let bip84 = try deriveBitcoinKeyMaterial(
                mnemonicPhrase: mnemonicPhrase,
                network: network,
                accountIndex: accountIndex,
                branch: 0,
                index: 0
            )
            return DerivedWalletMetadata(
                activeTemplate: .bitcoinBIP84,
                primaryReceiveAddress: bip84.address,
                // Keep wallet creation on the stable BIP84 path for now.
                // The companion BIP86 route is deferred until the Taproot helper
                // is stable enough to avoid taking down the entire create flow.
                secondaryTemplate: nil,
                secondaryReceiveAddress: nil
            )
        case .monad:
            return DerivedWalletMetadata(
                activeTemplate: .monadEvm,
                primaryReceiveAddress: try deriveMonadAccount(
                    mnemonicPhrase: mnemonicPhrase,
                    accountIndex: accountIndex
                ).address,
                secondaryTemplate: nil,
                secondaryReceiveAddress: nil
            )
        }
    }

    nonisolated func deriveBitcoinKeyMaterial(
        mnemonicPhrase: String,
        network: WalletNetwork,
        accountIndex: Int,
        branch: Int,
        index: Int
    ) throws -> DerivedBitcoinKeyMaterial {
        let rootKey = try rootKey(for: mnemonicPhrase, network: network)
        let leafKey = try rootKey
            .privateKey(atIndex: .hardened(84))
            .privateKey(atIndex: .hardened(network.bitcoinCoinType))
            .privateKey(atIndex: .hardened(UInt32(accountIndex)))
            .privateKey(atIndex: .normal(UInt32(branch)))
            .privateKey(atIndex: .normal(UInt32(index)))

        let privateKey = Data(leafKey.key.dropFirst())
        let compressedPublicKey = try leafKey.publicKey().key
        let publicKeyHash = try DefaultKeyDerivator.hash160(data: compressedPublicKey).get()
        let scriptPubKey = Data([0x00, 0x14]) + publicKeyHash
        let address = try Bech32SegwitAddressEncoder.encode(
            hrp: network.bitcoinHRP,
            witnessVersion: 0,
            program: publicKeyHash
        )

        return DerivedBitcoinKeyMaterial(
            accountIndex: accountIndex,
            branch: branch,
            index: index,
            address: address,
            privateKey: privateKey,
            compressedPublicKey: compressedPublicKey,
            publicKeyHash: publicKeyHash,
            scriptPubKey: scriptPubKey
        )
    }

    nonisolated func deriveMonadAccount(
        mnemonicPhrase: String,
        accountIndex: Int
    ) throws -> DerivedMonadAccount {
        let rootKey = try rootKey(for: mnemonicPhrase, network: .mainnet)
        let leafKey = try rootKey
            .privateKey(atIndex: .hardened(44))
            .privateKey(atIndex: .hardened(60))
            .privateKey(atIndex: .hardened(UInt32(accountIndex)))
            .privateKey(atIndex: .normal(0))
            .privateKey(atIndex: .normal(0))

        let privateKey = Data(leafKey.key.dropFirst())
        let publicKey = try DefaultKeyDerivator
            .secp256k_1(data: privateKey, compressed: false)
            .get()

        return DerivedMonadAccount(
            accountIndex: accountIndex,
            address: "0x" + publicKey.dropFirst().keccak256.suffix(20).hexString.lowercased(),
            privateKey: privateKey
        )
    }

    nonisolated func deriveImportedBitcoinKeyMaterial(
        wif: String,
        network: WalletNetwork
    ) throws -> DerivedBitcoinKeyMaterial {
        let normalizedWIF = wif.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let payload = Base58Check.decode(normalizedWIF), payload.count == 34 else {
            throw InternalWalletDerivationError.unsupportedBitcoinImportFormat
        }

        let expectedVersion: UInt8 = switch network {
        case .mainnet: 0x80
        case .testnet: 0xef
        }

        guard
            payload.first == expectedVersion,
            payload.last == 0x01
        else {
            throw InternalWalletDerivationError.unsupportedBitcoinImportFormat
        }

        let privateKey = Data(payload.dropFirst().dropLast())
        guard privateKey.count == 32 else {
            throw InternalWalletDerivationError.invalidBitcoinKey
        }

        let compressedPublicKey = try DefaultKeyDerivator.secp256k_1(data: privateKey, compressed: true).get()
        let publicKeyHash = try DefaultKeyDerivator.hash160(data: compressedPublicKey).get()
        let scriptPubKey = Data([0x00, 0x14]) + publicKeyHash
        let address = try Bech32SegwitAddressEncoder.encode(
            hrp: network.bitcoinHRP,
            witnessVersion: 0,
            program: publicKeyHash
        )

        return DerivedBitcoinKeyMaterial(
            accountIndex: 0,
            branch: 0,
            index: 0,
            address: address,
            privateKey: privateKey,
            compressedPublicKey: compressedPublicKey,
            publicKeyHash: publicKeyHash,
            scriptPubKey: scriptPubKey
        )
    }

    nonisolated func deriveImportedMonadAccount(
        privateKeyHex: String
    ) throws -> DerivedMonadAccount {
        let privateKey = try normalizeImportedMonadPrivateKey(privateKeyHex)
        let publicKey = try DefaultKeyDerivator
            .secp256k_1(data: privateKey, compressed: false)
            .get()

        return DerivedMonadAccount(
            accountIndex: 0,
            address: "0x" + publicKey.dropFirst().keccak256.suffix(20).hexString.lowercased(),
            privateKey: privateKey
        )
    }

    nonisolated func normalizeImportedMonadPrivateKey(_ privateKeyHex: String) throws -> Data {
        let trimmed = privateKeyHex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let normalized = trimmed.hasPrefix("0x") ? String(trimmed.dropFirst(2)) : trimmed
        guard normalized.count == 64, normalized.allSatisfy(\.isHexDigit) else {
            throw InternalWalletDerivationError.invalidImportedMonadKey
        }

        return try Data(hexString: normalized)
    }

    private enum BitcoinAddressKind {
        case witnessV0
        case taproot
    }

    private nonisolated func deriveBitcoinReceiveAddress(
        mnemonicPhrase: String,
        accountIndex: Int,
        purpose: UInt32,
        addressKind: BitcoinAddressKind,
        network: WalletNetwork
    ) throws -> String {
        let rootKey = try rootKey(for: mnemonicPhrase, network: network)
        let leafKey = try rootKey
            .privateKey(atIndex: .hardened(purpose))
            .privateKey(atIndex: .hardened(network.bitcoinCoinType))
            .privateKey(atIndex: .hardened(UInt32(accountIndex)))
            .privateKey(atIndex: .normal(0))
            .privateKey(atIndex: .normal(0))

        switch addressKind {
        case .witnessV0:
            let compressed = try leafKey.publicKey().key
            let program = try DefaultKeyDerivator.hash160(data: compressed).get()
            return try Bech32SegwitAddressEncoder.encode(hrp: network.bitcoinHRP, witnessVersion: 0, program: program)
        case .taproot:
            let privateKey = Data(leafKey.key.dropFirst())
            let taprootProgram = try taprootProgram(fromPrivateKey: privateKey)
            return try Bech32SegwitAddressEncoder.encode(hrp: network.bitcoinHRP, witnessVersion: 1, program: taprootProgram)
        }
    }

    private nonisolated func rootKey(for mnemonicPhrase: String, network: WalletNetwork) throws -> ExtendedKey {
        let mnemonic = try Mnemonic(seedPhrase: normalizedMnemonicPhrase(mnemonicPhrase))
        let seed = try mnemonic.seed().get()
        let version: Network = switch network {
        case .mainnet:
            .mainnet(.private)
        case .testnet:
            .testnet(.private)
        }
        return try ExtendedKey(seedData: seed, version: version)
    }

    private nonisolated func taprootProgram(fromPrivateKey privateKey: Data) throws -> Data {
        var normalizedPrivateKey = [UInt8](privateKey)
        let compressedPublicKey = try createCompressedPublicKey(for: normalizedPrivateKey)

        if compressedPublicKey.first == 0x03 {
            normalizedPrivateKey = Array(subtractFromCurveOrder(Data(normalizedPrivateKey)))
        }

        let evenPublicKey = try createCompressedPublicKey(for: normalizedPrivateKey)
        let internalKey = Data(evenPublicKey.dropFirst())
        let tweak = taggedHash(tag: "TapTweak", message: internalKey)

        guard let context = secp256k1_context_create(UInt32(SECP256K1_CONTEXT_SIGN | SECP256K1_CONTEXT_VERIFY)) else {
            throw InternalWalletDerivationError.taprootTweakFailed
        }

        defer { secp256k1_context_destroy(context) }

        var tweakedPrivateKey = normalizedPrivateKey
        let tweakBytes = [UInt8](tweak)
        guard secp256k1_ec_privkey_tweak_add(context, &tweakedPrivateKey, tweakBytes) == 1 else {
            throw InternalWalletDerivationError.taprootTweakFailed
        }

        let tweakedPublicKey = try createCompressedPublicKey(for: tweakedPrivateKey)
        return Data(tweakedPublicKey.dropFirst())
    }

    private nonisolated func createCompressedPublicKey(for privateKey: [UInt8]) throws -> Data {
        try DefaultKeyDerivator
            .secp256k_1(data: Data(privateKey), compressed: true)
            .get()
    }

    private nonisolated func subtractFromCurveOrder(_ value: Data) -> Data {
        var result = Array(Self.curveOrder)
        let valueBytes = Array(value)
        var borrow = 0

        for index in stride(from: result.count - 1, through: 0, by: -1) {
            let minuend = Int(result[index]) - borrow
            let subtrahend = Int(valueBytes[index])
            if minuend >= subtrahend {
                result[index] = UInt8(minuend - subtrahend)
                borrow = 0
            } else {
                result[index] = UInt8((minuend + 256) - subtrahend)
                borrow = 1
            }
        }

        return Data(result)
    }

    private nonisolated func taggedHash(tag: String, message: Data) -> Data {
        let tagHash = SHA256.hash(data: Data(tag.utf8))
        let payload = Data(tagHash) + Data(tagHash) + message
        return Data(SHA256.hash(data: payload))
    }

    private nonisolated func normalizedMnemonicWords(from phrase: String) -> [String] {
        phrase
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    private nonisolated static let curveOrder = try! Data(
        hexString: "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141"
    )
}

struct Bech32SegwitAddressEncoder {
    nonisolated static let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l")
    private nonisolated static let generator: [UInt32] = [
        0x3b6a57b2,
        0x26508e6d,
        0x1ea119fa,
        0x3d4233dd,
        0x2a1462b3,
    ]

    nonisolated static func encode(hrp: String, witnessVersion: UInt8, program: Data) throws -> String {
        guard witnessVersion <= 16 else {
            throw InternalWalletDerivationError.addressEncodingFailed
        }

        let payload = try convertBits(program, from: 8, to: 5, pad: true)
        let values = [witnessVersion] + payload
        let variantConstant: UInt32 = witnessVersion == 0 ? 1 : 0x2bc830a3
        let checksum = createChecksum(hrp: hrp, values: values, constant: variantConstant)
        let combined = values + checksum
        let dataPart = combined.map { String(alphabet[Int($0)]) }.joined()
        return hrp + "1" + dataPart
    }

    nonisolated static func createChecksum(hrp: String, values: [UInt8], constant: UInt32) -> [UInt8] {
        let expanded = expand(hrp) + values + Array(repeating: 0, count: 6)
        let polymodValue = polymod(expanded) ^ constant
        return (0..<6).map { index in
            UInt8((polymodValue >> UInt32(5 * (5 - index))) & 31)
        }
    }

    private nonisolated static func expand(_ hrp: String) -> [UInt8] {
        let bytes = Array(hrp.utf8)
        let upper = bytes.map { $0 >> 5 }
        let lower = bytes.map { $0 & 0x1f }
        return upper + [0] + lower
    }

    private nonisolated static func polymod(_ values: [UInt8]) -> UInt32 {
        var checksum: UInt32 = 1
        for value in values {
            let top = checksum >> 25
            checksum = (checksum & 0x1ffffff) << 5 ^ UInt32(value)
            for (index, item) in generator.enumerated() where ((top >> UInt32(index)) & 1) == 1 {
                checksum ^= item
            }
        }
        return checksum
    }

    private nonisolated static func convertBits(_ data: Data, from: Int, to: Int, pad: Bool) throws -> [UInt8] {
        var accumulator = 0
        var bits = 0
        let maxValue = (1 << to) - 1
        let maxAccumulator = (1 << (from + to - 1)) - 1
        var result: [UInt8] = []

        for byte in data {
            accumulator = ((accumulator << from) | Int(byte)) & maxAccumulator
            bits += from

            while bits >= to {
                bits -= to
                result.append(UInt8((accumulator >> bits) & maxValue))
            }
        }

        if pad {
            if bits > 0 {
                result.append(UInt8((accumulator << (to - bits)) & maxValue))
            }
        } else if bits >= from || ((accumulator << (to - bits)) & maxValue) != 0 {
            throw InternalWalletDerivationError.addressEncodingFailed
        }

        return result
    }
}

private extension String {
    nonisolated func leftPadded(to length: Int) -> String {
        if count >= length {
            return self
        }
        return String(repeating: "0", count: length - count) + self
    }
}

private extension Data {
    nonisolated init?(binaryString: String) {
        guard binaryString.count.isMultiple(of: 8) else {
            return nil
        }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(binaryString.count / 8)

        var currentIndex = binaryString.startIndex
        while currentIndex < binaryString.endIndex {
            let endIndex = binaryString.index(currentIndex, offsetBy: 8)
            let chunk = binaryString[currentIndex..<endIndex]
            guard let byte = UInt8(chunk, radix: 2) else {
                return nil
            }
            bytes.append(byte)
            currentIndex = endIndex
        }

        self.init(bytes)
    }

    nonisolated var binaryString: String {
        map { String($0, radix: 2).leftPadded(to: 8) }.joined()
    }
}
