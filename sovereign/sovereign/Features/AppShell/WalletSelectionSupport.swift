//
//  WalletSelectionSupport.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Observation

@MainActor
@Observable
final class WalletSwitcherState {
    var isPresented = false
    var isPresentingCreation = false
    var searchText = ""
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
    var errorMessage: String?
    var isPreparing = false
    var isSending = false

    func reset() {
        recipient = ""
        amountText = ""
        useMaxAmount = false
        feeTier = .standard
        quote = nil
        errorMessage = nil
        isPreparing = false
        isSending = false
    }
}
