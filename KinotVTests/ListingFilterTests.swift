import Foundation
import Testing

/// Фильтры раздела: каталог значений из страницы и cookie `xsort`.
///
/// Логика чистая (без сети и SwiftUI): ошибка в порядке полей или в выбранном
/// значении не видна на экране — сайт просто вернёт не ту выдачу.
@Suite("Раздел: фильтры")
struct ListingFilterTests {
    private func catalog() throws -> FilterCatalog {
        try #require(FilterCatalog.parse(try Fixture.text("v1new.html")))
    }

    @Test("Каталог: четыре группы, перевод и качество выброшены")
    func groups() throws {
        let catalog = try catalog()

        #expect(catalog.pageID == "cat__v1new")
        #expect(catalog.sort == "date")
        #expect(catalog.groups.map(\.key) == ["y", "g", "p", "c"])
        #expect(catalog.groups.map(\.title) == ["Год", "Жанр", "Подборки", "Страна"])
        #expect(catalog.groups.map(\.values.count) == [67, 26, 86, 40])
        #expect(catalog.groups[0].values.first == FilterValue(id: 118, title: "2026"))
        #expect(catalog.groups[1].values.first == FilterValue(id: 4, title: "биография"))
        #expect(catalog.applied.isEmpty)
    }

    @Test("Cookie: одно значение на группу, поля по порядку")
    func cookieSingle() throws {
        var filter = ListingFilter(catalog: try catalog())
        filter.selections["y"] = 118
        filter.selections["g"] = 5

        #expect(filter.cookie() == "xsort=cat__v1new|date|y=118/g=5")
    }

    @Test("Пустой выбор — cookie нет: страница отдаёт обычную выдачу")
    func cookieEmpty() throws {
        #expect(ListingFilter(catalog: try catalog()).cookie() == nil)
    }

    @Test("Применённые значения читаются из ответа сервера, берётся первое")
    func applied() throws {
        let json = #"""
        <script>window.__XSORT__ = {"sort":"date","filter":{"y":{"title":"Год","values":[{"id":118,"value":"2026"},{"id":1,"value":"2025"}],"current":[118],"combined":false,"combine_select":false},"g":{"title":"Жанр","values":[{"id":5,"value":"боевик"},{"id":32,"value":"фантастика"}],"current":[5,32],"combined":true,"combine_select":true}},"page_id":"cat__v1new","devmode":false};</script>
        """#

        let catalog = try #require(FilterCatalog.parse(json))

        #expect(catalog.applied["y"] == 118)
        #expect(catalog.applied["g"] == 5)
        let filter = ListingFilter(catalog: catalog)
        #expect(filter.cookie() == "xsort=cat__v1new|date|y=118/g=5")
    }

    @Test("Страница без объекта фильтров — каталога нет, карточки не ломаются")
    func missingCatalog() {
        #expect(FilterCatalog.parse("<html><body>Just a moment...</body></html>") == nil)
    }

    @Test("Названия раскодируются из HTML-сущностей")
    func entities() throws {
        let json = #"""
        <script>window.__XSORT__ = {"sort":"date","filter":{"p":{"title":"Подборки","values":[{"id":33,"value":"Лауреат премии &quot;Оскар&quot;"}],"current":[],"combined":false,"combine_select":false}},"page_id":"cat__v1new"};</script>
        """#

        let catalog = try #require(FilterCatalog.parse(json))

        #expect(catalog.groups[0].values[0].title == "Лауреат премии \"Оскар\"")
    }

    @Test("Раздел новинок из конфига: первая страница и следующие")
    func sectionURL() throws {
        let base = URL(string: "https://kinogo.ec")!
        let section = try #require(SourceConfig.kinogo().noveltiesSection)

        #expect(section.id == "novelties")
        #expect(section.url(base: base, page: 1)?.absoluteString == "https://kinogo.ec/v1new/")
        #expect(section.url(base: base, page: 2)?.absoluteString == "https://kinogo.ec/v1new/page/2/")
    }

    @Test("Нет путей раздела — нет и раздела")
    func missingSection() {
        #expect(SourceConfig.kinogo(novelties: nil, noveltiesPage: nil).noveltiesSection == nil)
        #expect(SourceConfig.kinogo(novelties: nil).noveltiesSection == nil)
    }
}
