import Foundation
import Testing

/// Выбор озвучки: список со страницы фильма и то, что реально уходит в API,
/// когда человек выбрал не первую.
@Suite("Озвучки: список и выбор")
struct TrackSelectionTests {
    private struct ExpectedTrack: Decodable {
        let id: String
        let title: String
        let data: String
    }

    private let pageURL = URL(string: "https://kinogo.ec/24797--matrica-perezagruzka.html")!
    private let baseURL = URL(string: "https://kinogo.ec")!

    private func stub() throws -> StubHTTP {
        try StubHTTP()
            .on("https://kinogo.ec/24797--matrica-perezagruzka.html", fixture: "movie.html")
            .on("https://cinemar.cc/embed/45560/", fixture: "embed.html")
            .on("https://cinemar.cc/api/playlist/load", fixture: "stream.json")
    }

    private func extractor() throws -> KinogoExtractor {
        KinogoExtractor(config: .kinogo(), client: try stub())
    }

    private func expected() throws -> [ExpectedTrack] {
        try JSONDecoder().decode([ExpectedTrack].self, from: try Fixture.data("playlist.json"))
    }

    @Test("Семь озвучек с настоящей страницы, id плеера на месте")
    func trackList() async throws {
        let tracks = try await extractor().tracks(pageURL: pageURL, baseURL: baseURL)
        let expected = try expected()

        #expect(tracks.count == expected.count)
        #expect(tracks.map(\.id) == expected.map(\.id))
        // Седьмая озвучка приходит с флагом в title: `<img src="/flags/us.png">`.
        // На экран разметка попадать не должна.
        #expect(tracks.map(\.title) == [
            "Дубляж (Мосфильм)",
            "Профессиональный двухголосый",
            "Гланц + Королёва (Проф. двухголосый)",
            "Гаврилов Андрей (одноголосый)",
            "Живов Юрий (одноголосый)",
            "Рудой Евгений (одноголосый)",
            "English (Original)",
        ])
    }

    @Test("Выбранная озвучка уходит в API вместо первой")
    func selectedTrackIsSent() async throws {
        let stub = try stub()
        let extractor = KinogoExtractor(config: .kinogo(), client: stub)
        let tracks = try await extractor.tracks(pageURL: pageURL, baseURL: baseURL)
        let second = try #require(tracks.dropFirst().first)

        _ = try await extractor.resolve(pageURL: pageURL, baseURL: baseURL, trackID: second.id)

        let sent = try JSONDecoder().decode(
            String.self,
            from: try #require(stub.requests.last?.httpBody)
        )
        #expect(sent == (try expected()[1].data))
    }

    @Test("Неизвестный id — первая озвучка, а не пустой экран")
    func unknownTrackFallsBack() async throws {
        let stub = try stub()
        let extractor = KinogoExtractor(config: .kinogo(), client: stub)

        _ = try await extractor.resolve(
            pageURL: pageURL,
            baseURL: baseURL,
            trackID: "такой-озвучки-нет"
        )

        let sent = try JSONDecoder().decode(
            String.self,
            from: try #require(stub.requests.last?.httpBody)
        )
        let first = try expected()[0].data
        #expect(sent == first)
    }

    @Test("Прямая ссылка выбора не предлагает")
    func directSourceHasNoTracks() async throws {
        let source = DirectSource()
        let movie = try #require(try await source.search("https://cdn.example/film.mp4").first)

        #expect(try await source.tracks(movie).isEmpty)
        // resolve без выбора работает по-прежнему.
        #expect(try await source.resolve(movie).url == movie.pageURL)
    }
}
