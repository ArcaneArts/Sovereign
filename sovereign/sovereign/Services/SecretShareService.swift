//
//  SecretShareService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CryptoKit
import Foundation

struct SecretShareService: Sendable {
    static let magic = "SV1"
    static let encryptionAlgorithm = "pbkdf2-sha256-aesgcm"
    static let passwordIterations = 100_000

    func exportShares(
        normalizedPhrase: String,
        configuration: SecretShareExportConfiguration,
        sharePasswords: [String?]
    ) throws -> [SecretShareExportedItem] {
        let sanitizedPhrase = normalizedPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let secretBytes = Data(sanitizedPhrase.utf8)
        let deterministicSeed = deterministicSeed(forNormalizedPhrase: sanitizedPhrase)
        let fingerprint = seedFingerprint(forNormalizedPhrase: sanitizedPhrase)
        let rawShares = try encodeShares(
            secretBytes: secretBytes,
            threshold: configuration.threshold,
            totalShares: configuration.totalShares,
            deterministicSeed: deterministicSeed
        )

        return try rawShares.enumerated().map { index, share in
            let shareIndex = index + 1
            let password = sanitizedPassword(at: index, from: sharePasswords)
            let envelope = try makeEnvelope(
                share: share,
                seedFingerprint: fingerprint,
                threshold: configuration.threshold,
                totalShares: configuration.totalShares,
                shareIndex: shareIndex,
                password: password
            )
            return SecretShareExportedItem(envelope: envelope, exportPayload: envelope.encodedPayload)
        }
    }

    func parseEnvelope(encodedPayload: String) throws -> SecretShareEnvelope {
        let trimmedPayload = encodedPayload.trimmingCharacters(in: .whitespacesAndNewlines)

        if let base64Envelope = try? SecretShareCodec.data(fromBase64URLString: trimmedPayload),
           let base64EnvelopeString = String(data: base64Envelope, encoding: .utf8),
           base64EnvelopeString.hasPrefix(Self.magic) {
            return try parseEnvelopeString(base64EnvelopeString)
        }

        let envelopeData = try SecretShareCodec.data(fromHexString: trimmedPayload)
        guard let envelopeString = String(data: envelopeData, encoding: .utf8) else {
            throw SecretShareError.invalidUTF8
        }
        return try parseEnvelopeString(envelopeString)
    }

    func collectShare(
        from envelope: SecretShareEnvelope,
        password: String? = nil
    ) throws -> CollectedSecretShare {
        let rawShare = try SecretSharePasswordEncryption.rawShare(from: envelope, password: password)

        guard let firstByte = rawShare.first else {
            throw SecretShareError.invalidEnvelope
        }
        let shareIndex = Int(firstByte)
        guard (1...255).contains(shareIndex) else {
            throw SecretShareError.invalidShareIndex(shareIndex)
        }
        guard shareIndex == envelope.shareIndex else {
            throw SecretShareError.invalidEnvelope
        }

        return CollectedSecretShare(
            seedFingerprint: envelope.seedFingerprint,
            threshold: envelope.threshold,
            totalShares: envelope.totalShares,
            shareIndex: envelope.shareIndex,
            rawShare: rawShare,
            wasEncrypted: envelope.isEncrypted
        )
    }

    func recoverPhrase(from shares: [CollectedSecretShare]) throws -> String {
        guard let first = shares.first else {
            throw SecretShareError.missingShares
        }
        guard shares.count >= first.threshold else {
            throw SecretShareError.insufficientShares
        }

        var seenIndexes = Set<Int>()
        for share in shares {
            guard share.seedFingerprint == first.seedFingerprint,
                  share.threshold == first.threshold,
                  share.totalShares == first.totalShares
            else {
                throw SecretShareError.mismatchedShareSet
            }
            guard seenIndexes.insert(share.shareIndex).inserted else {
                throw SecretShareError.duplicateShareIndex
            }
        }

        let decoded = try decodeSSS(parts: shares.map(\.rawShare))
        guard let phrase = String(data: decoded, encoding: .utf8) else {
            throw SecretShareError.invalidUTF8
        }
        return phrase
    }

    func seedFingerprint(forNormalizedPhrase normalizedPhrase: String) -> String {
        let digest = SHA256.hash(data: Data(normalizedPhrase.utf8))
        return SecretShareCodec.hexString(for: Data(digest).prefix(8))
    }

