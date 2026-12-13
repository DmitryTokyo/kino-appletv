import Foundation

/// Один источник из `config/sources.json`.
///
/// Домены и пути живут только здесь: в коде и скриптах нет ни одного адреса
/// сайта, это проверяет `tools/check-config.sh`. Клоны перечислены в `baseURLs`
/// по порядку — первый живой запоминается в `UserDefaults` (см. `BaseURLPool`).
struct SourceConfig: Codable, Identifiable, Hashable {
    let id: String
    /// Реализация в приложении: «kinogo». Неизвестный kind пропускается —
    /// так можно положить в конфиг источник, который ещё не портирован.
    let kind: String
    var name: String
    var enabled: Bool
    /// Зеркала сайта в порядке предпочтения.
    var baseURLs: [String]
    /// Домены плеера, которые встречаются на странице фильма.
    var playerHosts: [String]
    /// Шаблон поиска с `{query}`: `/?do=search&story={query}`. Пусто у
    /// источника, который ещё не портирован (Rezka).
    var search: String?
    /// Путь API плеера, который отдаёт мастер-плейлист.
    var playlistAPI: String?
    /// Первая страница новинок: `/v1new/`. Пусто — источник их не отдаёт.
    /// Поля появились позже конфигов, сохранённых в «Настройках», поэтому они
    /// необязательные: недостающие значения `ConfigStore` берёт из бандла.
    var novelties: String?
    /// Страница новинок дальше первой: `/v1new/page/{page}/`.
    var noveltiesPage: String?
    /// Первая страница фильмов: `/filmy/`. Пусто — источник их не отдаёт.
    var films: String?
    /// Страница фильмов дальше первой: `/filmy/page/{page}/`.
    var filmsPage: String?
    /// Первая страница сериалов: `/serialy/`. Пусто — источник их не отдаёт.
    var serials: String?
    /// Страница сериалов дальше первой: `/serialy/page/{page}/`.
    var serialsPage: String?
    /// Список подборок: `/podborki.html`. Пусто — источник их не отдаёт.
    /// Дальше первой страницы конфиг не нужен: адрес каждой подборки приходит
    /// ссылкой с плашки, а страницы подборки листаются тем же путём.
    var collections: String?

    var baseURL: URL? { baseURLs.first.flatMap(URL.init(string:)) }

    /// Шаблон поиска → URL. Запрос попадает в query и кодируется `URLComponents`,
    /// поэтому кириллица и пробелы не ломают адрес.
    func searchURL(base: URL, query: String) -> URL? {
        guard let search else { return nil }
        return url(base: base, template: search, values: ["query": query])
    }

    /// Страница новинок: первая — `novelties`, дальше — `noveltiesPage`.
    /// Пусто — шаблон не настроен.
    func noveltiesURL(base: URL, page: Int) -> URL? {
        noveltiesSection?.url(base: base, page: page)
    }

    /// Новинки как раздел общего вида: лента и фильтры не знают, что раздел
    /// называется «новинки», — им нужны только пути.
    var noveltiesSection: CatalogSection? {
        guard let novelties, let noveltiesPage else { return nil }
        return CatalogSection(
            id: "novelties",
            title: "Новинки",
            firstPage: novelties,
            pageTemplate: noveltiesPage
        )
    }

    /// Фильмы: весь каталог источника, те же лента и фильтры, что у новинок.
    /// Свой путь и свой `pageID` фильтров (`cat__filmy`), поэтому это вторая
    /// запись, а не параметр ленты.
    var filmsSection: CatalogSection? {
        guard let films, let filmsPage else { return nil }
        return CatalogSection(
            id: "films",
            title: "Фильмы",
            firstPage: films,
            pageTemplate: filmsPage
        )
    }

    /// Разделы каталога, у которых есть пути в конфиге: от них зависят меню,
    /// лента и шаги диагностики.
    var sections: [CatalogSection] {
        [noveltiesSection, filmsSection, serialsSection].compactMap { $0 }
    }

    /// Сериалы: тот же вид раздела, что фильмы и новинки, со своим `pageID`
    /// фильтров (`cat__serialy`).
    var serialsSection: CatalogSection? {
        guard let serials, let serialsPage else { return nil }
        return CatalogSection(
            id: "serials",
            title: "Сериалы",
            firstPage: serials,
            pageTemplate: serialsPage
        )
    }

    /// Страница фильмов: первая — `films`, дальше — `filmsPage`.
    func filmsURL(base: URL, page: Int) -> URL? {
        filmsSection?.url(base: base, page: page)
    }

    /// Страница сериалов: первая — `serials`, дальше — `serialsPage`.
    func serialsURL(base: URL, page: Int) -> URL? {
        serialsSection?.url(base: base, page: page)
    }

