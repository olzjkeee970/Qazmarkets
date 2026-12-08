import Foundation
import Security

enum KeyStore {
    static let service = "kz.qazmarkets.data"
    static let account = "twelve-data"
    static func read() -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func save(_ key: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        if key.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw MarketError(message: "Не удалось удалить ключ из Keychain.") }
            return
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(key.utf8)]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query; item.merge(attributes) { _, new in new }; item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw MarketError(message: "Не удалось сохранить ключ в Keychain.") }
    }
}
struct MarketAPI {
    let key: String
    let customURL: String
    let exchange: Exchange
    var configured: Bool { exchange.isUS ? !key.isEmpty : !customURL.isEmpty }
    private func get<T: Decodable>(_ path: String, _ params: [URLQueryItem], as: T.Type) async throws -> T {
        guard configured else { throw MarketError(message: "Источник API не настроен.") }
        let root = exchange.isUS ? "https://api.twelvedata.com" : customURL
        guard let base = URL(string: root), base.scheme?.lowercased() == "https", base.host != nil, base.user == nil, base.password == nil, base.query == nil, base.fragment == nil, var parts = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false) else { throw MarketError(message: "Укажите корректный HTTPS-адрес API без параметров.") }
        parts.queryItems = params + (exchange.isUS ? [URLQueryItem(name: "apikey", value: key)] : [])
        guard let url = parts.url else { throw MarketError(message: "Неверный адрес запроса.") }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw MarketError(message: "Нет HTTP-ответа.") }
        if let error = try? JSONDecoder().decode(APIProblem.self, from: data), error.status == "error" { throw MarketError(message: error.message ?? "Ошибка поставщика данных.") }
        guard (200...299).contains(http.statusCode) else { throw MarketError(message: "HTTP \(http.statusCode). Проверьте доступ и лимиты API.") }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw MarketError(message: "Неожиданный формат данных поставщика.") }
    }
    func catalog() async throws -> [Instrument] {
        let market = [URLQueryItem(name: "exchange", value: exchange.rawValue)]
        if !exchange.isUS { return try await get("instruments", market, as: CatalogEnvelope.self).data }
        let venues = exchange == .nyse ? ["NYSE", "NYSE Arca", "NYSE American"] : ["NASDAQ"]
        func matches(_ name: String?) -> Bool {
            guard let name else { return false }
            return venues.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
        var all: [String: Instrument] = [:]
        let list = try await get("stocks", market, as: CatalogEnvelope.self).data
        for item in list where matches(item.exchange) { all[item.id] = item }
        // The ETF directory is downloaded once and filtered locally.
        let etfs = try await get("etfs", [], as: CatalogEnvelope.self).data
        for item in etfs where matches(item.exchange) {
            all[item.id] = Instrument(symbol: item.symbol, name: item.name, currency: item.currency, exchange: item.exchange, type: "ETF", isin: item.isin)
        }
        return all.values.sorted { $0.symbol.localizedStandardCompare($1.symbol) == .orderedAscending }
    }
    func quote(_ instrument: Instrument) async throws -> Quote {
        var params = [URLQueryItem(name: "symbol", value: instrument.symbol), URLQueryItem(name: "exchange", value: instrument.exchange ?? exchange.rawValue)]
        if !exchange.isUS, let isin = instrument.isin { params.append(.init(name: "isin", value: isin)) }
        let quote = try await get("quote", params, as: Quote.self)
        guard let close = quote.close, let value = Double(close), value.isFinite else { throw MarketError(message: "Поставщик не вернул цену этого инструмента.") }
        return quote
    }
}
