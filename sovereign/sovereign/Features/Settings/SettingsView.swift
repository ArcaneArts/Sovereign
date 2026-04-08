//
//  SettingsView.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import SwiftUI

struct SettingsView: View {
    @Bindable var store: WalletSelectionStore

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sovereign settings")
                        .font(.headline)
                        .foregroundStyle(WalletTheme.primaryText)

                    Text("This is the home for app-wide preferences, custody controls, and operational settings as the wallet grows.")
                        .font(.subheadline)
                        .foregroundStyle(WalletTheme.secondaryText)
                }
                .padding(.vertical, 4)
                .listRowBackground(WalletTheme.cardFill)
            }

            Section("Safety") {
                NavigationLink {
                    BackupRestoreView(store: store, onDone: nil)
                } label: {
                    Label("Backup & Restore", systemImage: "icloud")
                }
            }

            Section(
                header: Text("About"),
                footer: Text("Sovereign is open source. The repository includes the current application code, architecture, and planning documents.")
            ) {
                Link(destination: URL(string: "https://github.com/ArcaneArts/Sovereign")!) {
                    Label("Open source on GitHub", systemImage: "arrow.up.right.square")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(WalletTheme.shellGradient.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done", action: store.dismissSettings)
            }
        }
    }
}
