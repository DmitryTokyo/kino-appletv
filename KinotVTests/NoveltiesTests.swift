import Foundation
import Testing

/// Страница новинок: разметка карточки та же, что у поиска, но свой путь и
/// страницы. Фикстура — живая категория, снятая 12.12.2026.
@Suite("Новинки: страница категории")
struct NoveltiesTests {
    private let base = URL(string: "https://kinogo.ec")!

    @Test("Десять карточек с настоящей страницы")
    func realPage() throws {
        let movies = KinogoExtractor.parseListing(try Fixture.text("v1new.html"), base: base)

        #expect(movies.count == 10)
        #expect(movies.first?.title == "Шальная стрела (2026)")
        #expect(movies.allSatisfy { $0.sourceName == "Kinogo" })
    }

    @Test("Ссылка на фильм, постер и страны первой карточки")
    func firstMovie() throws {
        let movie = try #require(
            KinogoExtractor.parseListing(try Fixture.text("v1new.html"), base: base).first
        )

        #expect(movie.id == "https://kinogo.ec/129878-shalnaja-strela.html")
        #expect(movie.pageURL.absoluteString == movie.id)
        #expect(
            movie.posterURL?.absoluteString
                == "https://kinogo.ec/uploads/mini/minifull/349/1797058805-shalnaja-strela.jpg"
        )
        #expect(movie.countries == ["Индия"])
    }

    @Test("Первая страница и следующая собираются из шаблонов")
    func urls() {
        let config = SourceConfig.kinogo()

        #expect(
            config.noveltiesURL(base: base, page: 1)?.absoluteString
                == "https://kinogo.ec/v1new/"
        )
        #expect(
            config.noveltiesURL(base: base, page: 2)?.absoluteString
                == "https://kinogo.ec/v1new/page/2/"
        )
        #expect(
            config.noveltiesURL(base: base, page: 253)?.absoluteString
                == "https://kinogo.ec/v1new/page/253/"
        )
    }

    @Test("Нет шаблона — нет адреса")
    func missingTemplate() {
        let config = SourceConfig.kinogo(novelties: nil, noveltiesPage: nil)

        #expect(config.noveltiesURL(base: base, page: 1) == nil)
        #expect(config.noveltiesURL(base: base, page: 2) == nil)
    }

    @Test("Старый конфиг из «Настроек» получает адреса новинок из бандла")
    func overrideGetsMissingListings() {
        let saved = SourcesConfig(
            version: 1,
            sources: [.kinogo(novelties: nil, noveltiesPage: nil)]
        )
        let bundle = SourcesConfig(version: 1, sources: [.kinogo()])

        let merged = saved.fillingMissingListings(from: bundle)

        #expect(merged.sources[0].novelties == "/v1new/")
        #expect(merged.sources[0].noveltiesPage == "/v1new/page/{page}/")
    }

    @Test("Свой адрес новинок в «Настройках» не перезаписывается")
    func overrideKeepsOwnListings() {
        let saved = SourcesConfig(
            version: 1,
            sources: [.kinogo(novelties: "/custom/", noveltiesPage: "/custom/{page}/")]
        )
        let merged = saved.fillingMissingListings(from: SourcesConfig(version: 1, sources: [.kinogo()]))

        #expect(merged.sources[0].novelties == "/custom/")
        #expect(merged.sources[0].noveltiesPage == "/custom/{page}/")
    }

    @Test("Поиск собирается по-прежнему: кириллица кодируется")
    func searchURL() {
        #expect(
            SourceConfig.kinogo().searchURL(base: base, query: "матрица")?.absoluteString
                == "https://kinogo.ec/?do=search&subaction=search&story=%D0%BC%D0%B0%D1%82%D1%80%D0%B8%D1%86%D0%B0"
        )
    }

    @Test("Запрос уходит на запрошенную страницу, ответ разбирается")
    func requestPage() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/v1new/page/2/", fixture: "v1new.html")
        let movies = try await KinogoExtractor(config: .kinogo(), client: stub)
            .novelties(page: 2, baseURL: base)

        #expect(movies.count == 10)
        #expect(stub.requests.map { $0.url?.absoluteString } == ["https://kinogo.ec/v1new/page/2/"])
    }

    @Test("Фильтр уходит cookie xsort, ответ отдаёт каталог и счётчик")
    func listingWithFilter() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/v1new/", fixture: "v1new.html")
        let config = SourceConfig.kinogo()
        let section = try #require(config.noveltiesSection)
        var filter = ListingFilter(catalog: try #require(
            FilterCatalog.parse(try Fixture.text("v1new.html"))
        ))
        filter.selections["y"] = [118]

        let page = try await KinogoExtractor(config: config, client: stub)
            .listing(section, page: 1, filter: filter, baseURL: base)

        #expect(page.movies.count == 10)
        #expect(page.total == 2530)
        #expect(page.catalog?.pageID == "cat__v1new")
        #expect(
            stub.requests.first?.value(forHTTPHeaderField: "Cookie")
                == "xsort=cat__v1new|date|y=118"
        )
    }

    @Test("Без фильтра cookie не отправляется")
    func listingWithoutFilter() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/v1new/", fixture: "v1new.html")
        let section = try #require(SourceConfig.kinogo().noveltiesSection)

        _ = try await KinogoExtractor(config: .kinogo(), client: stub)
            .listing(section, page: 1, filter: nil, baseURL: base)

        #expect(stub.requests.first?.value(forHTTPHeaderField: "Cookie") == nil)
    }

    @Test("Нет шаблона — ошибка настройки, а не пустой список")
    func missingTemplateThrows() async {
        let extractor = KinogoExtractor(
            config: .kinogo(novelties: nil, noveltiesPage: nil),
            client: StubHTTP()
        )
        await #expect(throws: KinogoError.self) {
            try await extractor.novelties(page: 1, baseURL: base)
        }
    }

    @Test("Заглушка Cloudflare вместо новинок — ноль карточек, без падения")
    func cloudflareChallenge() throws {
        #expect(KinogoExtractor.parseListing(try Fixture.text("blocked.html"), base: base).isEmpty)
    }
}
