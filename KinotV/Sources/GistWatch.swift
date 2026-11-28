import Foundation

/// Разбор ответов GitHub и тела запросов к Gist API.
///
/// Здесь нет сети: всё сводится к JSON-объектам, поэтому «гист нашёлся»,
/// «гист чужой», «файл пропал» проверяются офлайн, без токена.
enum GistWatch {
    static let apiBase = URL(string: "https://api.github.com")!
    static let description = "KinotV: список просмотренного"

    /// id гиста, в котором лежит нужный файл. `GET /gists` отдаёт и чужие гисты
    /// пользователя — берём первый с нашим именем файла.
    static func gistID(inList data: Data, file: String) -> String? {
        guard let items = jsonArray(data) else { return nil }
        for item in items {
            guard let id = item["id"] as? String,
                  let files = item["files"] as? [String: Any],
                  files[file] != nil else { continue }
            return id
        }
        return nil
    }

    /// Содержимое файла из `GET /gists/{id}`.
    static func content(inGist data: Data, file: String) -> String? {
        guard let root = jsonObject(data),
              let files = root["files"] as? [String: Any],
              let entry = files[file] as? [String: Any] else { return nil }
        return entry["content"] as? String
    }

    static func id(inGist data: Data) -> String? {
        jsonObject(data)?["id"] as? String
    }

    /// Тело создания приватного гиста.
    static func createBody(file: String, content: String) -> Data {
        body([
            "description": description,
            "public": false,
            "files": [file: ["content": content]],
        ])
    }

    /// Тело обновления: `files` заменяет только указанный файл, прочие в гисте
    /// не трогаются.
    static func updateBody(file: String, content: String) -> Data {
        body(["files": [file: ["content": content]]])
    }

    private static func body(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func jsonArray(_ data: Data) -> [[String: Any]]? {
        try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    }
}

enum GistError: Error, CustomStringConvertible {
    /// GitHub ответил не 2xx: чаще всего 401 — токен отозван или без scope gist.
    case status(Int)
    /// Гист нашёлся, но список в нём не разобрался.
    case badContent

    var description: String {
        switch self {
        case .status(401): "токен не принят (401)"
        case .status(403): "GitHub не пустил (403)"
        case .status(404): "гист не найден (404)"
        case let .status(code): "GitHub ответил \(code)"
        case .badContent: "в гисте не список KinotV"
        }
    }
}

/// Обмен с Gist API: найти гист, прочитать список, записать.
///
/// Сеть — через `HTTPClient`, поэтому в тестах вместо GitHub работает `StubHTTP`.
struct GistClient {
    let config: SyncConfig
    private let http: any HTTPClient

    init(config: SyncConfig, http: any HTTPClient = HTTP()) {
        self.config = config
        self.http = http.with(headers: [
            "Authorization": "Bearer \(config.token)",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
        ])
    }

    /// id гиста со списком или nil, если такого ещё нет.
    func findGist() async throws -> String? {
        let (data, response) = try await http.data(for: request(path: "/gists?per_page=100"))
        try check(response)
        return GistWatch.gistID(inList: data, file: config.gistFile)
    }

    /// Список из гиста. Пустой файл — пустой список, кривой JSON — ошибка.
    func read(gistID: String) async throws -> WatchedList {
        let (data, response) = try await http.data(for: request(path: "/gists/\(gistID)"))
        try check(response)
        guard let content = GistWatch.content(inGist: data, file: config.gistFile) else {
            throw GistError.badContent
        }
        // Пустой файл (гист создан вручную) — это ещё не ошибка.
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return WatchedList() }
        guard let bytes = content.data(using: .utf8), let list = WatchedList.decoded(from: bytes) else {
            throw GistError.badContent
        }
        return list
    }

    func create(_ list: WatchedList) async throws -> String {
        var request = request(path: "/gists")
        request.httpMethod = "POST"
        request.httpBody = GistWatch.createBody(file: config.gistFile, content: text(of: list))
        let (data, response) = try await http.data(for: request)
        try check(response)
        guard let id = GistWatch.id(inGist: data) else { throw GistError.badContent }
        return id
    }

    func update(gistID: String, list: WatchedList) async throws {
        var request = request(path: "/gists/\(gistID)")
        request.httpMethod = "PATCH"
        request.httpBody = GistWatch.updateBody(file: config.gistFile, content: text(of: list))
        let (_, response) = try await http.data(for: request)
        try check(response)
    }

    // MARK: - Служебное

    private func text(of list: WatchedList) -> String {
        guard let data = list.encoded() else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private func request(path: String) -> URLRequest {
        var components = URLComponents(url: GistWatch.apiBase, resolvingAgainstBaseURL: false)
        let parts = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        components?.path = String(parts[0])
        if parts.count > 1 { components?.query = String(parts[1]) }
        var request = URLRequest(url: components?.url ?? GistWatch.apiBase)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private func check(_ response: HTTPURLResponse) throws {
        guard (200..<300).contains(response.statusCode) else {
            throw GistError.status(response.statusCode)
        }
    }
}
