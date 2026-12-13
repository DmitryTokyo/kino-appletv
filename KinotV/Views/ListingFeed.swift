import Combine
import Foundation

/// Лента раздела каталога: карточки, каталог фильтров и общее число под
/// фильтром. Одна на главную и раздел «Новинки», поэтому первый запрос уходит
/// один раз, а не два.
///
/// Фильтры — состояние ленты, а не настройка: при перезапуске апки раздел
/// открывается без них. Применённые значения читаются из ответа сервера
/// (`FilterCatalog.applied`): при чужом `pageID` сайт молча игнорирует cookie,
/// и своё состояние показывало бы фильтр, которого нет.
///
/// Кеша на диске нет — выдача раздела меняется каждый день. Ошибка страницы не
/// стирает уже загруженное: «Повторить» догружает ту же страницу.
@MainActor
final class ListingFeed: ObservableObject {
    @Published private(set) var movies: [Movie] = []
    /// Каталог фильтров с последнего ответа. `nil` — страница без разметки
    /// фильтров (заглушка Cloudflare или другая вёрстка).
    @Published private(set) var catalog: FilterCatalog?
    /// Всего карточек под текущим фильтром.
    @Published private(set) var total: Int?
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?

    private var pager = ListingPager()
    private var section: CatalogSection?
    /// Что отправим cookie. `nil` — обычная выдача без фильтров.
    private var filter: ListingFilter?
    /// Поколение загрузки: смена фильтра делает ответы прошлой ленты
    /// недействительными, даже если они пришли позже.
    private var generation = 0
    private var started = false

    private let sectionID: String
    /// Источники берутся лениво: конфиг в «Настройках» можно поменять до
    /// первого похода на сайт, а `ConfigStore` живёт на главном акторе.
    private let sources: () -> [VideoSource]

    init(sectionID: String = "novelties", sources: @escaping () -> [VideoSource]) {
        self.sectionID = sectionID
        self.sources = sources
    }

    /// Раздел ещё не загружали. Вызывается при открытии главной.
    func loadFirstIfNeeded() {
        guard !started else { return }
        started = true
        loadNext()
    }

    /// Ничего не выбрано — значит, фильтра нет (пустой набор — не фильтр).
    var hasFilter: Bool {
        filter?.isEmpty == false
    }

    /// Выбор группы для панели: что человек нажал, а после ответа — что сервер
    /// действительно применил (в ответе `filter` уже собран из каталога).
    func selection(for key: String) -> Set<Int> {
        if let filter {
            return filter.selections[key] ?? []
        }
        return catalog?.applied[key] ?? []
    }

    /// «И» или «ИЛИ» у жанра; у групп без выбора всегда `true`.
    func combined(for group: FilterGroup) -> Bool {
        filter?.combined[group.key] ?? group.combinedByDefault
    }

    /// Следующая страница. Пока одна грузится, вторая не начинается:
    /// пагинатор не выдаст номер.
    func loadNext() {
        guard !isLoading, let page = pager.begin() else { return }
        guard let section = resolveSection() else {
            pager.fail(page: page)
            error = "В настройках источника нет адреса раздела «\(sectionID)»."
            return
        }

        isLoading = true
        error = nil
        let currentGeneration = generation
        let currentFilter = filter

        Task {
            var result: ListingPage?
            var lastError: Error?
            // Упавший источник не отменяет остальные: у прямых ссылок разделов
            // нет, они просто ничего не вернут.
            for source in sources() {
                do {
                    let pageData = try await source.listing(section, page: page, filter: currentFilter)
                    if result == nil { result = pageData }
                } catch {
                    lastError = error
                }
            }

            guard currentGeneration == generation else { return }

            if let result, result.catalog != nil || !result.movies.isEmpty {
                pager.finish(page: page, with: result.movies)
                movies = pager.movies
                catalog = result.catalog
                total = result.total
                // Сервер — источник истины о том, что применено. «И/ИЛИ» он
                // не возвращает (это localStorage сайта), поэтому переключатель
                // сохраняем свой: иначе вторая страница ушла бы с другим
                // сочетанием жанров.
                if let catalog = result.catalog, let current = filter {
                    var refreshed = ListingFilter(catalog: catalog)
                    refreshed.combined = current.combined
                    filter = refreshed
                }
            } else if let lastError {
                pager.fail(page: page)
                error = Self.message(for: lastError)
            } else {
                pager.finish(page: page, with: [])
                movies = pager.movies
            }
            isLoading = false
        }
    }

    /// Применить одну группу фильтра. Остальные группы сохраняются: панель
    /// меняет только свою группу.
    func apply(_ ids: Set<Int>, for key: String, combined: Bool) {
        guard let catalog else { return }
        var edited = filter ?? ListingFilter(catalog: catalog)
        edited.selections[key] = ids
        // Префикс «И/ИЛИ» в cookie есть только у жанра. Году и стране его
        // ставить нельзя: сайт прочитает звёздочку как часть значения.
        if catalog.groups.first(where: { $0.key == key })?.combineSelect == true {
            edited.combined[key] = combined
        }
        reload(with: edited.isEmpty ? nil : edited)
    }

    /// Снять все фильтры и вернуть обычную выдачу раздела.
    func resetFilters() {
        reload(with: nil)
    }

    /// Новая лента с первой страницы. Старые карточки не подмешиваются:
    /// под другим фильтром это уже другой список.
    private func reload(with newFilter: ListingFilter?) {
        generation += 1
        isLoading = false
        filter = newFilter
        pager = ListingPager()
        movies = []
        total = nil
        error = nil
        loadNext()
    }

    private func resolveSection() -> CatalogSection? {
        if let section { return section }
        for source in sources() {
            if let found = source.sections.first(where: { $0.id == sectionID }) {
                section = found
                return found
            }
        }
        return nil
    }

    private static func message(for error: Error) -> String {
        if let error = error as? KinogoError {
            return error.userMessage
        }
        return "Раздел не загрузился. Проверь сеть и попробуй ещё раз."
    }
}
