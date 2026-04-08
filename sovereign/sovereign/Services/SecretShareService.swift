//
//  SecretShareService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CommonCrypto
import CryptoKit
import Foundation

enum SecretShareError: LocalizedError {
    case invalidThreshold
    case invalidShareCount
    case missingShares
    case insufficientShares
    case inconsistentShareLengths
    case invalidShareIndex(Int)
    case duplicateShareIndex
    case invalidEnvelope
    case invalidHex
    case invalidBase64URL
    case invalidUTF8
    case unsupportedEnvelopeVersion
    case missingPassword
    case invalidPassword
    case mismatchedShareSet
    case invalidRecoveredPhrase
    case passwordDerivationFailed

    var errorDescription: String? {
        switch self {
        case .invalidThreshold:
            return "Threshold must be between 1 and 255."
        case .invalidShareCount:
            return "Share count must be between 1 and 255 and cannot be less than the threshold."
        case .missingShares:
            return "No shares were provided."
        case .insufficientShares:
            return "More shares are needed to recover this phrase."
        case .inconsistentShareLengths:
            return "Shares must all be the same length."
        case let .invalidShareIndex(index):
            return "Share index \(index) is invalid."
        case .duplicateShareIndex:
            return "That share has already been added."
        case .invalidEnvelope:
            return "This secret share could not be read."
        case .invalidHex:
            return "The share code isn't valid."
        case .invalidBase64URL:
            return "The share code isn't valid."
        case .invalidUTF8:
            return "The decoded share payload was not valid text."
        case .unsupportedEnvelopeVersion:
            return "This share was created by an unsupported Sovereign version."
        case .missingPassword:
            return "Enter the password for this share."
        case .invalidPassword:
            return "That password could not unlock the share."
        case .mismatchedShareSet:
            return "These shares belong to different recovery sets."
        case .invalidRecoveredPhrase:
            return "The recovered shares did not reconstruct a valid recovery phrase."
        case .passwordDerivationFailed:
            return "The share password could not be derived."
        }
    }
}

struct SecretShareExportConfiguration: Hashable, Sendable {
    static let defaultThreshold = 3
    static let defaultTotalShares = 5
    static let uiThresholdRange = 2...128
    static let uiShareCountRange = 2...128

    var threshold: Int
    var totalShares: Int

    init(
        threshold: Int = SecretShareExportConfiguration.defaultThreshold,
        totalShares: Int = SecretShareExportConfiguration.defaultTotalShares
    ) {
        self.threshold = threshold
        self.totalShares = totalShares
    }
}

enum SecretShareEnvelopeEncryption: Hashable, Sendable {
    case plain(rawShareHex: String)
    case passwordProtected(
        iterations: Int,
        saltHex: String,
        nonceHex: String,
        ciphertextHex: String,
        tagHex: String
    )

    var isEncrypted: Bool {
        switch self {
        case .plain:
            return false
        case .passwordProtected:
            return true
        }
    }
}

struct SecretShareEnvelope: Hashable, Sendable, Identifiable {
    let version: String
    let seedFingerprint: String
    let threshold: Int
    let totalShares: Int
    let shareIndex: Int
    let encryption: SecretShareEnvelopeEncryption

    var id: String { "\(seedFingerprint)-\(shareIndex)" }
    var isEncrypted: Bool { encryption.isEncrypted }

    var encodedString: String {
        let baseFields = [
            SecretShareService.magic,
            "s=\(seedFingerprint)",
            "t=\(threshold)",
            "n=\(totalShares)",
            "x=\(shareIndex)",
            "e=\(isEncrypted ? 1 : 0)",
        ]

        switch encryption {
        case let .plain(rawShareHex):
            return (baseFields + ["d=\(rawShareHex)"]).joined(separator: "|")
        case let .passwordProtected(iterations, saltHex, nonceHex, ciphertextHex, tagHex):
            return (
                baseFields + [
                    "alg=\(SecretShareService.encryptionAlgorithm)",
                    "i=\(iterations)",
                    "salt=\(saltHex)",
                    "nonce=\(nonceHex)",
                    "c=\(ciphertextHex)",
                    "tag=\(tagHex)",
                ]
            ).joined(separator: "|")
        }
    }

