# Sovereign Wallet Plan v9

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
- Generic hardware-wallet support is planned around `watch-only public metadata + PSBT signing`, not around any single vendor transport or SDK.
- Wallet removal is `archive-first`. Permanent delete is only available from archived state.
- Group-level backup status is the user-facing source of truth for secret-backed custody.
- Cloud backup is trusted over local encrypted secret state during restore.
- Automatic secret restore runs on app startup and foreground activation.
- Deterministic secret-share export and recovery apply only to `InternalSeedGroup`.
- Secret-share export is additive and does not replace normal recovery-phrase reveal/import.
- Secret-share export defaults to `3 of 5`, with user-selectable `threshold` and `total shares` in the range `2...128`.
- Secret shares use a Sovereign-owned envelope format with a visible set fingerprint, threshold, total count, and share index.
- Secret-share export uses `Base64URL` payloads without padding, while recovery remains backward-compatible with legacy hex payloads.
- Secret shares may be plain or password-encrypted per share, and `Combine shares` recovery accepts QR scan or pasted share code.
- Encrypted-share recovery reuses previously successful passwords for the current recovery session before prompting again.

## Current Source-of-Truth Status
- **Completed**
  - Overview root screen with total portfolio value, wallet distribution, and wallet drill-in
  - Real navigation between overview and wallet detail
  - Dedicated `Settings` screen from the overview toolbar
  - Settings now acts as the shell for app-level options and operational controls
  - Settings includes an external link to the open-source GitHub repository
  - Wallet switcher with a floating `Active / Archived` switcher, search, and staged wallet creation
  - Local metadata persistence and CloudKit metadata sync
  - Encrypted internal seed vault storage with 12-word/24-word phrase generation and import
  - Deterministic secret-share export for internal seed groups
  - Dedicated `Combine shares` onboarding step for internal seed groups
  - Encrypted imported-secret storage with iCloud backup
  - Live internal Bitcoin + Monad sync, receive, and send
  - Live imported Bitcoin + Monad sync, receive, send, and raw-key export
  - Internal account discovery for restored/generated internal seed groups across Bitcoin and Monad
  - Incremental internal account discovery during recurring sync for all internal seed groups
  - Portfolio aggregation, market-price fetching, and USD value/history charts
  - Wallet/group rename flows
  - Archive / restore / permanent delete flows for groups and wallets
  - Group-level backup status surfaced in the switcher and wallet detail
  - Dedicated `Backup & Restore` screen inside `Settings`
  - Explicit iCloud / CloudKit availability guidance for backup and restore
  - Manual `Restore from iCloud` flow inside the app
  - Automatic internal/imported secret restore on launch and foreground activation
  - Cloud-backed secret restore now replaces differing local secret state automatically
  - Legacy placeholder groups cleaned up from active creation compatibility flows
  - Watch-only hardware Bitcoin groups from imported public account metadata
  - Hardware public-account import via descriptor or account xpub paste/scan
  - Hardware watch-only receive, balance, activity, overview inclusion, and CloudKit metadata restore
- **Partially implemented / not product-complete**
  - Portfolio charts exist, but layout parity and zero-baseline behavior still need polish
  - Theme system exists, but colors and accent usage are still inconsistent
  - Hardware support is now live for watch-only Bitcoin imports, but send/signing and vendor adapters are still deferred
- **Not implemented**
  - PSBT-based Bitcoin hardware signing flow
  - Vendor-specific hardware adapters such as Ledger BLE or QR/file signers
  - Bitcoin Lightning product flows
  - Advanced Bitcoin controls
  - Token support, Ethereum, Solana, WalletConnect, dapp browser, multisig, staking

## Current Product Model
### InternalSeedGroup
- One generated or imported BIP39 recovery phrase per group.
- The group recovery phrase can also be exported as deterministic secret shares.
- Multiple internal seed groups are supported.
- Each group can contain multiple wallets across supported chains.
- Wallet creation inside an internal group allocates the next deterministic account index.
- Internal groups are fully provisioned today.
- Group backup status comes from the encrypted seed-vault backup path.
- Recovery into a new internal group supports:
  - create a new phrase
  - import a full phrase
  - combine valid secret shares back into the phrase
- Internal groups now auto-discover additional Bitcoin and Monad account indexes with balance or history after creation/recovery and during sync.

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
- Hardware groups now provision from imported Bitcoin public account metadata.
- Supported import formats in the current build:
  - output descriptor preferred
  - account xpub fallback