    /// Список подборок: путь из конфига. Адрес каждой подборки приходит
    /// ссылкой с плашки, поэтому шаблон здесь один.
    func collectionsURL(base: URL) -> URL? {
        guard let collections, !collections.isEmpty else { return nil }
        return url(base: base, template: collections, values: [:])
    }

    /// Шаблон пути с подстановками `{имя}` → URL. Подстановки есть и в пути
    /// (`/v1new/page/{page}/`), и в query (`story={query}`); кириллица и
    /// пробелы кодируются `URLComponents`.
    func url(base: URL, template: String, values: [String: String]) -> URL? {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let parts = template.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = expand(parts.first.map(String.init) ?? "", values)
        components.path = path.isEmpty ? "/" : path
        if parts.count > 1 {
            let query = String(parts[1])
            components.queryItems = query.split(separator: "&").map { pair in
                let keyValue = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let value = keyValue.count > 1 ? String(keyValue[1]) : ""
                return URLQueryItem(
                    name: expand(String(keyValue[0]), values),
                    value: expand(value, values)
                )
            }
        }
        return components.url
    }

    /// `{page}` → «2»: неизвестные подстановки остаются как есть — тогда URL
    /// собирается с ними и сразу видно, что в шаблоне опечатка.
    private func expand(_ text: String, _ values: [String: String]) -> String {
        values.reduce(text) { result, pair in
            result.replacingOccurrences(of: "{\(pair.key)}", with: pair.value)
        }
    }

    /// `appendingPathComponent` сам добавит слэш, ведущий здесь лишний.
    var playlistAPIPath: String {
        guard let playlistAPI, !playlistAPI.isEmpty else { return "" }
        return playlistAPI.hasPrefix("/") ? String(playlistAPI.dropFirst()) : playlistAPI
    }
}

struct SourcesConfig: Codable, Hashable {
    var version: Int
    var sources: [SourceConfig]

    static let empty = SourcesConfig(version: 0, sources: [])

    /// Конфиг из бандла. Основной файл — `sources.json`, без него берём
    /// `sources.example.json` (он всегда в бандле, но без адресов).
    static func bundled(_ name: String = "sources", in bundle: Bundle = .main) -> SourcesConfig? {
        guard let url = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SourcesConfig.self, from: data)
    }

    /// Конфиг из файла — для `tools/kinogo/probe.swift`, без бандла.
    static func file(_ path: String) -> SourcesConfig? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? JSONDecoder().decode(SourcesConfig.self, from: data)
    }

    /// Первый включённый источник нужного вида — с него начинается диагностика.
    func first(kind: String) -> SourceConfig? {
        sources.first { $0.enabled && $0.kind == kind }
    }

    /// Новые необязательные поля (адреса разделов) появились позже сохранённых
    /// в «Настройках» конфигов. Без них источник молча теряет разделы, поэтому
    /// недостающее берём из конфига бандла по `id`; правки человека не трогаем.
    func fillingMissingListings(from bundle: SourcesConfig?) -> SourcesConfig {
        guard let bundle else { return self }
        var merged = self
        for index in merged.sources.indices {
            guard let base = bundle.sources.first(where: { $0.id == merged.sources[index].id }) else {
                continue
            }
            if merged.sources[index].novelties == nil {
                merged.sources[index].novelties = base.novelties
            }
            if merged.sources[index].noveltiesPage == nil {
                merged.sources[index].noveltiesPage = base.noveltiesPage
            }
            if merged.sources[index].films == nil {
                merged.sources[index].films = base.films
            }
            if merged.sources[index].filmsPage == nil {
                merged.sources[index].filmsPage = base.filmsPage
            }
            if merged.sources[index].serials == nil {
                merged.sources[index].serials = base.serials
            }
            if merged.sources[index].serialsPage == nil {
                merged.sources[index].serialsPage = base.serialsPage
            }
            if merged.sources[index].collections == nil {
                merged.sources[index].collections = base.collections
            }
        }
        return merged
    }
}

/// Ключи `UserDefaults`, общие для апки и настроек.
enum ConfigKeys {
    /// Правки из экрана настроек: весь конфиг как JSON.
    static let override = "sources.override"

    static func workingBase(_ id: String) -> String { "sources.workingBase.\(id)" }
}

/// Зеркала одного источника: запомненное рабочим — первым.
///
/// `UserDefaults` потокобезопасен, поэтому пул можно дёргать из фоновых задач
/// поиска и resolve без `@MainActor`.
struct BaseURLPool {
    let sourceID: String
    let urls: [URL]

    /// Ставит зеркало первым в следующий раз: смена домена переживает перезапуск.
    func remember(_ url: URL) {
        UserDefaults.standard.set(url.absoluteString, forKey: ConfigKeys.workingBase(sourceID))
    }
}
