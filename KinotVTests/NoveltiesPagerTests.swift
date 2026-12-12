import Foundation
import Testing

/// Пагинатор новинок — единственное место, где живут номер страницы, дедуп
/// и конец списка. Тесты без сети и вьюх: именно эти ветки ломаются молча.
@Suite("Новинки: пагинатор")
struct NoveltiesPagerTests {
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
        var pager = NoveltiesPager()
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
        var pager = NoveltiesPager()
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
        var pager = NoveltiesPager()
        _ = pager.begin()
        pager.finish(page: 1, with: [movie("a"), movie("b")])

        _ = pager.begin()
        pager.finish(page: 2, with: [movie("b"), movie("c")])

        #expect(pager.movies.map(\.id) == ["a", "b", "c"])
    }

    @Test("Страница без новых фильмов — конец, а не бесконечная загрузка")
    func pageWithoutNewMovies() {
        var pager = NoveltiesPager()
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
        var pager = NoveltiesPager()
        _ = pager.begin()
        pager.finish(page: 1, with: [movie("a"), movie("a")])

        #expect(pager.movies.map(\.id) == ["a"])
    }

    @Test("Ошибка оставляет ту же страницу следующей")
    func failureRetriesSamePage() {
        var pager = NoveltiesPager()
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
        var pager = NoveltiesPager()
        _ = pager.begin()

        pager.finish(page: 2, with: [movie("x")])
        pager.fail(page: 2)
        #expect(pager.movies.isEmpty)
        #expect(pager.begin() == nil) // первая всё ещё в полёте

        pager.finish(page: 1, with: [movie("a")])
        #expect(pager.movies.map(\.id) == ["a"])
    }
}