    var encodedHex: String {
        SecretShareCodec.hexString(for: Data(encodedString.utf8))
    }

    var encodedPayload: String {
        SecretShareCodec.base64URLString(for: Data(encodedString.utf8))
    }
}

struct SecretShareExportedItem: Hashable, Sendable, Identifiable {
    let envelope: SecretShareEnvelope
    let exportPayload: String

    var id: String { envelope.id }
    var isEncrypted: Bool { envelope.isEncrypted }
}

struct CollectedSecretShare: Hashable, Sendable, Identifiable {
    let seedFingerprint: String
    let threshold: Int
    let totalShares: Int
    let shareIndex: Int
    let rawShare: Data
    let wasEncrypted: Bool

    var id: String { "\(seedFingerprint)-\(shareIndex)" }
}

struct SecretShareRecoveryState: Hashable, Sendable {
    var shareInput = ""
    var pendingEncryptedEnvelope: SecretShareEnvelope?
    var pendingPassword = ""
    var collectedShares: [CollectedSecretShare] = []
    var successfulPasswords: [String] = []
    var recoveredMnemonicPhrase = ""
    var errorMessage: String?

    var seedFingerprint: String? {
        collectedShares.first?.seedFingerprint ?? pendingEncryptedEnvelope?.seedFingerprint
    }

    var threshold: Int? {
        collectedShares.first?.threshold ?? pendingEncryptedEnvelope?.threshold
    }

    var totalShares: Int? {
        collectedShares.first?.totalShares ?? pendingEncryptedEnvelope?.totalShares
    }

    var progressLabel: String {
        let count = collectedShares.count
        guard let threshold else {
            return count == 0 ? "No shares added yet." : "\(count) shares added."
        }
        return "\(count) of \(threshold) shares collected"
    }

