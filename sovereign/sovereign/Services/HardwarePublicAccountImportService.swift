//
//  HardwarePublicAccountImportService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CryptoKit
import Foundation
import WalletKit

struct HardwarePublicAccountImportPreview: Equatable, Sendable {
    let metadata: HardwarePublicAccountMetadata
    let summaryLine: String
    let receiveAddress: String
    let changeAddress: String?
}

struct HardwareDerivedBitcoinAddress: Sendable {
    let branch: Int
    let index: Int
    let address: String
    let scriptPubKey: Data
}

enum HardwarePublicAccountImportError: LocalizedError {
    case emptyPayload
    case unsupportedChain
    case unsupportedNetwork
    case unsupportedFormat
    case unsupportedDescriptorScript
    case invalidDescriptor
    case missingReceiveDescriptor
    case unsupportedDescriptorBranch
    case mismatchedDescriptors
    case changeDescriptorUnavailable
    case invalidXpub
    case unsupportedXpubVersion
    case unsupportedAccountDepth
    case unsupportedDerivation

    var errorDescription: String? {
        switch self {
        case .emptyPayload:
            return "Paste or scan a Bitcoin descriptor or account xpub."
        case .unsupportedChain:
            return "Only Bitcoin hardware accounts are supported in this build."
        case .unsupportedNetwork:
            return "Only mainnet BIP84 hardware imports are supported right now."
        case .unsupportedFormat:
            return "Use a BIP84 output descriptor or an account xpub."
        case .unsupportedDescriptorScript:
            return "Only native segwit wpkh descriptors are supported right now."
        case .invalidDescriptor:
            return "The descriptor could not be parsed."
        case .missingReceiveDescriptor:
            return "A receive descriptor is required."
        case .unsupportedDescriptorBranch:
            return "Only /0/* receive and /1/* change descriptors are supported."
        case .mismatchedDescriptors:
            return "The receive and change descriptors must belong to the same account."
        case .changeDescriptorUnavailable:
            return "This hardware import does not include a change descriptor yet."
        case .invalidXpub:
            return "The account xpub is invalid."
        case .unsupportedXpubVersion:
            return "Only mainnet xpub account metadata is supported in this build."
        case .unsupportedAccountDepth:
            return "Paste an account-level BIP84 xpub or descriptor."
        case .unsupportedDerivation:
            return "The hardware account could not be derived."
        }
    }
}

struct HardwarePublicAccountImportService {
    func parsePayload(
        _ rawPayload: String,
        chain: WalletChain = .bitcoin,
        network: WalletNetwork = .mainnet
    ) throws -> HardwarePublicAccountImportPreview {
        guard chain == .bitcoin else {
            throw HardwarePublicAccountImportError.unsupportedChain
        }
        guard network == .mainnet else {
            throw HardwarePublicAccountImportError.unsupportedNetwork
        }

        let normalized = rawPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            throw HardwarePublicAccountImportError.emptyPayload
        }

        if normalized.localizedCaseInsensitiveContains("wpkh(") {
            return try parseDescriptorPayload(normalized)
        }

