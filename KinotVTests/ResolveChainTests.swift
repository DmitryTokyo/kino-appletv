import Foundation
import Testing

/// Цепочка целиком, какой её видит кнопка «Смотреть»: страница → embed → блоб →
/// POST за ссылкой. Сеть подменена записанными ответами, поэтому проверяется
/// стык, который не виден ни одному тесту по отдельности: заголовки, тело
/// запроса и сборка `ResolvedStream`.
@Suite("resolve(): вся цепочка без сети")
struct ResolveChainTests {
    private let pageURL = URL(string: "https://kinogo.ec/24797--matrica-perezagruzka.html")!
    private let baseURL = URL(string: "https://kinogo.ec")!

    private func stub() throws -> StubHTTP {
        try StubHTTP()
            .on("https://kinogo.ec/24797--matrica-perezagruzka.html", fixture: "movie.html")
            .on("https://cinemar.cc/embed/45560/", fixture: "embed.html")
            .on("https://cinemar.cc/api/playlist/load", fixture: "stream.json")
    }

    @Test("От страницы фильма до ссылки на HLS")
    func fullChain() async throws {
        let stub = try stub()
        let stream = try await KinogoExtractor(config: .kinogo(), client: stub).resolve(pageURL: pageURL, baseURL: baseURL)

        #expect(
            stream.url.absoluteString
                == "https://host.cinemap.cc/movies/1ee41bbab1a27ed65c3725f8f9db7488782a4ff7/"
                + "28b905b127f751fc4a43cee54b20864a:2026112707/hls.m3u8"
        )
        #expect(stream.headers["Referer"] == "https://cinemar.cc/")
        #expect(stream.headers["User-Agent"] == HTTP.defaultUserAgent)
        // Старый плеер отдаёт субтитры в ответе API: имена и пути `.vtt`.
        #expect(stream.subtitles.map(\.name) == ["Русский", "English"])
        #expect(
            stream.subtitles.first?.url.absoluteString
                == "https://cinemar.cc/static/subtitle/560/45560/"
                + "1ee41bbab1a27ed65c3725f8f9db7488782a4ff7/rus.vtt"
        )
        #expect(stream.duration == 8220)
        // Имя плеера приходит из того же места, где выбран ответивший кандидат.
        #expect(stream.player == "cinemar")
    }

    @Test("Три запроса: страница, embed, API — с нужными Referer")
    func requestsAndHeaders() async throws {
        let stub = try stub()
        _ = try await KinogoExtractor(config: .kinogo(), client: stub).resolve(pageURL: pageURL, baseURL: baseURL)

        #expect(stub.requests.count == 3)
        // Страницу просим с Referer сайта, embed — с Referer страницы.
        #expect(stub.requests[0].value(forHTTPHeaderField: "Referer") == "https://kinogo.ec")
        #expect(
            stub.requests[1].value(forHTTPHeaderField: "Referer")
                == "https://kinogo.ec/24797--matrica-perezagruzka.html"
        )
    }

    @Test("В API уходит POST с JSON-строкой озвучки, а не объектом")
    func apiRequestShape() async throws {
        let stub = try stub()
        _ = try await KinogoExtractor(config: .kinogo(), client: stub).resolve(pageURL: pageURL, baseURL: baseURL)

        let api = try #require(stub.requests.last)
        #expect(api.httpMethod == "POST")
        #expect(api.url?.absoluteString == "https://cinemar.cc/api/playlist/load")
        #expect(api.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(api.value(forHTTPHeaderField: "Origin") == "https://cinemar.cc/")
        #expect(
            api.value(forHTTPHeaderField: "Referer")?.hasPrefix("https://cinemar.cc/embed/45560/")
                == true
        )

        // Сервер ждёт `"<data>"` — строку в кавычках. Объект или голые символы
        // без кавычек дают 400, который в апке выглядит как «Поток не нашёлся».
        let sent = try JSONDecoder().decode(String.self, from: try #require(api.httpBody))
        #expect(sent.hasPrefix("hrLn9qoQw8Zm"))
    }

    @Test("Плеер не отдал плейлист — playlistNotFound")
    func missingPlaylist() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/24797--matrica-perezagruzka.html", fixture: "movie.html")
            .on("https://cinemar.cc/embed/45560/", fixture: "blocked.html")

        await #expect(throws: KinogoError.self) {
            try await KinogoExtractor(config: .kinogo(), client: stub).resolve(pageURL: pageURL, baseURL: baseURL)
        }
    }

    @Test("API ответил 500 — apiFailed, а не пустая ссылка")
    func apiFailure() async throws {
        let stub = try stub().on("https://cinemar.cc/api/playlist/load", status: 500, body: Data())

        await #expect(throws: KinogoError.self) {
            try await KinogoExtractor(config: .kinogo(), client: stub).resolve(pageURL: pageURL, baseURL: baseURL)
        }
    }
}