    mutating func reset() {
        shareInput = ""
        pendingEncryptedEnvelope = nil
        pendingPassword = ""
        collectedShares = []
        successfulPasswords = []
        recoveredMnemonicPhrase = ""
        errorMessage = nil
    }
}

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
            let password = index < sharePasswords.count
                ? sharePasswords[index]?.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
            let envelope: SecretShareEnvelope
            if let password, password.isEmpty == false {
                envelope = try makeEncryptedEnvelope(
                    share: share,
                    seedFingerprint: fingerprint,
                    threshold: configuration.threshold,
                    totalShares: configuration.totalShares,
                    shareIndex: index + 1,
                    password: password
                )
            } else {
                envelope = SecretShareEnvelope(
                    version: Self.magic,
                    seedFingerprint: fingerprint,
                    threshold: configuration.threshold,
                    totalShares: configuration.totalShares,
                    shareIndex: index + 1,
                    encryption: .plain(rawShareHex: SecretShareCodec.hexString(for: share))
                )
            }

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

    func collectShare(
        from envelope: SecretShareEnvelope,
        password: String? = nil
    ) throws -> CollectedSecretShare {
        let rawShare: Data

        switch envelope.encryption {
        case let .plain(rawShareHex):
            rawShare = try SecretShareCodec.data(fromHexString: rawShareHex)
        case let .passwordProtected(iterations, saltHex, nonceHex, ciphertextHex, tagHex):
            let trimmedPassword = password?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard trimmedPassword.isEmpty == false else {
                throw SecretShareError.missingPassword
            }

            let salt = try SecretShareCodec.data(fromHexString: saltHex)
            let nonceData = try SecretShareCodec.data(fromHexString: nonceHex)
            let ciphertext = try SecretShareCodec.data(fromHexString: ciphertextHex)
            let tag = try SecretShareCodec.data(fromHexString: tagHex)
            let key = try derivePasswordKey(
                password: trimmedPassword,
                salt: salt,
                iterations: iterations
            )

            guard
                let nonce = try? AES.GCM.Nonce(data: nonceData),
                let sealedBox = try? AES.GCM.SealedBox(
                    nonce: nonce,
                    ciphertext: ciphertext,
                    tag: tag
                ),
                let plaintext = try? AES.GCM.open(sealedBox, using: SymmetricKey(data: key))
            else {
                throw SecretShareError.invalidPassword
            }
            rawShare = plaintext
        }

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
        guard (1...255).contains(threshold) else {
            throw SecretShareError.invalidThreshold
        }
        guard (1...255).contains(totalShares), totalShares >= threshold else {
            throw SecretShareError.invalidShareCount
        }

        var generator = SecretShareDeterministicGenerator(seed: deterministicSeed)
        let coefficients: [Data] = secretBytes.map { byte in
            var values = [UInt8](repeating: 0, count: threshold)
            values[0] = byte
            guard threshold > 1 else { return Data(values) }
            for index in 1..<threshold {
                values[index] = generator.nextByte()
            }
            return Data(values)
        }

        return (1...totalShares).map { shareIndex in
            var share = Data([UInt8(shareIndex)])
            for coefficientsForByte in coefficients {
                share.append(evaluate(coefficients: coefficientsForByte, x: shareIndex))
            }
            return share
        }
    }

    func decodeSSS(parts: [Data]) throws -> Data {
        guard let firstPart = parts.first else {
            throw SecretShareError.missingShares
        }

        let shareLength = firstPart.count
        guard shareLength >= 1 else {
            throw SecretShareError.invalidEnvelope
        }

        var xs: [Int] = []
        var ys: [[UInt8]] = []
        for part in parts {
            guard part.count == shareLength else {
                throw SecretShareError.inconsistentShareLengths
            }
            let x = Int(part[0])
            guard (1...255).contains(x) else {
                throw SecretShareError.invalidShareIndex(x)
            }
            xs.append(x)
            ys.append(Array(part.dropFirst()))
        }

        var lagrangeValues: [UInt8] = []
        lagrangeValues.reserveCapacity(xs.count)
        for index in xs.indices {
            lagrangeValues.append(try computeLi0(index: index, xs: xs))
        }

        var result = Data()
        let numChunks = shareLength - 1
        for chunkIndex in 0..<numChunks {
            var value: UInt8 = 0
            for shareIndex in xs.indices {
                value = gfAdd(value, gfMult(ys[shareIndex][chunkIndex], lagrangeValues[shareIndex]))
            }
            result.append(value)
        }

        return result
    }

    func evaluate(coefficients: Data, x: Int) -> UInt8 {
        guard coefficients.isEmpty == false else { return 0 }
        var result = coefficients[coefficients.count - 1]
        if coefficients.count == 1 { return result }

        for index in stride(from: coefficients.count - 2, through: 0, by: -1) {
            result = gfAdd(gfMult(result, UInt8(x)), coefficients[index])
        }
        return result
    }

    private func makeEncryptedEnvelope(
        share: Data,
        seedFingerprint: String,
        threshold: Int,
        totalShares: Int,
        shareIndex: Int,
        password: String
    ) throws -> SecretShareEnvelope {
        let salt = SecretShareCodec.randomBytes(count: 16)
        let nonceData = SecretShareCodec.randomBytes(count: 12)
        let key = try derivePasswordKey(
            password: password,
            salt: salt,
            iterations: Self.passwordIterations
        )
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let sealedBox = try AES.GCM.seal(share, using: SymmetricKey(data: key), nonce: nonce)

        return SecretShareEnvelope(
            version: Self.magic,
            seedFingerprint: seedFingerprint,
            threshold: threshold,
            totalShares: totalShares,
            shareIndex: shareIndex,
            encryption: .passwordProtected(
                iterations: Self.passwordIterations,
                saltHex: SecretShareCodec.hexString(for: salt),
                nonceHex: SecretShareCodec.hexString(for: nonceData),
                ciphertextHex: SecretShareCodec.hexString(for: sealedBox.ciphertext),
                tagHex: SecretShareCodec.hexString(for: sealedBox.tag)
            )
        )
    }

    private func derivePasswordKey(
        password: String,
        salt: Data,
        iterations: Int
    ) throws -> Data {
        let passwordData = Data(password.utf8)
        var derived = Data(repeating: 0, count: 32)
        let derivedCount = derived.count

        let result = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                passwordData.withUnsafeBytes { passwordBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.bindMemory(to: Int8.self).baseAddress,
                        passwordData.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        derivedBytes.bindMemory(to: UInt8.self).baseAddress,
                        derivedCount
                    )
                }
            }
        }

        guard result == kCCSuccess else {
            throw SecretShareError.passwordDerivationFailed
        }
        return derived
    }

    private func computeLi0(index: Int, xs: [Int]) throws -> UInt8 {
        var product: UInt8 = 1
        for compareIndex in xs.indices where compareIndex != index {
            let xj = UInt8(xs[compareIndex])
            let xi = UInt8(xs[index])
            let denominator = gfAdd(xi, xj)
            guard denominator != 0 else {
                throw SecretShareError.duplicateShareIndex
            }
            let inverse = try gfInverse(denominator)
            product = gfMult(product, gfMult(xj, inverse))
        }
        return product
    }

    private func gfInverse(_ value: UInt8) throws -> UInt8 {
        guard value != 0 else {
            throw SecretShareError.duplicateShareIndex
        }
        return gfPow(value, 254)
    }

    private func gfPow(_ value: UInt8, _ exponent: Int) -> UInt8 {
        var result: UInt8 = 1
        var base = value
        var exponent = exponent

        while exponent > 0 {
            if exponent & 1 == 1 {
                result = gfMult(result, base)
            }
            base = gfMult(base, base)
            exponent >>= 1
        }

        return result
    }

    private func gfAdd(_ lhs: UInt8, _ rhs: UInt8) -> UInt8 {
        lhs ^ rhs
    }

    private func gfMult(_ lhs: UInt8, _ rhs: UInt8) -> UInt8 {
        var a = lhs
        var b = rhs
        var product: UInt8 = 0

        for _ in 0..<8 {
            if (b & 1) == 1 {
                product ^= a
            }

            let highBitSet = (a & 0x80) != 0
            a = a &<< 1
            if highBitSet {
                a ^= 0x1b
            }
            b = b &>> 1
        }

        return product
    }
}