        return try parseXpubPayload(normalized)
    }

    func deriveAddress(
        from metadata: HardwarePublicAccountMetadata,
        network: WalletNetwork,
        branch: Int,
        index: Int
    ) throws -> HardwareDerivedBitcoinAddress {
        guard network == .mainnet else {
            throw HardwarePublicAccountImportError.unsupportedNetwork
        }
        guard metadata.importKind == .xpub || metadata.supportsChangeDerivation || branch == 0 else {
            throw HardwarePublicAccountImportError.changeDescriptorUnavailable
        }
        guard branch == 0 || branch == 1 else {
            throw HardwarePublicAccountImportError.unsupportedDescriptorBranch
        }

        let accountNode = try decodeAccountXpub(metadata.accountXpub)
        let branchNode = try deriveNonHardenedChild(from: accountNode, index: UInt32(branch))
        let addressNode = try deriveNonHardenedChild(from: branchNode, index: UInt32(index))
        let publicKeyHash = try DefaultKeyDerivator.hash160(data: addressNode.publicKey).get()
        let scriptPubKey = Data([0x00, 0x14]) + publicKeyHash
        let address = try Bech32SegwitAddressEncoder.encode(
            hrp: network.bitcoinHRP,
            witnessVersion: 0,
            program: publicKeyHash
        )

        return HardwareDerivedBitcoinAddress(
            branch: branch,
            index: index,
            address: address,
            scriptPubKey: scriptPubKey
        )
    }

    private func parseDescriptorPayload(_ rawPayload: String) throws -> HardwarePublicAccountImportPreview {
        let lines = rawPayload
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else {
            throw HardwarePublicAccountImportError.emptyPayload
        }

        let parsedLines = try lines.map(parseDescriptorLine)
        let receiveDescriptor = parsedLines.first(where: { $0.branch == 0 })
        guard let receiveDescriptor else {
            throw HardwarePublicAccountImportError.missingReceiveDescriptor
        }
        let changeDescriptor = parsedLines.first(where: { $0.branch == 1 })

        if parsedLines.contains(where: { $0.branch != 0 && $0.branch != 1 }) {
            throw HardwarePublicAccountImportError.unsupportedDescriptorBranch
        }

        for candidate in parsedLines {
            guard
                candidate.accountXpub == receiveDescriptor.accountXpub,
                candidate.accountFingerprint == receiveDescriptor.accountFingerprint,
                candidate.accountIndex == receiveDescriptor.accountIndex
            else {
                throw HardwarePublicAccountImportError.mismatchedDescriptors
            }
        }

        let metadata = HardwarePublicAccountMetadata(
            importKind: .descriptor,
            normalizedPayload: [receiveDescriptor.normalizedDescriptor, changeDescriptor?.normalizedDescriptor]
                .compactMap { $0 }
                .joined(separator: "\n"),
            accountXpub: receiveDescriptor.accountXpub,
            accountFingerprint: receiveDescriptor.accountFingerprint,
            accountIndex: receiveDescriptor.accountIndex,
            receiveDescriptor: receiveDescriptor.normalizedDescriptor,
            changeDescriptor: changeDescriptor?.normalizedDescriptor
        )

        let receiveAddress = try deriveAddress(from: metadata, network: .mainnet, branch: 0, index: 0)
        let changeAddress = try? deriveAddress(from: metadata, network: .mainnet, branch: 1, index: 0)

        return HardwarePublicAccountImportPreview(
            metadata: metadata,
            summaryLine: summaryLine(
                kind: .descriptor,
                fingerprint: metadata.accountFingerprint,
                accountIndex: metadata.accountIndex
            ),
            receiveAddress: receiveAddress.address,
            changeAddress: changeAddress?.address
        )
    }

    private func parseXpubPayload(_ rawPayload: String) throws -> HardwarePublicAccountImportPreview {
        let xpub = rawPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        let node = try decodeAccountXpub(xpub)
        let metadata = HardwarePublicAccountMetadata(
            importKind: .xpub,
            normalizedPayload: xpub,
            accountXpub: xpub,
            accountFingerprint: node.parentFingerprintHex,
            accountIndex: node.accountIndex,
            receiveDescriptor: nil,
            changeDescriptor: nil
        )
        let receiveAddress = try deriveAddress(from: metadata, network: .mainnet, branch: 0, index: 0)
        let changeAddress = try deriveAddress(from: metadata, network: .mainnet, branch: 1, index: 0)

        return HardwarePublicAccountImportPreview(
            metadata: metadata,
            summaryLine: summaryLine(
                kind: .xpub,
                fingerprint: metadata.accountFingerprint,
                accountIndex: metadata.accountIndex
            ),
            receiveAddress: receiveAddress.address,
            changeAddress: changeAddress.address
        )
    }

    private func parseDescriptorLine(_ rawLine: String) throws -> ParsedDescriptorLine {
        let strippedChecksum = rawLine.split(separator: "#", maxSplits: 1).first.map(String.init) ?? rawLine
        let descriptor = strippedChecksum.trimmingCharacters(in: .whitespacesAndNewlines)
        guard descriptor.hasPrefix("wpkh("), descriptor.hasSuffix(")") else {
            if descriptor.contains("(") {
                throw HardwarePublicAccountImportError.unsupportedDescriptorScript
            }
            throw HardwarePublicAccountImportError.invalidDescriptor
        }

        let inner = String(descriptor.dropFirst(5).dropLast())
        let origin: String?
        let remainder: String
        if inner.hasPrefix("[") {
            guard let closing = inner.firstIndex(of: "]") else {
                throw HardwarePublicAccountImportError.invalidDescriptor
            }
            origin = String(inner[inner.index(after: inner.startIndex)..<closing])
            remainder = String(inner[inner.index(after: closing)...])
        } else {
            origin = nil
            remainder = inner
        }

        guard let firstSlash = remainder.firstIndex(of: "/") else {
            throw HardwarePublicAccountImportError.invalidDescriptor
        }

        let accountXpub = String(remainder[..<firstSlash])
        let derivationSuffix = String(remainder[firstSlash...])
        let branch = try parseDescriptorBranch(derivationSuffix)
        let decodedXpub = try decodeAccountXpub(accountXpub)
        let originInfo = try parseDescriptorOrigin(origin, fallback: decodedXpub)

        return ParsedDescriptorLine(
            normalizedDescriptor: descriptor,
            accountXpub: accountXpub,
            accountFingerprint: originInfo.fingerprint,
            accountIndex: originInfo.accountIndex,
            branch: branch
        )
    }

    private func parseDescriptorOrigin(
        _ origin: String?,
        fallback node: DecodedAccountXpub
    ) throws -> (fingerprint: String?, accountIndex: Int?) {
        guard let origin, !origin.isEmpty else {
            return (node.parentFingerprintHex, node.accountIndex)
        }

        let parts = origin.split(separator: "/").map(String.init)
        let fingerprint = parts.first?.lowercased()
        guard fingerprint?.count == 8, fingerprint?.allSatisfy(\.isHexDigit) == true else {
            throw HardwarePublicAccountImportError.invalidDescriptor
        }

        let pathParts = Array(parts.dropFirst())
        guard pathParts.count >= 3 else {
            throw HardwarePublicAccountImportError.invalidDescriptor
        }

        let purpose = try parseHardenedPathComponent(pathParts[0])
        let coinType = try parseHardenedPathComponent(pathParts[1])
        let accountIndex = try parseHardenedPathComponent(pathParts[2])
        guard purpose == 84, coinType == 0 else {
            throw HardwarePublicAccountImportError.unsupportedDerivation
        }

        return (fingerprint, accountIndex)
    }

    private func parseHardenedPathComponent(_ rawValue: String) throws -> Int {
        let lowered = rawValue.lowercased()
        let trimmed = lowered.hasSuffix("'") || lowered.hasSuffix("h")
            ? String(lowered.dropLast())
            : lowered
        guard let value = Int(trimmed) else {
            throw HardwarePublicAccountImportError.invalidDescriptor
        }
        return value
    }

    private func parseDescriptorBranch(_ suffix: String) throws -> Int {
        guard suffix.hasPrefix("/"), suffix.hasSuffix("/*") else {
            throw HardwarePublicAccountImportError.invalidDescriptor
        }
        let branchString = String(suffix.dropFirst().dropLast(2))
        guard let branch = Int(branchString), branch == 0 || branch == 1 else {
            throw HardwarePublicAccountImportError.unsupportedDescriptorBranch
        }
        return branch
    }

    private func summaryLine(
        kind: HardwarePublicAccountImportKind,
        fingerprint: String?,
        accountIndex: Int?
    ) -> String {
        var segments = [kind.label]
        if let fingerprint, !fingerprint.isEmpty {
            segments.append(fingerprint.uppercased())
        }
        if let accountIndex {
            segments.append("Acct \(accountIndex)")
        }
        return segments.joined(separator: " · ")
    }

    private func decodeAccountXpub(_ xpub: String) throws -> DecodedAccountXpub {
        guard let payload = Base58Check.decode(xpub), payload.count == 78 else {
            throw HardwarePublicAccountImportError.invalidXpub
        }

        let version = Self.readUInt32(payload, start: 0)
        guard version == 0x0488b21e else {
            throw HardwarePublicAccountImportError.unsupportedXpubVersion
        }

        let depth = payload[4]
        guard depth >= 3 else {
            throw HardwarePublicAccountImportError.unsupportedAccountDepth
        }

        let parentFingerprint = Data(payload[5..<9])
        let childNumber = Self.readUInt32(payload, start: 9)
        let chainCode = Data(payload[13..<45])
        let publicKey = Data(payload[45..<78])

        guard publicKey.count == 33, publicKey.first == 0x02 || publicKey.first == 0x03 else {
            throw HardwarePublicAccountImportError.invalidXpub
        }

        let accountIndex: Int?
        if childNumber >= 0x8000_0000 {
            accountIndex = Int(childNumber - 0x8000_0000)
        } else {
            accountIndex = Int(childNumber)
        }

        return DecodedAccountXpub(
            depth: depth,
            parentFingerprint: parentFingerprint,
            childNumber: childNumber,
            chainCode: chainCode,
            publicKey: publicKey,
            accountIndex: accountIndex
        )
    }

    private func deriveNonHardenedChild(from parent: DecodedAccountXpub, index: UInt32) throws -> DecodedAccountXpub {
        guard index < 0x8000_0000 else {
            throw HardwarePublicAccountImportError.unsupportedDerivation
        }

        let hmac = HMAC<SHA512>.authenticationCode(
            for: parent.publicKey + Data(index.bytes),
            using: SymmetricKey(data: parent.chainCode)
        )
        let digest = Data(hmac)
        let tweak = Data(digest.prefix(32))
        let childChainCode = Data(digest.suffix(32))
        let childPublicKey = try deriveChildPublicKey(parent.publicKey, tweak: tweak)
        let fingerprint = try DefaultKeyDerivator.hash160(data: parent.publicKey).get().prefix(4)

        return DecodedAccountXpub(
            depth: parent.depth &+ 1,
            parentFingerprint: Data(fingerprint),
            childNumber: index,
            chainCode: childChainCode,
            publicKey: childPublicKey,
            accountIndex: parent.accountIndex
        )
    }

    private func deriveChildPublicKey(_ publicKey: Data, tweak: Data) throws -> Data {
        guard let context = secp256k1_context_create(UInt32(SECP256K1_CONTEXT_VERIFY)) else {
            throw HardwarePublicAccountImportError.unsupportedDerivation
        }
        defer { secp256k1_context_destroy(context) }

        var parsedKey = secp256k1_pubkey()
        let parseSuccess = publicKey.withUnsafeBytes { rawBuffer -> Int32 in
            guard let baseAddress = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return 0
            }
            return secp256k1_ec_pubkey_parse(context, &parsedKey, baseAddress, publicKey.count)
        }
        guard parseSuccess == 1 else {
            throw HardwarePublicAccountImportError.unsupportedDerivation
        }

        let tweakSuccess = tweak.withUnsafeBytes { rawBuffer -> Int32 in
            guard let baseAddress = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return 0
            }
            return secp256k1_ec_pubkey_tweak_add(context, &parsedKey, baseAddress)
        }
        guard tweakSuccess == 1 else {
            throw HardwarePublicAccountImportError.unsupportedDerivation
        }

        var output = [UInt8](repeating: 0, count: 33)
        var outputLength = output.count
        let serializeSuccess = secp256k1_ec_pubkey_serialize(
            context,
            &output,
            &outputLength,
            &parsedKey,
            UInt32(SECP256K1_EC_COMPRESSED)
        )
        guard serializeSuccess == 1 else {
            throw HardwarePublicAccountImportError.unsupportedDerivation
        }

        return Data(output.prefix(outputLength))
    }

    private static func readUInt32(_ data: Data, start: Int) -> UInt32 {
        let slice = data[start..<(start + 4)]
        return slice.reduce(into: UInt32.zero) { partial, byte in
            partial = (partial << 8) | UInt32(byte)
        }
    }
}

private struct ParsedDescriptorLine {
    let normalizedDescriptor: String
    let accountXpub: String
    let accountFingerprint: String?
    let accountIndex: Int?
    let branch: Int
}

private struct DecodedAccountXpub {
    let depth: UInt8
    let parentFingerprint: Data
    let childNumber: UInt32
    let chainCode: Data
    let publicKey: Data
    let accountIndex: Int?

    var parentFingerprintHex: String? {
        guard !parentFingerprint.isEmpty else { return nil }
        return parentFingerprint.map { String(format: "%02x", $0) }.joined()
    }
}
