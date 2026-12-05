import Foundation
import Testing

/// Карточка за один заход на сайт: страница и embed качаются по разу, а из них
/// собираются описание, озвучки, субтитры и сезоны. Раньше каждая часть ходила
/// в сеть сама, и сезоны приходили последними.
@Suite("Карточка: один заход за данными")
struct CardTests {
    private let baseURL = URL(string: "https://kinogo.ec")!
    private let seriesURL = URL(string: "https://kinogo.ec/118792--gangsterlend.html")!
    private let filmURL = URL(string: "https://kinogo.ec/127609-serdce-zverja.html")!

    @Test("Сериал: два запроса — страница и embed, все части заполнены")
    func seriesCard() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/118792--gangsterlend.html", fixture: "serial.html")
            .on("https://api.datavex.ws/embed/movie/81816", fixture: "serial_embed.html")

        let card = await KinogoExtractor(config: .kinogo(), client: stub)
            .card(pageURL: seriesURL, baseURL: baseURL)

        #expect(stub.requests.count == 2)
        #expect(stub.requests.allSatisfy { $0.httpMethod == "GET" })
        #expect(card.isSeries)
        #expect(card.info?.year == 2025)
        #expect(card.seasons.map(\.number) == [1, 2])
        #expect(!card.tracks.isEmpty)
        #expect(!card.subtitles.isEmpty)
    }

    @Test("Фильм: не сериал, сезонов нет, озвучки и описание на месте")
    func filmCard() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/127609-serdce-zverja.html", fixture: "film_page.html")
            .on("https://api.datavex.ws/embed/movie/91271", fixture: "film_embed.html")

        let card = await KinogoExtractor(config: .kinogo(), client: stub)
            .card(pageURL: filmURL, baseURL: baseURL)

        #expect(stub.requests.count == 2)
        #expect(!card.isSeries)
        #expect(card.seasons.isEmpty)
        #expect(card.tracks.count == 7)
        #expect(card.info != nil)
    }

    @Test("Страница не открылась — пустая карточка, а не падение")
    func pageFailed() async {
        let card = await KinogoExtractor(config: .kinogo(), client: StubHTTP())
            .card(pageURL: seriesURL, baseURL: baseURL)

        #expect(card.info == nil)
        #expect(!card.isSeries)
        #expect(card.seasons.isEmpty)
        #expect(card.tracks.isEmpty)
    }

    @Test("Сериал — это расписание серий на странице, а не JSON-LD")
    func seriesFlag() throws {
        // У сериала в карточке стоит `@type: Movie` — по нему не отличить.
        let serial = try Fixture.text("serial.html")
        #expect(!KinogoExtractor.schedule(in: serial).isEmpty)
        #expect(KinogoExtractor.schedule(in: try Fixture.text("movie.html")).isEmpty)
        #expect(KinogoExtractor.schedule(in: try Fixture.text("film_page.html")).isEmpty)
    }
}
