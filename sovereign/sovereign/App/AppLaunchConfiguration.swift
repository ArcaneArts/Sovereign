//
//  AppLaunchConfiguration.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

struct BitcoinProviderConfiguration: Sendable {
    let mainnetBaseURL: URL
    let testnetBaseURL: URL
}

struct MonadRPCConfiguration: Sendable {
    let mainnetURL: URL
    let testnetURL: URL?
    let mainnetChainID: Int
    let testnetChainID: Int?
}

struct MonadHistoryProviderConfiguration: Sendable {
    let mainnetBaseURL: URL?
    let testnetBaseURL: URL?
    let apiKey: String?
}

struct MarketPriceConfiguration: Sendable {
    let baseURL: URL
    let bitcoinAssetID: String
    let monadAssetID: String
    let apiKey: String?
}

struct BreezSparkConfiguration: Sendable {
    let apiKey: String?
    let realTimeSyncServerURL: String?
    let lnurlDomain: String?

    var isEnabled: Bool {
        guard let apiKey else { return false }
        return apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}

struct AppLaunchConfiguration: Sendable {
    let resetLocalStore: Bool
    let cloudSyncEnabled: Bool
    let testnetEnabled: Bool
    let defaultNetwork: WalletNetwork
    let bitcoinProvider: BitcoinProviderConfiguration
    let monadRPC: MonadRPCConfiguration
    let monadHistory: MonadHistoryProviderConfiguration
    let marketPrices: MarketPriceConfiguration
    let breezSpark: BreezSparkConfiguration

    static func current() -> AppLaunchConfiguration {
        let arguments = ProcessInfo.processInfo.arguments
        let environment = ProcessInfo.processInfo.environment
        let isRunningUnderTests = environment["XCTestConfigurationFilePath"] != nil
        let testnetEnabled = !isRunningUnderTests && (
            arguments.contains("--enable-testnet")
            || environment["SOVEREIGN_ENABLE_TESTNET"] == "1"
        )
        let defaultNetwork: WalletNetwork = testnetEnabled && (
            arguments.contains("--default-testnet")
            || environment["SOVEREIGN_DEFAULT_NETWORK"]?.lowercased() == "testnet"
        ) ? .testnet : .mainnet

        return AppLaunchConfiguration(
            resetLocalStore: isRunningUnderTests || arguments.contains("--reset-local-store"),
            cloudSyncEnabled: !isRunningUnderTests && !arguments.contains("--disable-cloud-sync"),
            testnetEnabled: testnetEnabled,
            defaultNetwork: defaultNetwork,
            bitcoinProvider: BitcoinProviderConfiguration(
                mainnetBaseURL: URL(string: environment["SOVEREIGN_BITCOIN_MAINNET_API_URL"] ?? "https://blockstream.info/api")!,
                testnetBaseURL: URL(string: environment["SOVEREIGN_BITCOIN_TESTNET_API_URL"] ?? "https://blockstream.info/testnet/api")!
            ),
            monadRPC: MonadRPCConfiguration(
                mainnetURL: URL(string: environment["SOVEREIGN_MONAD_MAINNET_RPC_URL"] ?? "https://docs-demo.monad-mainnet.quiknode.pro/")!,
                testnetURL: environment["SOVEREIGN_MONAD_TESTNET_RPC_URL"].flatMap(URL.init(string:)),
                mainnetChainID: Int(environment["SOVEREIGN_MONAD_MAINNET_CHAIN_ID"] ?? "") ?? 143,
                testnetChainID: Int(environment["SOVEREIGN_MONAD_TESTNET_CHAIN_ID"] ?? "")
            ),
            monadHistory: MonadHistoryProviderConfiguration(
                mainnetBaseURL: environment["SOVEREIGN_MONAD_HISTORY_MAINNET_URL"].flatMap(URL.init(string:)),
                testnetBaseURL: environment["SOVEREIGN_MONAD_HISTORY_TESTNET_URL"].flatMap(URL.init(string:)),
                apiKey: environment["SOVEREIGN_MONAD_HISTORY_API_KEY"]
            ),
            marketPrices: MarketPriceConfiguration(
                baseURL: URL(string: environment["SOVEREIGN_MARKET_PRICE_API_URL"] ?? "https://api.coingecko.com/api/v3")!,
                bitcoinAssetID: environment["SOVEREIGN_BITCOIN_PRICE_ASSET_ID"] ?? "bitcoin",
                monadAssetID: environment["SOVEREIGN_MONAD_PRICE_ASSET_ID"] ?? "monad",
                apiKey: environment["SOVEREIGN_MARKET_PRICE_API_KEY"]
            ),
            breezSpark: BreezSparkConfiguration(
                apiKey: environment["SOVEREIGN_BREEZ_SPARK_API_KEY"],
                realTimeSyncServerURL: environment["SOVEREIGN_BREEZ_SPARK_SYNC_URL"],
                lnurlDomain: environment["SOVEREIGN_BREEZ_SPARK_LNURL_DOMAIN"]
            )
        )
    }
}
