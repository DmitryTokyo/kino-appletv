import Combine
import Foundation

/// Список подборок источника: плашки для раздела «Подборки».
///
/// Весь список приходит одной страницей — ни пагинации, ни фильтров здесь нет,
/// в отличие от ленты раздела. Ошибка не стирает уже показанные плашки:
/// «Повторить» идёт за тем же списком ещё раз.
@MainActor
final class CollectionsFeed: ObservableObject {
    @Published private(set) var collections: [CatalogCollection] = []
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?

    private var started = false
    /// Источники берутся лениво: конфиг в «Настройках» можно поменять до
    /// первого похода на сайт.
    private let sources: () -> [VideoSource]

    init(sources: @escaping () -> [VideoSource]) {
        self.sources = sources
    }

    /// Список ещё не запрашивали. Вызывается при открытии раздела.
    func loadFirstIfNeeded() {
        guard !started else { return }
        started = true
        reload()
    }

    func reload() {
        guard !isLoading else { return }
        isLoading = true
        error = nil

        Task {
            var result: [CatalogCollection] = []
            var lastError: Error?
            // Пустой список — законный ответ (подборок нет), поэтому живым
            // считаем только непустой.
            for source in sources() {
                do {
                    let list = try await source.collections()
                    if !list.isEmpty { result = list }
                } catch {
                    lastError = error
                }
            }

            if result.isEmpty, let lastError {
                error = Self.message(for: lastError)
            } else {
                collections = result
            }
            isLoading = false
        }
    }

    private static func message(for error: Error) -> String {
        if let error = error as? KinogoError {
            return error.userMessage
        }
        return "Подборки не загрузились. Проверь сеть и попробуй ещё раз."
    }
}
