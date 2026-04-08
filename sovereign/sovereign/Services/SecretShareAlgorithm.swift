//
//  SecretShareAlgorithm.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

enum SecretShareAlgorithm {
    static func encodeShares(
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

    static func decodeSSS(parts: [Data]) throws -> Data {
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

    static func evaluate(coefficients: Data, x: Int) -> UInt8 {
        guard coefficients.isEmpty == false else { return 0 }
        var result = coefficients[coefficients.count - 1]
        if coefficients.count == 1 { return result }

        for index in stride(from: coefficients.count - 2, through: 0, by: -1) {
            result = gfAdd(gfMult(result, UInt8(x)), coefficients[index])
        }
        return result
    }

    private static func computeLi0(index: Int, xs: [Int]) throws -> UInt8 {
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

    private static func gfInverse(_ value: UInt8) throws -> UInt8 {
        guard value != 0 else {
            throw SecretShareError.duplicateShareIndex
        }
        return gfPow(value, 254)
    }

    private static func gfPow(_ value: UInt8, _ exponent: Int) -> UInt8 {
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

    private static func gfAdd(_ lhs: UInt8, _ rhs: UInt8) -> UInt8 {
        lhs ^ rhs
    }

    private static func gfMult(_ lhs: UInt8, _ rhs: UInt8) -> UInt8 {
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
