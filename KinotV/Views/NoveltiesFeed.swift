import Combine
import Foundation

/// Лента новинок одна на главную и раздел: ряд и страница показывают один
/// и тот же список, и первый запрос уходит один раз, а не два.
///
/// Живёт столько же, сколько главная: кеша на диске нет — новинки меняются
/// каждый день, а второй источник правды в Documents только путает. Ошибка
/// страницы не стирает уже загруженное: «Повторить» догружает ту же страницу.
@MainActor
final class NoveltiesFeed: ObservableObject {
    @Published private(set) var movies: [Movie] = []
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?

    private var pager = NoveltiesPager()
    /// Источники берутся лениво: конфиг в «Настройках» можно поменять до
    /// первого похода на сайт, а `ConfigStore` живёт на главном акторе.
    private let sources: () -> [VideoSource]

    init(sources: @escaping () -> [VideoSource]) {
        self.sources = sources
    }

    /// Первая страница нужна ряду на главной — грузим её при открытии, но
    /// только пока ленты нет.
    func loadFirstIfNeeded() {
        guard movies.isEmpty else { return }
        loadNext()
    }

    /// Следующая страница. Пока одна грузится, вторая не начинается:
    /// пагинатор не выдаст номер.
    func loadNext() {
        guard !isLoading, let page = pager.begin() else { return }
        isLoading = true
        error = nil

        Task {
            var found: [Movie] = []
            var lastError: Error?
            // Упавший источник не отменяет остальные: у прямых ссылок новинок
            // нет, они просто ничего не вернут.
            for source in sources() {
                do {
                    found += try await source.novelties(page: page)
                } catch {
                    lastError = error
                }
            }

            if found.isEmpty, let lastError {
                pager.fail(page: page)
                error = Self.message(for: lastError)
            } else {
                pager.finish(page: page, with: found)
                movies = pager.movies
            }
            isLoading = false
        }
    }

    private static func message(for error: Error) -> String {
        if let error = error as? KinogoError {
            return error.userMessage
        }
        return "Новинки не загрузились. Проверь сеть и попробуй ещё раз."
    }
}
