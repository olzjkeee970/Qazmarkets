import SwiftUI

struct QuoteView: View {
    let instrument: Instrument
    let api: MarketAPI
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var quote: Quote?
    @State private var fetched: Date?
    @State private var error: String?
    @State private var busy = false
    @State private var refreshID = UUID()
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(instrument.name ?? instrument.symbol).font(.headline)
                        Text("\(instrument.exchange ?? api.exchange.rawValue) · \(instrument.category)").font(.subheadline).foregroundStyle(.secondary)
                        Text(quote.map { "\($0.priceText) \($0.price_unit ?? $0.currency ?? instrument.currency ?? "")" } ?? "—").font(.system(size: 36, weight: .semibold, design: .rounded)).monospacedDigit()
                        if let value = quote?.percent_change, let change = Double(value) {
                            Text("\(change >= 0 ? "+" : "")\(value)%").foregroundStyle(change >= 0 ? Color.green : Color.red).monospacedDigit()
                        }
                        if busy { ProgressView() }
                        if let error { Label(error, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
                        if quote != nil && error != nil { Text("Показана предыдущая полученная цена.").font(.caption).foregroundStyle(.orange) }
                    }.padding(.vertical, 12)
                }
                Section("Источник и время") {
                    LabeledContent("Источник", value: api.exchange.isUS ? "Twelve Data" : "Настроенный адаптер")
                    if let timestamp = quote?.timestamp { LabeledContent("Время котировки", value: Date(timeIntervalSince1970: TimeInterval(timestamp)).formatted(date: .abbreviated, time: .standard)) }
                    else if let datetime = quote?.datetime { LabeledContent("Время источника", value: datetime) }
                    else { Text("Время котировки не предоставлено").foregroundStyle(.secondary) }
                    if let fetched { LabeledContent("Получено", value: fetched.formatted(date: .abbreviated, time: .standard)) }
                    if let isin = instrument.isin { LabeledContent("ISIN", value: isin) }
                    Text("Цена может быть последней сделкой, закрытием или задержанной котировкой. Для облигаций единицы определяет источник. Не является ценой исполнения сделки.").font(.footnote).foregroundStyle(.secondary)
                }
                Section { Button("Обновить сейчас") { refreshID = UUID() }.disabled(busy || phase != .active) }
            }
            .navigationTitle(instrument.symbol)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
            .task(id: "\(phase)-\(refreshID)") {
                guard phase == .active else { busy = false; return }
                while !Task.isCancelled {
                    await fetch()
                    do { try await Task.sleep(for: .seconds(60)) } catch { break }
                }
            }
        }
    }
    @MainActor private func fetch() async {
        busy = true
        do {
            let newQuote = try await api.quote(instrument)
            guard !Task.isCancelled else { return }
            quote = newQuote; fetched = Date(); error = nil; busy = false
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription; busy = false
        }
    }
}
