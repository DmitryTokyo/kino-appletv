import Foundation
import Testing

@Suite("Прямая ссылка: без сайтов и экстракторов")
struct DirectSourceTests {
    private let source = DirectSource()

    @Test("Ссылка на поток превращается в один фильм")
    func httpsLink() async throws {
        let movies = try await source.search("  https://cdn.example/film.mp4 ")

        #expect(movies.count == 1)
        #expect(movies[0].id == "https://cdn.example/film.mp4")
        #expect(movies[0].pageURL.absoluteString == "https://cdn.example/film.mp4")
        #expect(movies[0].title == "film.mp4")
        #expect(movies[0].sourceName == "Ссылка")
        #expect(movies[0].countries.isEmpty)
    }

    @Test("Не ссылка — пустая выдача")
    func notALink() async throws {
        for query in ["", "  ", "матрица", "ftp://cdn.example/film.mp4"] {
            let movies = try await source.search(query)
            #expect(movies.isEmpty, "query: \(query)")
        }
    }

    @Test("Адрес без имени файла: подпись — сама ссылка")
    func urlWithoutPath() async throws {
        let movie = try #require(try await source.search("https://cdn.example").first)
        #expect(movie.title == "https://cdn.example")
    }

    @Test("resolve отдаёт ту же ссылку без заголовков")
    func resolve() async throws {
        let movie = try #require(try await source.search("https://cdn.example/film.m3u8").first)
        let stream = try await source.resolve(movie)

        #expect(stream.url == movie.pageURL)
        #expect(stream.headers.isEmpty)
        // У прямой ссылки имя плеера — это имя источника.
        #expect(stream.player == "Ссылка")
    }
}
