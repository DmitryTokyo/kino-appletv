import Foundation
import Testing

@Suite("Карточка фильма: JSON-LD и оценки")
struct InfoTests {
    private let base = URL(string: "https://kinogo.ec")!

    private func realInfo() throws -> MovieInfo {
        try KinogoExtractor.parseInfo(try Fixture.text("movie.html"), base: base)
    }

    @Test("Название без года, год отдельно, оригинальное название")
    func titleAndYear() throws {
        let info = try realInfo()

        #expect(info.title == "Матрица: Перезагрузка")
        #expect(info.year == 2003)
        #expect(info.originalTitle == "The Matrix Reloaded")
    }

    @Test("Жанры, страны, режиссёр, актёры и длительность")
    func metadata() throws {
        let info = try realInfo()

        #expect(info.genres == ["фантастика", "боевик"])
        #expect(info.countries == ["США", "Австралия"])
        #expect(info.director == "Лана Вачовски")
        #expect(info.cast.count == 10)
        #expect(info.cast.first == "Киану Ривз")
        #expect(info.cast.last == "Рэндолл Дак Ким")
        #expect(info.duration == "2 ч 18 мин")
    }

    @Test("Оценки: КП и ИМДб из HTML, оценка сайта из JSON-LD")
    func ratings() throws {
        let info = try realInfo()

        #expect(info.kpRating == "7.7")
        #expect(info.imdbRating == "7.2")
        #expect(info.siteRating == 3.9)
        #expect(info.votes == 1433)
    }

    @Test("Описание — чистый текст без тегов")
    func description() throws {
        let info = try #require(try realInfo().description)

        #expect(info.hasPrefix("«Матрица» повсюду и неизменно рядом с нами"))
        #expect(!info.contains("<"))
    }

    @Test("Постер — полноразмерный со страницы фильма, а не миниатюра")
    func poster() throws {
        #expect(
            try realInfo().posterURL?.absoluteString
                == "https://kinogo.ec/uploads/posts/2020-03/1585495830-1020442604.jpg"
        )
    }

    @Test("Без JSON-LD карточки нет — ошибка infoNotFound, а не пустая карточка")
    func missingSchema() throws {
        #expect(throws: KinogoError.self) {
            try KinogoExtractor.parseInfo(try Fixture.text("search.html"), base: base)
        }
    }

    @Test("Сериал (TVSeries) читается так же, как фильм, год — из названия")
    func seriesWithoutDateCreated() throws {
        let html = #"""
        <script type="application/ld+json">{"@type":"TVSeries","name":"Слово пацана (2023)"}</script>
        """#
        let info = try KinogoExtractor.parseInfo(html, base: base)

        #expect(info.title == "Слово пацана")
        #expect(info.year == 2023)
    }

    @Test("Первая схема не Movie — берётся Movie, а не она")
    func picksMovieSchema() throws {
        let html = #"""
        <script type="application/ld+json">{"@type":"BreadcrumbList","name":"Крошки"}</script>
        <script type="application/ld+json">{"@type":"Movie","name":"Имя (2020)"}</script>
        """#
        #expect(try KinogoExtractor.parseInfo(html, base: base).title == "Имя")
    }

    @Test("Без description в JSON-LD описание берётся из блока на странице")
    func descriptionFallback() throws {
        let html = #"""
        <script type="application/ld+json">{"@type":"Movie","name":"Фильм (2020)"}</script>
        <div class="description__block"><div>Текст &amp; ещё <b>тег</b></div></div>
        """#
        #expect(try KinogoExtractor.parseInfo(html, base: base).description == "Текст & ещё тег")
    }
}
