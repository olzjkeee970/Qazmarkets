import SwiftUI
import SafariServices

@main
struct QazMarketsApp: App {
    var body: some Scene { WindowGroup { HomeView() } }
}
struct Browser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
struct HomeView: View {
    @AppStorage("kaseFeed") private var kaseFeed = ""
    @AppStorage("aixFeed") private var aixFeed = ""
    @State private var key = KeyStore.read()
    @State private var exchange: Exchange = .aix
    @State private var showSettings = false
    @State private var page: MarketPage?
    @State private var selected: Instrument?
    @State private var catalog: [Instrument] = []
    @State private var cache: [Exchange: [Instrument]] = [:]
    @State private var query = ""
    @State private var category = "Все"
    @State private var error: String?
    @State private var busy = false
    @State private var reload = UUID()
    private var api: MarketAPI { .init(key: key, customURL: exchange == .aix ? aixFeed : kaseFeed, exchange: exchange) }
    private var filtered: [Instrument] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return catalog.filter { item in
            (category == "Все" || item.category == category) && (q.isEmpty || [item.symbol, item.name ?? "", item.isin ?? ""].contains { $0.localizedCaseInsensitiveContains(q) })
        }
    }
    private var categories: [String] { ["Все", "Акции", "Облигации", "ETF", "ETN", "Фонды", "Прочие"] }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Биржа", selection: $exchange) { ForEach(Exchange.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).padding()
                List {
                    Section("Официальные данные") {
                        ForEach(exchange.pages) { p in
                            Button { page = p } label: { Label(p.title, systemImage: "arrow.up.right.square") }
                        }
                        Text("Данные и задержка определяются биржей. Открываются внутри приложения.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if api.configured {
                        Section {
                            Picker("Тип инструмента", selection: $category) { ForEach(categories, id: \.self) { Text($0) } }
                            if busy { ProgressView("Загрузка каталога…") }
                            if let error { Text(error).font(.footnote).foregroundStyle(.orange) }
                            TextField("Поиск по тикеру, названию, ISIN", text: $query).textInputAutocapitalization(.never).autocorrectionDisabled()
                            Text("Найдено: \(filtered.count). Нажмите на инструмент для получения цены.").font(.caption).foregroundStyle(.secondary)
                            if exchange == .nasdaq {
                                Button { selected = .init(symbol: "FRHC", name: "Freedom Holding Corp.", currency: "USD", exchange: "NASDAQ", type: "Common Stock", isin: nil) } label: { Label("FRHC · быстрый доступ", systemImage: "star") }
                            }
                        } header: { Text("Каталог API · \(exchange.rawValue)") }
                        Section {
                            ForEach(filtered) { item in
                                Button { selected = item } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(item.symbol).font(.headline).foregroundStyle(.primary)
                                            Text(item.name ?? item.symbol).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing) {
                                            Text(item.currency ?? "—").font(.subheadline).foregroundStyle(.primary)
                                            Text(item.category).font(.caption2).foregroundStyle(.secondary)
                                        }
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } else {
                        Section("Нативный каталог") {
                            Text(exchange.isUS ? "Добавьте личный API-ключ Twelve Data для получения цен и поиска инструментов." : "Для нативных котировок нужен разрешённый API-поток биржи и адаптер JSON. Пока используйте официальные страницы выше.").font(.subheadline)
                            Button("Настроить источник") { showSettings = true }
                        }
                    }
                }.listStyle(.insetGrouped).refreshable { await load(force: true) }
            }
            .navigationTitle("QazMarkets")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Настройки") } }
            .task(id: reload) { await load(force: false) }
            .onChange(of: exchange) { _ in catalog = []; query = ""; category = "Все"; error = nil; reload = UUID() }
            .sheet(item: $page) { Browser(url: $0.url).ignoresSafeArea() }
            .sheet(item: $selected) { item in QuoteView(instrument: item, api: api) }
            .sheet(isPresented: $showSettings) {
                SettingsView(key: $key, kaseFeed: $kaseFeed, aixFeed: $aixFeed) {
                    cache = [:]; catalog = []; error = nil; reload = UUID()
                }
            }
        }
    }
    @MainActor private func load(force: Bool) async {
        let service = api; let market = exchange
        guard service.configured else { busy = false; return }
        if !force, let previous = cache[market] { catalog = previous; busy = false; return }
        busy = true; error = nil
        do {
            let result = try await service.catalog()
            guard !Task.isCancelled, market == exchange, service.key == api.key, service.customURL == api.customURL else { return }
            cache[market] = result; catalog = result; busy = false
        } catch {
            guard !Task.isCancelled, market == exchange, service.key == api.key, service.customURL == api.customURL else { return }
            self.error = "Каталог не обновлён: \(error.localizedDescription)"; busy = false
        }
    }
}
struct SettingsView: View {
    @Binding var key: String
    @Binding var kaseFeed: String
    @Binding var aixFeed: String
    let saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draftKey = ""
    @State private var draftKase = ""
    @State private var draftAix = ""
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("NASDAQ / NYSE") {
                    SecureField("Twelve Data API key", text: $draftKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Link("Получить API-ключ", destination: URL(string: "https://twelvedata.com/")!)
                    Text("Ключ хранится в Keychain. Лимиты и задержка зависят от тарифа.").font(.footnote)
                }
                Section("AIX / KASE · необязательно") {
                    TextField("AIX: HTTPS URL адаптера", text: $draftAix).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("KASE: HTTPS URL адаптера", text: $draftKase).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("Это адрес вашего совместимого JSON-сервиса, а не веб-сайта биржи. Контракт описан в README. Оставьте пустым для официальных страниц.").font(.footnote)
                }
                Section("Обновление") { Text("Котировка выбранного инструмента запрашивается каждые 60 секунд, пока его карточка открыта и приложение активно. В фоне непрерывного соединения нет.").font(.footnote) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Настройки")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Сохранить") { save() } }
            }
            .onAppear { draftKey = key; draftKase = kaseFeed; draftAix = aixFeed }
        }
    }
    private func save() {
        let newKey = draftKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let kz = draftKase.trimmingCharacters(in: .whitespacesAndNewlines)
        let aix = draftAix.trimmingCharacters(in: .whitespacesAndNewlines)
        for raw in [kz, aix] where !raw.isEmpty {
            guard let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { error = "Адрес адаптера должен быть HTTPS, без логина и параметров."; return }
        }
        do { try KeyStore.save(newKey); key = newKey; kaseFeed = kz; aixFeed = aix; saved(); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}
