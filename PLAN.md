# Sovereign Wallet Plan v6

## Summary
- Sovereign is an iPhone-first self-custody wallet organized around three top-level custody group types: `internal seed groups`, `imported groups`, and `hardware groups`.
- The app is now `overview-first`: launch opens the portfolio overview, and wallet detail is a real drill-in destination with native navigation.
- Current live chain scope is `Bitcoin` and `Monad`.
- Current highest-priority unfinished work:
  - `hardware wallets`
  - `theme and chart UX unification`
  - `Bitcoin Lightning` for internal Bitcoin wallets

## Locked Product Rules
- Importing a full `12-word` or `24-word` recovery phrase always creates or restores an `InternalSeedGroup`. It must never be routed into an `ImportedGroup`.
- Imported groups are for raw private-key style imports only in the current build:
  - `Bitcoin`: compressed `WIF` private key only
  - `Monad`: 32-byte hex private key only
- `Mainnet` is the default runtime. `Testnet` exists only behind a debug launch flag.
- `Bitcoin` live operational path is `BIP84`. `BIP86` remains deferred until the Taproot path is stable.
- `Monad` currently supports native `MON` only.
- Wallet removal is `archive-first`. Permanent delete is only available from archived state.
- Group-level backup status is the user-facing source of truth for secret-backed custody.
- Cloud backup is trusted over local encrypted secret state during restore.
- Automatic secret restore runs on app startup and foreground activation.

## Current Source-of-Truth Status
- **Completed**
  - Overview root screen with total portfolio value, wallet distribution, and wallet drill-in
  - Real navigation between overview and wallet detail
  - Wallet switcher with search and staged wallet creation
  - Local metadata persistence and CloudKit metadata sync
  - Encrypted internal seed vault storage with 12-word/24-word phrase generation and import
  - Encrypted imported-secret storage with iCloud backup
  - Live internal Bitcoin + Monad sync, receive, and send
  - Live imported Bitcoin + Monad sync, receive, send, and raw-key export
  - Portfolio aggregation, market-price fetching, and USD value/history charts
  - Wallet/group rename flows
  - Archive / restore / permanent delete flows for groups and wallets
  - Group-level backup status surfaced in the switcher and wallet detail
  - Dedicated `Backup & Restore` screen from the overview toolbar
  - Explicit iCloud / CloudKit availability guidance for backup and restore
  - Manual `Restore from iCloud` flow inside the app
  - Automatic internal/imported secret restore on launch and foreground activation
  - Cloud-backed secret restore now replaces differing local secret state automatically
  - Legacy placeholder groups cleaned up from active creation compatibility flows
- **Partially implemented / not product-complete**
  - Portfolio charts exist, but layout parity and zero-baseline behavior still need polish
  - Theme system exists, but colors and accent usage are still inconsistent
  - Hardware groups exist in the data model and UI, but remain placeholders
- **Not implemented**
  - Real hardware wallet pairing, discovery, signing, and watch-only restore
  - Bitcoin Lightning product flows
  - Advanced Bitcoin controls
  - Token support, Ethereum, Solana, WalletConnect, dapp browser, multisig, staking

## Current Product Model
### InternalSeedGroup
- One generated or imported BIP39 recovery phrase per group.
- Multiple internal seed groups are supported.
- Each group can contain multiple wallets across supported chains.
- Wallet creation inside an internal group allocates the next deterministic account index.
- Internal groups are fully provisioned today.
- Group backup status comes from the encrypted seed-vault backup path.

### ImportedGroup
- Standalone encrypted vault for imported sign-capable wallets.
- Multiple imported wallets may live in one group and may mix `Bitcoin` and `Monad`.
- Imported groups are fully provisioned today.
- Supported import formats in the current build:
  - `Bitcoin`: compressed `WIF` private key only
  - `Monad`: 32-byte hex private key only
- Group backup status is aggregated from the imported secrets in that group.

### HardwareGroup
- One physical hardware device per group.
- Group labels and wallet shell metadata are supported in the data model.
- Real hardware pairing, signing, and account discovery are not implemented yet.
- Current app behavior presents these wallets as `Not provisioned`.
- Backup status is `Not applicable`.