private struct SecretShareDeterministicGenerator {
    private var state: UInt64?

    init(seed: UInt64?) {
        state = seed
    }

    mutating func nextByte() -> UInt8 {
        guard var state else {
            return UInt8.random(in: 0...255)
        }

        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        value ^= value >> 31
        self.state = state
        return UInt8(truncatingIfNeeded: value)
    }
}

private enum SecretShareCodec {
    static func hexString(for data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    static func base64URLString(for data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func data(fromHexString hexString: String) throws -> Data {
        let trimmed = hexString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")

        guard trimmed.isEmpty == false, trimmed.count.isMultiple(of: 2) else {
            throw SecretShareError.invalidHex
        }

        var bytes = Data()
        bytes.reserveCapacity(trimmed.count / 2)
        var index = trimmed.startIndex
        while index < trimmed.endIndex {
            let nextIndex = trimmed.index(index, offsetBy: 2)
            guard let byte = UInt8(trimmed[index..<nextIndex], radix: 16) else {
                throw SecretShareError.invalidHex
            }
            bytes.append(byte)
            index = nextIndex
        }
        return bytes
    }

    static func data(fromBase64URLString base64URLString: String) throws -> Data {
        let trimmed = base64URLString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")

        guard trimmed.isEmpty == false else {
            throw SecretShareError.invalidBase64URL
        }

        let remainder = trimmed.count % 4
        let padded = remainder == 0 ? trimmed : trimmed + String(repeating: "=", count: 4 - remainder)
        guard let data = Data(base64Encoded: padded) else {
            throw SecretShareError.invalidBase64URL
        }
        return data
    }

    static func randomBytes(count: Int) -> Data {
        Data((0..<count).map { _ in UInt8.random(in: 0...255) })
    }
}
