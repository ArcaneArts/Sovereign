//
//  HardwareWalletModels.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

enum HardwarePublicAccountImportKind: String, Codable, Sendable {
    case descriptor
    case xpub

    var label: String {
        switch self {
        case .descriptor:
            return "Descriptor"
        case .xpub:
            return "XPUB"
        }
    }
}

struct HardwarePublicAccountMetadata: Codable, Hashable, Sendable {
    var importKind: HardwarePublicAccountImportKind
    var normalizedPayload: String
    var accountXpub: String
    var accountFingerprint: String?
    var accountIndex: Int?
    var receiveDescriptor: String?
    var changeDescriptor: String?

    var supportsChangeDerivation: Bool {
        switch importKind {
        case .descriptor:
            return changeDescriptor != nil
        case .xpub:
            return true
        }
    }
}

