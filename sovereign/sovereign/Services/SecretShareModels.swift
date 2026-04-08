//
//  SecretShareModels.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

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
