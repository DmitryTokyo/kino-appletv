import Foundation
import Testing

/// Подборки: плашки списка и лента открытой подборки.
///
/// Плашка — тег, а не набор фильтров: лента подборки — обычный раздел с путём
/// из ссылки плашки, поэтому её фильтры и страницы проверяются здесь же.
/// Фикстуры — живой список подборок и страница Marvel, снятые 13.12.2026.
@Suite("Подборки: плашки и лента подборки")
struct CollectionsTests {
    private let base = URL(string: "https://kinogo.ec")!

    @Test("Плашки: путь, название, счётчик и обложка")
    func parseTiles() throws {
        let collections = KinogoExtractor.parseCollections(
            try Fixture.text("podborki.html"),
            base: base
        )

        #expect(collections.count == 103)

        let first = try #require(collections.first)
        #expect(first.title == "Фильмы про любовь")
        #expect(first.count == 4272)
        #expect(first.path == "/xfsearch/podborki/Про любовь/")
        #expect(
            first.coverURL?.absoluteString
                == "https://kinogo.ec/uploads/mini/podborki/15448-pro-ljubov.jpg"
        )

        #expect(collections.first { $0.title == "Marvel" }?.count == 165)
    }

    @Test("Страница подборки: кириллица и разделитель кодируются, страницы нумеруются")
    func sectionURLs() throws {
        let collections = KinogoExtractor.parseCollections(
            try Fixture.text("podborki.html"),
            base: base
        )
        let collection = try #require(collections.first { $0.title == "Фильмы про мафию | банды" })
        let section = collection.section

        #expect(
            section.url(base: base, page: 1)?.absoluteString
                == "https://kinogo.ec/xfsearch/podborki/%D0%9F%D1%80%D0%BE%20%D0%BC%D0%B0%D1%84%D0%B8%D1%8E%20%7C%20%D0%B1%D0%B0%D0%BD%D0%B4%D1%8B/"
        )
        #expect(
            section.url(base: base, page: 2)?.absoluteString
                == "https://kinogo.ec/xfsearch/podborki/%D0%9F%D1%80%D0%BE%20%D0%BC%D0%B0%D1%84%D0%B8%D1%8E%20%7C%20%D0%B1%D0%B0%D0%BD%D0%B4%D1%8B/page/2/"
        )
    }

    @Test("Лента подборки: десять карточек, свой pageID фильтров и счётчик")
    func listing() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/xfsearch/podborki/Marvel/", fixture: "collection.html")
        let collection = try #require(
            KinogoExtractor
                .parseCollections(try Fixture.text("podborki.html"), base: base)
                .first { $0.title == "Marvel" }
        )

        let page = try await KinogoExtractor(config: .kinogo(), client: stub)
            .listing(collection.section, page: 1, filter: nil, baseURL: base)

        #expect(page.movies.count == 10)
        #expect(page.total == 166)
        #expect(page.catalog?.pageID == "xfsearch__podborki")
        #expect(stub.requests.map { $0.url?.absoluteString }
            == ["https://kinogo.ec/xfsearch/podborki/Marvel/"])
    }

    @Test("Фильтры поверх подборки: cookie xsort, применённое значение из ответа")
    func filtered() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/xfsearch/podborki/Marvel/", fixture: "collection_filtered.html")
        let section = CatalogCollection(
            path: "/xfsearch/podborki/Marvel/",
            title: "Marvel",
            count: 166,
            coverURL: nil
        ).section
        var filter = ListingFilter(catalog: try #require(
            FilterCatalog.parse(try Fixture.text("collection.html"))
        ))
        filter.selections["y"] = 2

        let page = try await KinogoExtractor(config: .kinogo(), client: stub)
            .listing(section, page: 1, filter: filter, baseURL: base)

        #expect(page.total == 6)
        #expect(page.catalog?.applied["y"] == 2)
        #expect(
            stub.requests.first?.value(forHTTPHeaderField: "Cookie")
                == "xsort=xfsearch__podborki|top|y=2"
        )
    }

    @Test("Список подборок приходит с пути из конфига")
    func requestCollections() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/podborki.html", fixture: "podborki.html")

        let collections = try await KinogoExtractor(config: .kinogo(), client: stub)
            .collections(baseURL: base)

        #expect(collections.count == 103)
        #expect(stub.requests.map { $0.url?.absoluteString } == ["https://kinogo.ec/podborki.html"])
    }

    @Test("Нет пути подборок — ошибка настройки, а не пустой список")
    func missingPath() async {
        let extractor = KinogoExtractor(config: .kinogo(collections: nil), client: StubHTTP())

        await #expect(throws: KinogoError.self) {
            try await extractor.collections(baseURL: base)
        }
    }

    @Test("Старый конфиг из «Настроек» получает путь подборок из бандла")
    func overrideGetsCollections() {
        let saved = SourcesConfig(version: 1, sources: [.kinogo(collections: nil)])
        let bundle = SourcesConfig(version: 1, sources: [.kinogo()])

        let merged = saved.fillingMissingListings(from: bundle)

        #expect(merged.sources[0].collections == "/podborki.html")
    }

    @Test("Плашки без ссылки, названия или с чужим доменом пропускаются")
    func skipsBrokenTiles() {
        let html = """
        <li class="js-collection"><a href="/xfsearch/podborki/Netflix/" class="collect-block"><span class="hyphenate">Netflix</span></a></li>
        <li class="js-collection"><a class="collect-block"><span class="hyphenate">Без ссылки</span></a></li>
        <li class="js-collection"><a href="/xfsearch/podborki/x/" class="collect-block"></a></li>
        <li class="js-collection"><a href="https://other.example/x/" class="collect-block"><span class="hyphenate">Чужой домен</span></a></li>
        """

        let collections = KinogoExtractor.parseCollections(html, base: base)

        #expect(collections.map(\.title) == ["Netflix"])
        #expect(collections.first?.count == nil)
        #expect(collections.first?.coverURL == nil)
    }

    @Test("Заглушка Cloudflare вместо списка — ноль подборок, без падения")
    func cloudflareChallenge() throws {
        #expect(
            KinogoExtractor.parseCollections(try Fixture.text("blocked.html"), base: base).isEmpty
        )
    }
}
