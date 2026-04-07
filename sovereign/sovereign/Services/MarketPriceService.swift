//
//  MarketPriceService.swift
//  sovereign
//
//  Created by OpenAI Codex.
//

import Foundation

fileprivate struct MarketPriceCacheSnapshot: Codable, Hashable, Sendable {
    var spotQuotes: [String: MarketSpotPriceQuote]
    var historicalSeries: [String: [HistoricalPricePoint]]

    nonisolated init(
        spotQuotes: [String: MarketSpotPriceQuote] = [:],
        historicalSeries: [String: [HistoricalPricePoint]] = [:]
    ) {
        self.spotQuotes = spotQuotes
        self.historicalSeries = historicalSeries
    }
}

actor LocalMarketPriceStore {
    private let fileURL: URL

    init(fileURL: URL = LocalMetadataStore.defaultFileURL().deletingLastPathComponent().appendingPathComponent("market-prices.json")) {
        self.fileURL = fileURL
    }

    fileprivate func load(resetIfRequested: Bool) async -> MarketPriceCacheSnapshot {
        if resetIfRequested {
            try? FileManager.default.removeItem(at: fileURL)
            return MarketPriceCacheSnapshot()
        }

        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(MarketPriceCacheSnapshot.self, from: data)
        } catch {
            return MarketPriceCacheSnapshot()
        }
    }

    fileprivate func save(_ snapshot: MarketPriceCacheSnapshot) async throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }
}

actor MarketPriceService {
    private let configuration: MarketPriceConfiguration
    private let localStore: LocalMarketPriceStore
    private let session: URLSession
    private var cache = MarketPriceCacheSnapshot()
    private var hasLoadedCache = false

    init(
        configuration: MarketPriceConfiguration,
        localStore: LocalMarketPriceStore = LocalMarketPriceStore(),
        session: URLSession = .shared
    ) {
        self.configuration = configuration
        self.localStore = localStore
        self.session = session
    }

    func start(resetIfRequested: Bool) async {
        cache = await localStore.load(resetIfRequested: resetIfRequested)
        hasLoadedCache = true
    }

    func spotQuotes(for chains: [WalletChain]) async throws -> [WalletChain: MarketSpotPriceQuote] {
        await ensureLoaded()
        let requested = Array(Set(chains)).sorted { $0.rawValue < $1.rawValue }
        guard requested.isEmpty == false else { return [:] }

        let staleCutoff = Date().addingTimeInterval(-5 * 60)
        let freshCached = requested.compactMap { chain -> (WalletChain, MarketSpotPriceQuote)? in
            guard let quote = cache.spotQuotes[cacheKey(for: chain)], quote.updatedAt >= staleCutoff else {
                return nil
            }
            return (chain, quote)
        }

        if freshCached.count == requested.count {
            return Dictionary(uniqueKeysWithValues: freshCached)
        }

        let fetched = try await fetchSpotQuotesFromProvider(for: requested)
        for (chain, quote) in fetched {
            cache.spotQuotes[cacheKey(for: chain)] = quote
        }
        try? await localStore.save(cache)

        var resolved = Dictionary(uniqueKeysWithValues: freshCached)
        for (chain, quote) in fetched {
            resolved[chain] = quote
        }
        return resolved
    }

    func historicalPrices(for chains: [WalletChain], range: ChartRange, now: Date = .now) async throws -> [WalletChain: [HistoricalPricePoint]] {
        await ensureLoaded()
        let requested = Array(Set(chains)).sorted { $0.rawValue < $1.rawValue }
        guard requested.isEmpty == false else { return [:] }

        let staleCutoff = Date().addingTimeInterval(-30 * 60)
        var resolved: [WalletChain: [HistoricalPricePoint]] = [:]

        for chain in requested {
            let key = cacheKey(for: chain, range: range)
            if let cachedSeries = cache.historicalSeries[key], let lastPoint = cachedSeries.last, lastPoint.timestamp >= staleCutoff {
                resolved[chain] = cachedSeries
                continue
            }

            let fetched = try await fetchHistoricalSeriesFromProvider(for: chain, range: range, now: now)
            cache.historicalSeries[key] = fetched
            resolved[chain] = fetched
        }

        try? await localStore.save(cache)
        return resolved
    }

    private func ensureLoaded() async {
        guard hasLoadedCache == false else { return }
        cache = await localStore.load(resetIfRequested: false)
        hasLoadedCache = true
    }

    private func fetchSpotQuotesFromProvider(for chains: [WalletChain]) async throws -> [WalletChain: MarketSpotPriceQuote] {
        var components = URLComponents(url: configuration.baseURL.appending(path: "simple/price"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "ids", value: chains.compactMap(assetID(for:)).joined(separator: ",")),
            URLQueryItem(name: "vs_currencies", value: "usd"),
            URLQueryItem(name: "include_24hr_change", value: "true"),
        ]

        guard let url = components?.url else {
            return [:]
        }

        var request = URLRequest(url: url)
        if let apiKey = configuration.apiKey, apiKey.isEmpty == false {
            request.setValue(apiKey, forHTTPHeaderField: "x-cg-demo-api-key")
        }

        let (data, _) = try await session.data(for: request)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] ?? [:]
        let now = Date()

        return Dictionary(uniqueKeysWithValues: chains.compactMap { chain in
            guard
                let assetID = assetID(for: chain),
                let payload = object[assetID],
                let usdPrice = payload["usd"] as? Double
            else {
                return nil
            }

            return (
                chain,
                MarketSpotPriceQuote(
                    chain: chain,
                    usdPrice: usdPrice,
                    usd24hChangePercentage: payload["usd_24h_change"] as? Double,
                    updatedAt: now
                )
            )
        })
    }

    private func fetchHistoricalSeriesFromProvider(
        for chain: WalletChain,
        range: ChartRange,
        now: Date
    ) async throws -> [HistoricalPricePoint] {
        guard let assetID = assetID(for: chain) else { return [] }
        let startDate = range.startDate(relativeTo: now)

        var components = URLComponents(url: configuration.baseURL.appending(path: "coins/\(assetID)/market_chart/range"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "vs_currency", value: "usd"),
            URLQueryItem(name: "from", value: String(Int(startDate.timeIntervalSince1970))),
            URLQueryItem(name: "to", value: String(Int(now.timeIntervalSince1970))),
        ]

        guard let url = components?.url else {
            return []
        }

        var request = URLRequest(url: url)
        if let apiKey = configuration.apiKey, apiKey.isEmpty == false {
            request.setValue(apiKey, forHTTPHeaderField: "x-cg-demo-api-key")
        }

        let (data, _) = try await session.data(for: request)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let prices = object["prices"] as? [[Double]] ?? []

        return prices.compactMap { entry in
            guard entry.count >= 2 else { return nil }
            return HistoricalPricePoint(
                timestamp: Date(timeIntervalSince1970: entry[0] / 1_000),
                usdPrice: entry[1]
            )
        }
    }

    private func assetID(for chain: WalletChain) -> String? {
        switch chain {
        case .bitcoin:
            return configuration.bitcoinAssetID
        case .monad:
            return configuration.monadAssetID
        }
    }

    private func cacheKey(for chain: WalletChain) -> String {
        chain.rawValue
    }

    private func cacheKey(for chain: WalletChain, range: ChartRange) -> String {
        "\(chain.rawValue)|\(range.rawValue)"
    }
}
