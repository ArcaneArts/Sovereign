//
//  SecretShareCodec.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

struct SecretShareDeterministicGenerator {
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

enum SecretShareCodec {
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
