import Foundation

/// Настройки синхронизации списка с приватным Gist.
///
/// Файл `config/sync.json` лежит только на машине разработчика (в `.gitignore`)
/// и попадает в бандл копией на сборке — как `sources.json`. Нет файла —
/// синхронизация выключена, список живёт локально и апка работает как раньше.
struct SyncConfig: Codable, Equatable {
    /// Токен GitHub с правом только `gist`.
    var token: String
    /// Имя файла внутри гиста. По нему гист и находится — id нигде не хранится.
    var gistFile: String = "kinotv-watchlist.json"

    var isConfigured: Bool {
        !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(token: String, gistFile: String = "kinotv-watchlist.json") {
        self.token = token
        self.gistFile = gistFile
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        token = try container.decode(String.self, forKey: .token)
        gistFile = try container.decodeIfPresent(String.self, forKey: .gistFile) ?? "kinotv-watchlist.json"
    }

    static func bundled(_ name: String = "sync", in bundle: Bundle = .main) -> SyncConfig? {
        guard let url = bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let config = try? JSONDecoder().decode(SyncConfig.self, from: data),
              config.isConfigured else { return nil }
        return config
    }

    /// Конфиг из файла — для скриптов и отладки, без бандла.
    static func file(_ path: String) -> SyncConfig? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? JSONDecoder().decode(SyncConfig.self, from: data)
    }
}
