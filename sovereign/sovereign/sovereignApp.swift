//
//  sovereignApp.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

@main
struct sovereignApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = WalletSelectionStore.live()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .tint(WalletTheme.accent)
                .task {
                    await store.start()
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await store.appDidBecomeActive()
                }
        }
    }
}