### WalletEntry
- A wallet belongs to a group and one chain.
- Stores chain, network, provenance, signing/watch-only capability, account index, derivation metadata, receive address metadata, sync/runtime state references, and archive state.
- Wallets default to `mainnet`.
- Archived wallets are hidden from normal overview totals, normal switcher sections, active selection restore, and compatible creation pickers.

## Current Architecture
### App Shell
- `AppShellView`
  - opens into overview
  - presents the wallet switcher, creation flow, send flow, QR sheet, and reveal/export sheets
- `OverviewView`
  - shows total portfolio USD value
  - shows total value history and wallet distribution
  - drills into wallet detail using real navigation
  - opens `Backup & Restore` from the overview toolbar
- `SelectedWalletView`
  - shows current wallet balance, sync state, receive address, QR/copy/share actions, and activity
  - exposes send for real internal and imported wallets
  - exposes recovery phrase reveal for internal wallets
  - exposes raw-key reveal/export for imported wallets
  - includes native management menu shortcuts
- `WalletSwitcherView`
  - sectioned by group
  - searchable across group name, wallet name, chain, and custody label
  - includes an `Archived` section for archived groups and wallets
  - exposes native menus for rename, archive, restore, delete, backup status, and retry backup

### Persistence + Sync
- `WalletMetadataRepository`
  - local metadata store
  - CloudKit metadata sync
- `SeedVaultRepository`
  - encrypted local seed vault storage
  - encrypted CloudKit backup path for internal seed material
  - backup retry, restore, and delete support
- `ImportedSecretRepository`
  - encrypted local imported-secret storage
  - encrypted CloudKit backup path for imported key material
  - backup retry, restore, and delete support
- `BackupRestoreService`
  - iCloud availability checks
  - automatic restore orchestration for internal and imported secret-backed custody
  - manual restore orchestration from the app UI
  - shared backup-state presentation rules for unavailable/restoring states
- `WalletSelectionStore`
  - current wallet selection
  - route state and wallet navigation path
  - runtime refresh scheduling
  - send flow handoff
  - rename/archive/delete logic
  - backup / restore screen state
  - automatic restore lifecycle hooks
  - selection fallback after archive/delete

### Chain And Portfolio Services
- `InternalWalletDerivationService`
  - deterministic internal-wallet derivation
  - imported Bitcoin WIF validation and P2WPKH address derivation
  - imported Monad hex-key validation and account derivation
- `WalletSyncService`
  - routes live internal and imported wallets to chain services
- `WalletSendService`
  - routes internal and imported wallet send preview/send actions
- `BitcoinChainService`
  - live Esplora sync and broadcast
  - supports HD internal wallets and single-address imported wallets
- `MonadChainService`
  - live RPC sync and broadcast
  - supports HD internal wallets and imported single-key wallets
- `PortfolioAggregationService`
  - reconstructs wallet and total USD value history
  - excludes archived wallets and hardware placeholders from live totals

## Current Defaults
- `Overview` is the permanent app home.
- `USD` is the only fiat display currency today.
- CloudKit currently syncs:
  - group metadata
  - wallet metadata
  - selection state
  - encrypted internal seed-vault material
  - encrypted imported-secret material
- Secret-backed restore currently prefers iCloud backup over differing local encrypted state.
- CloudKit does not yet sync full detailed transaction history caches.
- Detailed tx and portfolio chart caches remain local-first in the current implementation.
- Neutral utility glass controls stay native-looking; accent styling should be reserved for semantic emphasis as the theme pass continues.

## Implemented Management Behavior
### Rename
- Groups and wallets can be renamed from native in-place menus.
- Names are trimmed and must be non-empty.

### Archive / Restore
- Archiving a wallet hides it from:
  - overview totals
  - normal switcher sections
  - active selection restore
  - compatible creation pickers
- Archiving a group archives all child wallets.
- Restoring a group restores all child wallets.
- Restoring a wallet also reactivates its group.
- Archived items live in a dedicated `Archived` section inside the wallet switcher.

