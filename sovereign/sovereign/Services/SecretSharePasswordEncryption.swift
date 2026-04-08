//
//  SecretSharePasswordEncryption.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import CommonCrypto
import CryptoKit
import Foundation

enum SecretSharePasswordEncryption {
    static func makeEncryptedEnvelope(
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
            iterations: SecretShareService.passwordIterations
        )
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let sealedBox = try AES.GCM.seal(share, using: SymmetricKey(data: key), nonce: nonce)

        return SecretShareEnvelope(
            version: SecretShareService.magic,
            seedFingerprint: seedFingerprint,
            threshold: threshold,
            totalShares: totalShares,
            shareIndex: shareIndex,
            encryption: .passwordProtected(
                iterations: SecretShareService.passwordIterations,
                saltHex: SecretShareCodec.hexString(for: salt),
                nonceHex: SecretShareCodec.hexString(for: nonceData),
                ciphertextHex: SecretShareCodec.hexString(for: sealedBox.ciphertext),
                tagHex: SecretShareCodec.hexString(for: sealedBox.tag)
            )
        )
    }

    static func rawShare(
        from envelope: SecretShareEnvelope,
        password: String? = nil
    ) throws -> Data {
        switch envelope.encryption {
        case let .plain(rawShareHex):
            return try SecretShareCodec.data(fromHexString: rawShareHex)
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

            return plaintext
        }
    }

    private static func derivePasswordKey(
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
}