    func deterministicSeed(forNormalizedPhrase normalizedPhrase: String) -> UInt64 {
        let digestBytes = Array(SHA256.hash(data: Data(normalizedPhrase.utf8)).prefix(8))
        return digestBytes.reduce(UInt64(0)) { partial, byte in
            (partial << 8) | UInt64(byte)
        }
    }

    func encodeShares(
        secretBytes: Data,
        threshold: Int = 2,
        totalShares: Int = 255,
        deterministicSeed: UInt64?
    ) throws -> [Data] {
        try SecretShareAlgorithm.encodeShares(
            secretBytes: secretBytes,
            threshold: threshold,
            totalShares: totalShares,
            deterministicSeed: deterministicSeed
        )
    }

    func decodeSSS(parts: [Data]) throws -> Data {
        try SecretShareAlgorithm.decodeSSS(parts: parts)
    }

    func evaluate(coefficients: Data, x: Int) -> UInt8 {
        SecretShareAlgorithm.evaluate(coefficients: coefficients, x: x)
    }

    private func sanitizedPassword(at index: Int, from sharePasswords: [String?]) -> String? {
        guard index < sharePasswords.count else { return nil }
        let password = sharePasswords[index]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return password?.isEmpty == false ? password : nil
    }

    private func makeEnvelope(
        share: Data,
        seedFingerprint: String,
        threshold: Int,
        totalShares: Int,
        shareIndex: Int,
        password: String?
    ) throws -> SecretShareEnvelope {
        if let password {
            return try SecretSharePasswordEncryption.makeEncryptedEnvelope(
                share: share,
                seedFingerprint: seedFingerprint,
                threshold: threshold,
                totalShares: totalShares,
                shareIndex: shareIndex,
                password: password
            )
        }

        return SecretShareEnvelope(
            version: Self.magic,
            seedFingerprint: seedFingerprint,
            threshold: threshold,
            totalShares: totalShares,
            shareIndex: shareIndex,
            encryption: .plain(rawShareHex: SecretShareCodec.hexString(for: share))
        )
    }

    private func parseEnvelopeString(_ envelopeString: String) throws -> SecretShareEnvelope {
        let components = envelopeString.split(separator: "|").map(String.init)
        guard components.first == Self.magic else {
            throw SecretShareError.unsupportedEnvelopeVersion
        }

        var fields: [String: String] = [:]
        for component in components.dropFirst() {
            guard let separator = component.firstIndex(of: "=") else {
                throw SecretShareError.invalidEnvelope
            }
            let key = String(component[..<separator])
            let value = String(component[component.index(after: separator)...])
            fields[key] = value
        }

        guard
            let seedFingerprint = fields["s"],
            let thresholdString = fields["t"],
            let threshold = Int(thresholdString),
            let totalSharesString = fields["n"],
            let totalShares = Int(totalSharesString),
            let shareIndexString = fields["x"],
            let shareIndex = Int(shareIndexString),
            let encryptedString = fields["e"]
        else {
            throw SecretShareError.invalidEnvelope
        }

        let encryption: SecretShareEnvelopeEncryption
        switch encryptedString {
        case "0":
            guard let rawShareHex = fields["d"] else {
                throw SecretShareError.invalidEnvelope
            }
            encryption = .plain(rawShareHex: rawShareHex)
        case "1":
            guard
                fields["alg"] == Self.encryptionAlgorithm,
                let iterationsString = fields["i"],
                let iterations = Int(iterationsString),
                let saltHex = fields["salt"],
                let nonceHex = fields["nonce"],
                let ciphertextHex = fields["c"],
                let tagHex = fields["tag"]
            else {
                throw SecretShareError.invalidEnvelope
            }
            encryption = .passwordProtected(
                iterations: iterations,
                saltHex: saltHex,
                nonceHex: nonceHex,
                ciphertextHex: ciphertextHex,
                tagHex: tagHex
            )
        default:
            throw SecretShareError.invalidEnvelope
        }

        return SecretShareEnvelope(
            version: Self.magic,
            seedFingerprint: seedFingerprint,
            threshold: threshold,
            totalShares: totalShares,
            shareIndex: shareIndex,
            encryption: encryption
        )
    }
}
