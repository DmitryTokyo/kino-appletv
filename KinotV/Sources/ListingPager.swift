import Foundation

/// Постраничная лента раздела: какую страницу грузить и что уже показано.
///
/// Логика отдельно от вьюхи, чтобы проверяться без сети и симулятора: номер
/// страницы, дедупликация и конец списка иначе живут в замыканиях `onAppear`
/// и ломаются молча — бесконечной загрузкой или дублями после сдвига выдачи.
struct ListingPager {
    private(set) var movies: [Movie] = []
    /// Страницы ещё есть. Пустая страница или страница без новых фильмов
    /// выключает флаг: сайт так отвечает на номер за последней страницей.
    private(set) var hasMore = true
    /// Страница в полёте; `nil` — загрузки нет.
    private(set) var loadingPage: Int?
    private var nextPage = 1

    /// Страница, которую пора качать; `nil` — уже грузим, список кончился или
    /// все карточки уже на экране. `total` — счётчик под фильтром из ответа:
    /// догружать нечего, когда карточек на экране столько же, сколько нашлось.
    /// Под фильтром сайт на страницу за последней отвечает 404, а не пустой
    /// выдачей, поэтому лишний запрос — это ошибка на экране.
    mutating func begin(total: Int? = nil) -> Int? {
        guard hasMore, loadingPage == nil else { return nil }
        if let total, movies.count >= total {
            hasMore = false
            return nil
        }
        loadingPage = nextPage
        return nextPage
    }

    /// Ответ пришёл: новые фильмы в конец, повторные — мимо.
    mutating func finish(page: Int, with pageMovies: [Movie]) {
        guard page == loadingPage else { return }
        loadingPage = nil

        // Дедуп и внутри страницы: источник иногда печатает карточку дважды.
        var known = Set(movies.map(\.id))
        let fresh = pageMovies.filter { known.insert($0.id).inserted }
        guard !fresh.isEmpty else {
            hasMore = false
            return
        }
        movies += fresh
        nextPage = page + 1
    }

    /// Ошибка: страница остаётся следующей, «Повторить» возьмёт её же,
    /// а уже показанные фильмы остаются на месте.
    mutating func fail(page: Int) {
        guard page == loadingPage else { return }
        loadingPage = nil
    }
}
