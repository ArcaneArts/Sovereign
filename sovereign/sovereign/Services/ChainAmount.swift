//
//  ChainAmount.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

enum ChainAmountError: LocalizedError {
    case invalidAmount
    case negativeAmount
    case amountHasTooManyDecimals
    case arithmeticUnderflow

    var errorDescription: String? {
        switch self {
        case .invalidAmount:
            return "The amount is invalid."
        case .negativeAmount:
            return "The amount cannot be negative."
        case .amountHasTooManyDecimals:
            return "The amount uses too many decimal places."
        case .arithmeticUnderflow:
            return "The amount calculation underflowed."
        }
    }
}

enum ChainAmount: Sendable {
    nonisolated static func normalizedAtomic(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.drop(while: { $0 == "0" })
        return stripped.isEmpty ? "0" : String(stripped)
    }

    nonisolated static func compareAtomic(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let lhs = normalizedAtomic(lhs)
        let rhs = normalizedAtomic(rhs)
        if lhs.count != rhs.count {
            return lhs.count < rhs.count ? .orderedAscending : .orderedDescending
        }
        if lhs == rhs {
            return .orderedSame
        }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }

    nonisolated static func addAtomic(_ lhs: String, _ rhs: String) -> String {
        let lhsDigits = Array(normalizedAtomic(lhs)).reversed().map { Int(String($0)) ?? 0 }
        let rhsDigits = Array(normalizedAtomic(rhs)).reversed().map { Int(String($0)) ?? 0 }
        let maxCount = max(lhsDigits.count, rhsDigits.count)
        var carry = 0
        var result: [Int] = []
        result.reserveCapacity(maxCount + 1)

        for index in 0..<maxCount {
            let left = index < lhsDigits.count ? lhsDigits[index] : 0
            let right = index < rhsDigits.count ? rhsDigits[index] : 0
            let value = left + right + carry
            result.append(value % 10)
            carry = value / 10
        }

        if carry > 0 {
            result.append(carry)
        }

        return normalizedAtomic(result.reversed().map(String.init).joined())
    }

    nonisolated static func multiplyAtomic(_ value: String, by multiplier: Int) -> String {
        _multiplyAtomic(value, by: multiplier)
    }

    nonisolated static func subtractAtomic(_ lhs: String, _ rhs: String) throws -> String {
        guard compareAtomic(lhs, rhs) != .orderedAscending else {
            throw ChainAmountError.arithmeticUnderflow
        }

        let lhsDigits = Array(normalizedAtomic(lhs)).reversed().map { Int(String($0)) ?? 0 }
        let rhsDigits = Array(normalizedAtomic(rhs)).reversed().map { Int(String($0)) ?? 0 }
        var borrow = 0
        var result: [Int] = []
        result.reserveCapacity(lhsDigits.count)

        for index in 0..<lhsDigits.count {
            let right = index < rhsDigits.count ? rhsDigits[index] : 0
            var left = lhsDigits[index] - borrow
            if left < right {
                left += 10
                borrow = 1
            } else {
                borrow = 0
            }
            result.append(left - right)
        }

        return normalizedAtomic(result.reversed().map(String.init).joined())
    }

    nonisolated static func decimalString(fromHexString hexString: String) -> String {
        let hex = hexString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "0x", with: "")

        guard !hex.isEmpty else { return "0" }

        var result = "0"
        for character in hex {
            let digit = Int(String(character), radix: 16) ?? 0
            result = _multiplyAtomic(result, by: 16)
            result = addAtomic(result, String(digit))
        }
        return normalizedAtomic(result)
    }

    nonisolated static func hexString(fromDecimalString value: String) -> String {
        var current = normalizedAtomic(value)
        guard current != "0" else { return "0x0" }

        var digits: [String] = []
        while current != "0" {
            let division = divideAtomic(current, by: 16)
            digits.append(String(division.remainder, radix: 16))
            current = division.quotient
        }
        return "0x" + digits.reversed().joined()
    }

    nonisolated static func data(fromDecimalString value: String) -> Data {
        let hex = hexString(fromDecimalString: value).dropFirst(2)
        let padded = hex.count.isMultiple(of: 2) ? String(hex) : "0" + hex
        guard !padded.isEmpty else { return Data() }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(padded.count / 2)

        var index = padded.startIndex
        while index < padded.endIndex {
            let next = padded.index(index, offsetBy: 2)
            let byte = UInt8(padded[index..<next], radix: 16) ?? 0
            bytes.append(byte)
            index = next
        }
        return Data(bytes)
    }

    nonisolated static func parseUserEnteredAmount(_ value: String, decimals: Int) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ChainAmountError.invalidAmount
        }
        guard trimmed.first != "-" else {
            throw ChainAmountError.negativeAmount
        }

        let pieces = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= 2 else {
            throw ChainAmountError.invalidAmount
        }

        let wholePart = String(pieces[0]).filter(\.isNumber)
        let fractionalPart = pieces.count == 2 ? String(pieces[1]).filter(\.isNumber) : ""

        guard wholePart.count == pieces[0].count, fractionalPart.count == (pieces.count == 2 ? pieces[1].count : 0) else {
            throw ChainAmountError.invalidAmount
        }
        guard fractionalPart.count <= decimals else {
            throw ChainAmountError.amountHasTooManyDecimals
        }

        let paddedFractional = fractionalPart.padding(toLength: decimals, withPad: "0", startingAt: 0)
        return normalizedAtomic((wholePart.isEmpty ? "0" : wholePart) + paddedFractional)
    }

    nonisolated static func displayString(
        atomic: String,
        decimals: Int,
        maximumFractionDigits: Int? = nil
    ) -> String {
        let normalized = normalizedAtomic(atomic)
        let fractionDigits = maximumFractionDigits ?? decimals

        if decimals == 0 {
            return normalized
        }

        let padded = normalized.leftPadding(to: max(decimals + 1, normalized.count), with: "0")
        let splitIndex = padded.index(padded.endIndex, offsetBy: -decimals)
        let whole = String(padded[..<splitIndex])
        var fractional = String(padded[splitIndex...])

        while fractional.last == "0" && !fractional.isEmpty {
            fractional.removeLast()
        }

        if fractionDigits < fractional.count {
            fractional = String(fractional.prefix(fractionDigits))
            while fractional.last == "0" && !fractional.isEmpty {
                fractional.removeLast()
            }
        }

        return fractional.isEmpty ? whole : "\(whole).\(fractional)"
    }

    private nonisolated static func _multiplyAtomic(_ value: String, by multiplier: Int) -> String {
        let digits = Array(normalizedAtomic(value)).reversed().map { Int(String($0)) ?? 0 }
        var carry = 0
        var result: [Int] = []
        result.reserveCapacity(digits.count + 2)

        for digit in digits {
            let product = digit * multiplier + carry
            result.append(product % 10)
            carry = product / 10
        }

        while carry > 0 {
            result.append(carry % 10)
            carry /= 10
        }

        return normalizedAtomic(result.reversed().map(String.init).joined())
    }

    private nonisolated static func divideAtomic(_ value: String, by divisor: Int) -> (quotient: String, remainder: Int) {
        let normalized = normalizedAtomic(value)
        var quotient = ""
        var remainder = 0

        for character in normalized {
            let digit = Int(String(character)) ?? 0
            let current = remainder * 10 + digit
            quotient.append(String(current / divisor))
            remainder = current % divisor
        }

        return (normalizedAtomic(quotient), remainder)
    }
}

private extension String {
    nonisolated func leftPadding(to length: Int, with character: Character) -> String {
        guard count < length else { return self }
        return String(repeating: String(character), count: length - count) + self
    }
}
