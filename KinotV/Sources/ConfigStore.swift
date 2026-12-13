import Combine
import Foundation

/// Конфиг источников для UI: ресурс бандла плюс правки из экрана настроек.
///
/// Правки хранятся целиком как JSON в `UserDefaults` — адреса и хосты можно
/// менять на приставке, без пересборки. «Сбросить» возвращает конфиг бандла.
@MainActor
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    @Published private(set) var config: SourcesConfig
    /// Конфиг бандла не прочитался — экран настроек показывает причину.
    let loadError: String?

    private init() {
        if let data = UserDefaults.standard.data(forKey: ConfigKeys.override),
           let saved = try? JSONDecoder().decode(SourcesConfig.self, from: data) {
            config = saved.fillingMissingListings(from: Self.bundleConfig())
            loadError = nil
        } else if let bundled = Self.bundleConfig() {
            config = bundled
            loadError = nil
        } else {
            config = .empty
            loadError = "нет ни sources.json, ни sources.example.json в бандле"
        }
    }

    /// Бандл всегда содержит пример без адресов (шаблон разметки и пустые
    /// `baseURLs`). `sources.json` появляется, если его собрал `setup.sh`.
    ///
    /// Поля, которых в `sources.json` ещё нет, берём из примера: `setup.sh` не
    /// дописывает новые ключи в уже созданный конфиг, и без этого раздел,
    /// добавленный в апке, молча остался бы без пути.
    private static func bundleConfig() -> SourcesConfig? {
        guard let real = SourcesConfig.bundled() else {
            return SourcesConfig.bundled("sources.example")
        }
        return real.fillingMissingListings(from: SourcesConfig.bundled("sources.example"))
    }

    func update(_ new: SourcesConfig) {
        config = new
        if let data = try? JSONEncoder().encode(new) {
            UserDefaults.standard.set(data, forKey: ConfigKeys.override)
        }
    }

    func reset() {
        UserDefaults.standard.removeObject(forKey: ConfigKeys.override)
        config = Self.bundleConfig() ?? .empty
    }

    /// Зеркала в порядке: запомненное рабочим, затем остальные.
    func baseURLs(for source: SourceConfig) -> [URL] {
        let all = source.baseURLs.compactMap(URL.init(string:))
        guard let working = UserDefaults.standard.string(forKey: ConfigKeys.workingBase(source.id)) else {
            return all
        }
        return all.filter { $0.absoluteString == working } + all.filter { $0.absoluteString != working }
    }

    func remember(baseURL: URL, for source: SourceConfig) {
        BaseURLPool(sourceID: source.id, urls: []).remember(baseURL)
    }
}

/// Собирает работающие источники из конфига. `DirectSource` есть всегда:
/// прямая ссылка не зависит ни от одного сайта.
@MainActor
enum SourceRegistry {
    static func make(_ store: ConfigStore) -> [VideoSource] {
        var sources: [VideoSource] = store.config.sources
            .filter { $0.enabled }
            .compactMap { config -> VideoSource? in
                switch config.kind {
                case "kinogo":
                    KinogoSource(config: config, baseURLs: store.baseURLs(for: config))
                default:
                    nil
                }
            }
        sources.append(DirectSource())
        return sources
    }
}
