//
//  WalletSelectionSupport.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Observation
import Foundation

enum WalletSwitcherSegment: String, CaseIterable, Identifiable {
    case active
    case archived

    var id: String { rawValue }

    var title: String {
        switch self {
        case .active:
            return "Active"
        case .archived:
            return "Archived"
        }
    }
}

struct SubmittedTransactionSummary {
    let txid: String
    let explorerURL: URL?
    let explorerLabel: String?
}

@MainActor
@Observable
final class WalletSwitcherState {
    var isPresented = false
    var isPresentingCreation = false
    var searchText = ""
    var selectedSegment: WalletSwitcherSegment = .active
}

@MainActor
@Observable
final class WalletSendComposer {
    var isPresented = false
    var recipient = ""
    var amountText = ""
    var useMaxAmount = false
    var feeTier: SendFeeTier = .standard
    var quote: WalletSendQuote?
    var submittedTransaction: SubmittedTransactionSummary?
    var errorMessage: String?
    var isPreparing = false
    var isSending = false

    func reset() {
        recipient = ""
        amountText = ""
        useMaxAmount = false
        feeTier = .standard
        quote = nil
        submittedTransaction = nil
        errorMessage = nil
        isPreparing = false
        isSending = false
    }
}