### Permanent Delete
- Permanent delete is only available from archived state.
- `Internal wallet`
  - removes wallet metadata and local runtime/cache state
  - keeps the group recovery phrase
- `Imported wallet`
  - removes wallet metadata and its encrypted imported secret
- `Hardware wallet`
  - removes watch-only metadata only
- `Internal group`
  - removes group metadata, child wallets, local caches, and encrypted seed-vault material
- `Imported group`
  - removes group metadata, child wallets, local caches, and encrypted imported secrets
- `Hardware group`
  - removes watch-only metadata and synced shell records only

### Selection Fallback
- If the selected wallet is archived or deleted, the app falls back to the most recently opened active wallet.
- If no active wallet remains, the app returns to overview without leaving a broken selection.

## Next Milestones
### 1. Hardware Wallets
- Implement `hardware groups` as the next real custody path.
- Scope:
  - Ledger-first
  - public account discovery
  - watch-only metadata restore across devices
  - Bitcoin signing in V1
  - clear device-required UX and unsupported-chain gating

### 2. Theme And Chart UX Unification
- Replace the current blue/purple dark theme with a warm bronze/orange system that works in both dark and light mode.
- Follow system appearance instead of forcing dark mode.
- Make neutral liquid-glass controls stay visually neutral.
- Unify value-chart layout between overview and wallet detail:
  - same card structure
  - large value inside the chart card
  - time-range buttons below the graph
  - explicit zero-baseline rendering for flat/zero series

### 3. Bitcoin Lightning
- Add Lightning only inside `internal Bitcoin wallets`.
- First Lightning milestone:
  - invoice receive
  - invoice pay
  - Lightning balance
  - Lightning activity
  - automatic liquidity/channel management through an LSP-backed model
- Imported and hardware wallets do not support Lightning in the first pass.

## Cross-Cutting Additions That Stay In The Plan
- **Threat model and security review**
  - document custody boundaries for internal, imported, and future hardware/Lightning paths
  - ensure no plaintext secrets reach logs, analytics, crash reports, or CloudKit metadata
  - keep all secret reveal/export actions behind device auth
- **Migration discipline**
  - maintain versioned migrations for metadata, runtime caches, encrypted vault envelopes, and future Lightning state
  - do not rely on ad hoc decoding fallbacks as the only compatibility strategy
- **Provider resilience**
  - add provider configuration, failure labeling, stale-data labeling, and failover hooks for Bitcoin, Monad, and market data
  - avoid product states that look current when data is stale or partial
- **Transaction safety**
  - reconcile pending sends safely after app relaunch
  - handle Bitcoin reorg/replacement and Monad nonce/broadcast retry failure states explicitly
- **Release hardening**
  - recovery-drill QA
  - multi-device restore QA
  - provider outage QA
  - privacy copy / disclosures / operational runbook before release

## Testing Status
- Covered by automated tests:
  - metadata merge/migration behavior
  - wallet network migration default to mainnet
  - creation-flow compatibility rules
  - internal seed group creation
  - mnemonic validation
  - quick status text using synced live balance
  - send-quote preparation
  - imported Bitcoin wallet creation + encrypted secret reveal
  - imported Monad wallet send-quote preparation
  - rename group / rename wallet flows
  - archive fallback to another active wallet
  - imported-group backup status on creation
  - internal secret restore preferring cloud-backed recovery phrase
  - imported secret restore preferring cloud-backed private key
  - archived groups excluded from existing-group compatibility
  - permanent delete of archived imported wallets
- Verified in Xcode:
  - project build succeeds
  - `sovereignTests` succeeds

## Known Limitations
- Hardware wallets are still placeholders in the current build.
- Imported Bitcoin support is intentionally narrow and only accepts compressed WIF inputs.
- Monad history depends on optional external history/indexer configuration; balance and send still work without it.
- Some chain-service files still produce concurrency warnings that should be cleaned up before a stricter Swift 6 migration pass.
- Bitcoin live send/sync is intentionally basic and does not yet include advanced controls.
