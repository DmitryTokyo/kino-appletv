import Foundation
import Testing

/// Синхронизация с Gist: разбор ответов GitHub и обмен через `StubHTTP`.
///
/// Сети нет: проверяется то, что ломается молча — какой гист выбран, что
/// улетает в теле запроса и что покажет апка при отозванном токене.
@Suite("Gist: список просмотренного в облаке")
struct GistWatchTests {
    private let listJSON = """
    [
      {"id": "чужой", "files": {"notes.md": {"filename": "notes.md"}}},
      {"id": "g1", "files": {"kinotv-watchlist.json": {"filename": "kinotv-watchlist.json"}}}
    ]
    """.data(using: .utf8)!

    private let gistJSON = """
    {
      "id": "g1",
      "files": {
        "kinotv-watchlist.json": {
          "filename": "kinotv-watchlist.json",
          "content": "{\\"entries\\":[{\\"id\\":\\"123\\",\\"title\\":\\"Матрица\\",\\"sourceName\\":\\"Kinogo\\",\\"pageURL\\":\\"https://kinogo.ec/film/123.html\\",\\"watchedAt\\":\\"2026-11-28T07:56:20Z\\"}]}"
        }
      }
    }
    """.data(using: .utf8)!

    private func config() -> SyncConfig {
        SyncConfig(token: "test-token", gistFile: "kinotv-watchlist.json")
    }

    // MARK: - Разбор

    @Test("Гист ищется по имени файла, чужие пропускаются")
    func findsGist() {
        #expect(GistWatch.gistID(inList: listJSON, file: "kinotv-watchlist.json") == "g1")
        #expect(GistWatch.gistID(inList: listJSON, file: "нет-такого.json") == nil)
    }

    @Test("Содержимое файла достаётся из ответа гиста")
    func extractsContent() throws {
        let content = try #require(GistWatch.content(inGist: gistJSON, file: "kinotv-watchlist.json"))
        let list = try #require(WatchedList.decoded(from: Data(content.utf8)))

        #expect(list.count == 1)
        #expect(list.entries[0].title == "Матрица")
    }

    @Test("Пустой токен — синхронизация выключена")
    func emptyTokenIsOff() throws {
        let json = Data(#"{"token": "  "}"#.utf8)
        let decoded = try JSONDecoder().decode(SyncConfig.self, from: json)

        #expect(!decoded.isConfigured)
        // Имени файла в конфиге нет — берётся значение по умолчанию.
        #expect(decoded.gistFile == "kinotv-watchlist.json")
    }

    // MARK: - Обмен

    @Test("Гиста нет — создаётся приватный с текущим списком")
    func createsGist() async throws {
        let stub = try StubHTTP()
            .on("https://api.github.com/gists?per_page=100", body: Data("[]".utf8))
            .on("https://api.github.com/gists", body: gistJSON)

        var local = WatchedList()
        local.add(WatchedEntry(
            id: "123",
            title: "Матрица",
            sourceName: "Kinogo",
            pageURL: URL(string: "https://kinogo.ec/film/123.html")!
        ))

        let id = try await GistClient(config: config(), http: stub).create(local)
        #expect(id == "g1")

        let post = try #require(stub.requests.last)
        #expect(post.httpMethod == "POST")
        #expect(post.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")

        let body = try #require(post.httpBody)
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["public"] as? Bool == false)
        let files = try #require(object["files"] as? [String: Any])
        let file = try #require(files["kinotv-watchlist.json"] as? [String: Any])
        let content = try #require(file["content"] as? String)
        #expect(content.contains("Матрица"))
    }

    @Test("Список читается из гиста и сливается с локальным")
    func readsAndMerges() async throws {
        let stub = try StubHTTP()
            .on("https://api.github.com/gists/g1", body: gistJSON)

        let remote = try await GistClient(config: config(), http: stub).read(gistID: "g1")
        #expect(remote.count == 1)

        var local = WatchedList()
        local.add(WatchedEntry(
            id: "свой",
            title: "Свой фильм",
            sourceName: "Kinogo",
            pageURL: URL(string: "https://kinogo.ec/film/9.html")!
        ))

        let merged = WatchedList.merged(local, remote)
        #expect(merged.count == 2)
        #expect(merged.contains("123"))
        #expect(merged.contains("свой"))
    }

    @Test("Изменение уходит одним PATCH с g1им файлом")
    func updatesGist() async throws {
        let stub = try StubHTTP()
            .on("https://api.github.com/gists/g1", body: gistJSON)

        try await GistClient(config: config(), http: stub).update(gistID: "g1", list: WatchedList())

        let patch = try #require(stub.requests.last)
        #expect(patch.httpMethod == "PATCH")
        let body = try #require(patch.httpBody)
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let files = try #require(object["files"] as? [String: Any])
        #expect(files["kinotv-watchlist.json"] != nil)
    }

    @Test("Отозванный токен виден как 401, а не молчаливая пустота")
    func unauthorized() async throws {
        let stub = try StubHTTP()
            .on("https://api.github.com/gists?per_page=100", status: 401, body: Data("{}".utf8))

        await #expect(throws: GistError.self) {
            _ = try await GistClient(config: config(), http: stub).findGist()
        }

        do {
            _ = try await GistClient(config: config(), http: stub).findGist()
        } catch {
            #expect("\(error)" == "токен не принят (401)")
        }
    }

    @Test("Кривой JSON в гисте — ошибка, а не пустой список")
    func badContent() async throws {
        let broken = """
        {"id": "g1", "files": {"kinotv-watchlist.json": {"content": "не json"}}}
        """.data(using: .utf8)!
        let stub = try StubHTTP().on("https://api.github.com/gists/g1", body: broken)

        await #expect(throws: GistError.self) {
            _ = try await GistClient(config: config(), http: stub).read(gistID: "g1")
        }
    }

    @Test("Пустой файл в гисте — пустой список, а не ошибка")
    func emptyFileIsEmptyList() async throws {
        let empty = """
        {"id": "g1", "files": {"kinotv-watchlist.json": {"content": ""}}}
        """.data(using: .utf8)!
        let stub = try StubHTTP().on("https://api.github.com/gists/g1", body: empty)

        let list = try await GistClient(config: config(), http: stub).read(gistID: "g1")
        #expect(list.isEmpty)
    }
}
