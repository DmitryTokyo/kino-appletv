import Foundation
import Testing

/// Пагинатор раздела — единственное место, где живут номер страницы, дедуп
/// и конец списка. Тесты без сети и вьюх: именно эти ветки ломаются молча.
@Suite("Раздел: пагинатор")
struct ListingPagerTests {
    private func movie(_ id: String) -> Movie {
        Movie(
            id: id,
            sourceName: "Kinogo",
            title: id,
            pageURL: URL(string: "https://kinogo.ec/\(id).html")!,
            posterURL: nil
        )
    }

    @Test("Страницы идут по порядку, пока не кончатся")
    func pages() {
        var pager = ListingPager()
        #expect(pager.begin() == 1)
        #expect(pager.begin() == nil) // первая ещё в полёте

        pager.finish(page: 1, with: [movie("a"), movie("b")])
        #expect(pager.movies.map(\.id) == ["a", "b"])
        #expect(pager.begin() == 2)

        pager.finish(page: 2, with: [movie("c")])
        #expect(pager.movies.map(\.id) == ["a", "b", "c"])
        #expect(pager.begin() == 3)
    }

    @Test("Пустая страница — конец списка")
    func emptyPage() {
        var pager = ListingPager()
        _ = pager.begin()
        pager.finish(page: 1, with: [movie("a")])

        _ = pager.begin()
        pager.finish(page: 2, with: [])

        #expect(pager.movies.map(\.id) == ["a"])
        #expect(pager.hasMore == false)
        #expect(pager.begin() == nil)
    }

    @Test("Повтор со сдвигом выдачи не задваивается")
    func duplicatesAcrossPages() {
        var pager = ListingPager()
        _ = pager.begin()
        pager.finish(page: 1, with: [movie("a"), movie("b")])

        _ = pager.begin()
        pager.finish(page: 2, with: [movie("b"), movie("c")])

        #expect(pager.movies.map(\.id) == ["a", "b", "c"])
    }

    @Test("Страница без новых фильмов — конец, а не бесконечная загрузка")
    func pageWithoutNewMovies() {
        var pager = ListingPager()
        _ = pager.begin()
        pager.finish(page: 1, with: [movie("a")])

        _ = pager.begin()
        pager.finish(page: 2, with: [movie("a")])

        #expect(pager.movies.map(\.id) == ["a"])
        #expect(pager.hasMore == false)
        #expect(pager.begin() == nil)
    }

    @Test("Повтор внутри одной страницы не задваивается")
    func duplicatesInPage() {
        var pager = ListingPager()
        _ = pager.begin()
        pager.finish(page: 1, with: [movie("a"), movie("a")])

        #expect(pager.movies.map(\.id) == ["a"])
    }

    @Test("Все карточки на экране — за следующей страницей не идём")
    func stopsAtTotal() {
        var pager = ListingPager()
        #expect(pager.begin(total: 2) == 1)
        pager.finish(page: 1, with: [movie("a"), movie("b")])

        #expect(pager.begin(total: 2) == nil)
        #expect(pager.hasMore == false)
    }

    @Test("Счётчика нет — номера страниц идут как раньше")
    func withoutTotal() {
        var pager = ListingPager()
        _ = pager.begin(total: nil)
        pager.finish(page: 1, with: [movie("a")])

        #expect(pager.begin(total: nil) == 2)
    }

    @Test("Ошибка оставляет ту же страницу следующей")
    func failureRetriesSamePage() {
        var pager = ListingPager()
        _ = pager.begin()
        pager.finish(page: 1, with: [movie("a")])

        #expect(pager.begin() == 2)
        pager.fail(page: 2)
        #expect(pager.loadingPage == nil)
        #expect(pager.begin() == 2)

        pager.finish(page: 2, with: [movie("b")])
        #expect(pager.movies.map(\.id) == ["a", "b"])
    }

    @Test("Ответ и ошибка чужой страницы игнорируются")
    func staleAnswer() {
        var pager = ListingPager()
        _ = pager.begin()

        pager.finish(page: 2, with: [movie("x")])
        pager.fail(page: 2)
        #expect(pager.movies.isEmpty)
        #expect(pager.begin() == nil) // первая всё ещё в полёте

        pager.finish(page: 1, with: [movie("a")])
        #expect(pager.movies.map(\.id) == ["a"])
    }
}