- Current hardware direction is `Bitcoin-first`, using watch-only public account metadata plus PSBT signing rather than direct device-specific custody logic in the app shell.
- Vendor integrations such as Ledger BLE should plug in as adapters under that generic signer boundary, not define the core product model.
- Current build supports `mainnet`, `Bitcoin`, and `BIP84` only for hardware imports.
- Hardware wallets are live as watch-only wallets for receive, sync, activity, and overview totals.
- Hardware signing is not implemented yet; send remains unavailable until the PSBT block ships.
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
  - presents the wallet switcher, settings, creation flow, send flow, QR sheet, and reveal/export sheets
- `OverviewView`
  - shows total portfolio USD value
  - shows total value history and wallet distribution
  - drills into wallet detail using real navigation
  - opens `Settings` from the overview toolbar
- `SettingsView`
  - is the app-level home for settings and operational controls
  - links to `Backup & Restore`
  - includes a button that opens the public GitHub source repository
- `SelectedWalletView`
  - shows current wallet balance, sync state, receive address, QR/copy/share actions, and activity
  - exposes send for real internal and imported wallets
  - exposes receive/QR and explicit watch-only messaging for imported hardware Bitcoin wallets
  - exposes recovery phrase reveal for internal wallets
  - exposes secret-share export for internal wallets
  - exposes raw-key reveal/export for imported wallets
  - includes native management menu shortcuts
- `WalletSwitcherView`
  - sectioned by group
  - searchable across group name, wallet name, chain, and custody label
  - uses a floating top-center `Active / Archived` switcher instead of rendering both states in one list
  - renders wallets as in-group rows rather than nested wallet cards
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
- `SecretShareService`
  - deterministic GF(256) share generation and reconstruction
  - Sovereign share-envelope encode/decode
  - Base64URL export payloads with legacy hex import compatibility
  - optional per-share password encryption with PBKDF2-HMAC-SHA256 and AES-GCM
  - collected-share validation and phrase recovery for internal-group onboarding
- `WalletSelectionStore`
  - current wallet selection
  - route state and wallet navigation path
  - runtime refresh scheduling
  - send flow handoff
  - rename/archive/delete logic
  - backup / restore screen state
  - automatic restore lifecycle hooks
  - selection fallback after archive/delete
  - internal seed-group account discovery orchestration

### Chain And Portfolio Services
- `InternalWalletDerivationService`
  - deterministic internal-wallet derivation
  - imported Bitcoin WIF validation and P2WPKH address derivation
  - imported Monad hex-key validation and account derivation
- `HardwarePublicAccountImportService`
  - validates and normalizes hardware Bitcoin descriptor/xpub imports
  - derives watch-only BIP84 receive/change addresses from synced public metadata
- `InternalAccountDiscoveryService`
  - incrementally discovers the next internal Bitcoin and Monad accounts with balance or activity
  - persists newly found wallet entries after creation/recovery and during recurring sync
- `WalletSyncService`
  - routes live internal, imported, and watch-only hardware wallets to chain services
- `WalletSendService`
  - routes internal and imported wallet send preview/send actions
  - explicitly blocks watch-only hardware wallets until PSBT signing support exists
- `BitcoinChainService`
  - live Esplora sync and broadcast
  - supports HD internal wallets, single-address imported wallets, and watch-only hardware BIP84 account metadata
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
- Archived items live behind the switcher’s dedicated `Archived` segment.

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
- Continue the generic `Bitcoin hardware wallet foundation` from the shipped watch-only slice into signing support.
- Scope:
  - PSBT-based send/signing boundary for hardware wallets
  - hardware signer adapter architecture for vendor-specific transports and flows
  - clear unsupported-chain gating and device-required UX
- Locked direction for this milestone:
  - `Bitcoin-first`
  - `watch-only public metadata + PSBT signing` is the generic contract
  - vendor/device transport is an adapter detail, not the core model
  - direct Ledger BLE support is deferred until there is a maintained integration path or an internal fork we are willing to own
- Expected execution order:
  - shipped: watch-only hardware groups from descriptor/xpub public account metadata
  - next: support PSBT export / signed-PSBT import inside the send flow
  - then add vendor adapters such as Ledger BLE, QR-based signers, or file-based signers on top of that shared contract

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
  - deterministic secret-share polynomial evaluation vector
  - deterministic secret-share encoding vector
  - default `3 of 5` secret-share export and threshold recovery
  - encrypted secret-share password protection and recovery
  - mixed-set and duplicate-share rejection during secret-share recovery
  - combine-shares creation flow for internal seed groups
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
- Secret shares are not stored in CloudKit or local vault files; they are export/recovery artifacts only.
- Imported Bitcoin support is intentionally narrow and only accepts compressed WIF inputs.
- Monad history depends on optional external history/indexer configuration; balance and send still work without it.
- Some chain-service files still produce concurrency warnings that should be cleaned up before a stricter Swift 6 migration pass.
- Bitcoin live send/sync is intentionally basic and does not yet include advanced controls.
