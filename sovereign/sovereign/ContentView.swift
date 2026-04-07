//
//  ContentView.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct ContentView: View {
    @Bindable var store: WalletSelectionStore

    var body: some View {
        AppShellView(store: store)
    }
}

#Preview {
    ContentView(
        store: WalletStoreFactory.makePreview()
    )
}
