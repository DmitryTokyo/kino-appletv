import Foundation
import Testing

@Suite("Выдача: карточки из поиска и категорий")
struct SearchTests {
    private let base = URL(string: "https://kinogo.ec")!

    @Test("Три фильма из настоящей страницы поиска")
    func realSearchPage() throws {
        let movies = KinogoExtractor.parseListing(try Fixture.text("search.html"), base: base)

        #expect(movies.count == 3)
        #expect(movies.map(\.title) == [
            "Матрица: Революция (2003)",
            "Матрица: Перезагрузка (2003)",
            "Матрица (1999)",
        ])
        #expect(movies.allSatisfy { $0.sourceName == "Kinogo" })
    }

    @Test("Ссылка на страницу фильма и полный адрес постера")
    func urlsAreAbsolute() throws {
        let movie = try #require(KinogoExtractor.parseListing(try Fixture.text("search.html"), base: base).first)

        #expect(movie.id == "https://kinogo.ec/12228--matrica-revoluciya-2003.html")
        #expect(movie.pageURL.absoluteString == movie.id)
        #expect(
            movie.posterURL?.absoluteString
                == "https://kinogo.ec/uploads/mini/minifull/7ef/1585376253-386700288.jpg"
        )
    }

    @Test("Страны из карточки выдачи")
    func countries() throws {
        let movies = KinogoExtractor.parseListing(try Fixture.text("search.html"), base: base)

        #expect(movies[0].countries == ["США", "Австралия"])
        #expect(movies[1].countries == ["США", "Австралия"])
        #expect(movies[2].countries == ["США"])
    }

    @Test("Страны без разметки — пустой список, а не падение")
    func countriesMissing() {
        let block = #"<span><b>Год выпуска:</b><a href="/x">2003</a></span>"#
        #expect(KinogoExtractor.countries(in: block).isEmpty)
        #expect(KinogoExtractor.countries(in: "").isEmpty)
    }

    @Test("Повтор одного и того же фильма попадает в выдачу один раз")
    func duplicatesDroped() throws {
        let html = try Fixture.text("search.html")
        #expect(KinogoExtractor.parseListing(html + html, base: base).count == 3)
    }

    @Test("Чужой домен в ссылке отбрасывается: подпись строится по baseURL")
    func foreignHostDropped() throws {
        let html = try Fixture.text("search.html")
            .replacingOccurrences(of: "https://kinogo.ec/", with: "https://clone.example/")
        #expect(KinogoExtractor.parseListing(html, base: base).isEmpty)
    }

    @Test("Страница Cloudflare вместо выдачи — ноль результатов, без падения")
    func cloudflareChallenge() throws {
        #expect(KinogoExtractor.parseListing(try Fixture.text("blocked.html"), base: base).isEmpty)
    }
}
