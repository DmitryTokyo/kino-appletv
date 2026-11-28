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

    var baseURL: URL? { baseURLs.first.flatMap(URL.init(string:)) }

    /// Шаблон поиска → URL. Запрос попадает в query и кодируется `URLComponents`,
    /// поэтому кириллица и пробелы не ломают адрес.
    func searchURL(base: URL, query: String) -> URL? {
        guard let search, var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let parts = search.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = parts.first.map(String.init) ?? ""
        components.path = path.isEmpty ? "/" : path
        if parts.count > 1 {
            components.queryItems = parts[1].split(separator: "&").map { pair in
                let keyValue = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let value = keyValue.count > 1 ? String(keyValue[1]) : ""
                return URLQueryItem(
                    name: String(keyValue[0]),
                    value: value.replacingOccurrences(of: "{query}", with: query)
                )
            }
        }
        return components.url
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
