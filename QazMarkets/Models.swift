import Foundation

enum Exchange: String, CaseIterable, Identifiable, Codable {
    case aix = "AIX", kase = "KASE", nasdaq = "NASDAQ", nyse = "NYSE"
    var id: String { rawValue }
    var isUS: Bool { self == .nasdaq || self == .nyse }
    var pages: [MarketPage] {
        switch self {
        case .aix: return [.init("Market Watch · котировки и листинг", "https://market.aixkz.com/")]
        case .kase: return [.init("Ход торгов", "https://kase.kz/ru/information/trades"), .init("Все ценные бумаги", "https://kase.kz/ru/investors/instruments/all"), .init("Результаты торгов", "https://kase.kz/ru/information/trading-results/daily"), .init("Облигации", "https://kase.kz/ru/investors/instruments/bonds")]
        case .nasdaq: return [.init("Акции · скринер", "https://www.nasdaq.com/market-activity/stocks/screener"), .init("Рынок акций", "https://www.nasdaq.com/market-activity/stocks"), .init("Freedom Holding · FRHC", "https://www.nasdaq.com/market-activity/stocks/frhc")]
        case .nyse: return [.init("Акции · листинг", "https://www.nyse.com/listings_directory/stock"), .init("ETF · листинг", "https://www.nyse.com/listings_directory/etf"), .init("Биржевые инструменты", "https://www.nyse.com/listings")]
        }
    }
}
struct MarketPage: Identifiable {
    let title: String
    let url: URL
    var id: String { url.absoluteString }
    init(_ title: String, _ url: String) { self.title = title; self.url = URL(string: url)! }
}
struct Instrument: Codable, Identifiable, Hashable {
    let symbol: String
    let name: String?
    let currency: String?
    let exchange: String?
    let type: String?
    let isin: String?
    var id: String { "\(exchange ?? "")|\(symbol)|\(isin ?? "")" }
    var category: String {
        let t = (type ?? "").lowercased()
        if t.contains("exchange-traded note") || t == "etn" { return "ETN" }
        if t.contains("etf") || t.contains("exchange-traded fund") { return "ETF" }
        if t.contains("bond fund") || t.contains("mutual fund") || t.contains("closed-end fund") { return "Фонды" }
        if t.contains("bond") || t.contains("debt") { return "Облигации" }
        if t.contains("stock") || t.contains("share") || t.contains("depositary") || t.contains("reit") { return "Акции" }
        return "Прочие"
    }
}
struct Quote: Codable {
    let symbol: String?
    let close: String?
    let currency: String?
    let datetime: String?
    let timestamp: Int?
    let percent_change: String?
    let exchange: String?
    let price_unit: String?
    var priceText: String { close ?? "—" }
}
struct CatalogEnvelope: Codable { let data: [Instrument] }
struct APIProblem: Codable { let status: String?; let message: String? }
struct MarketError: LocalizedError { let message: String; var errorDescription: String? { message } }
