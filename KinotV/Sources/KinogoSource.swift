import Foundation

/// Источник Kinogo: поиск по каталогу → страница фильма → обфусцированный
/// плейлист плеера → мастер-плейлист HLS.
///
/// Вся работа с плеером и обфускацией — в `KinogoExtractor`, здесь только
/// адреса и приведение к протоколу. Зеркала сайта перечислены в
/// `config/sources.json` (`baseURLs`): при мёртвом домене поиск идёт по
/// следующему, а ответившее зеркало запоминается до следующего сбоя.
final class KinogoSource: VideoSource {
    let name: String

    /// Имена плееров из конфига: «cinemar», «datavex». Между ними выбор на
    /// карточке; порядок — порядок в конфиге.
    var playerNames: [String] {
        var seen = Set<String>()
        return config.playerHosts
            .map(KinogoExtractor.playerName(forHost:))
            .filter { seen.insert($0).inserted }
    }

    private let config: SourceConfig
    private let extractor: KinogoExtractor
    private let pool: BaseURLPool

    init(config: SourceConfig, baseURLs: [URL]? = nil) {
        self.config = config
        self.name = config.name
        self.extractor = KinogoExtractor(config: config)
        self.pool = BaseURLPool(sourceID: config.id, urls: baseURLs ?? config.baseURLs.compactMap(URL.init(string:)))
    }

    func search(_ query: String) async throws -> [Movie] {
        try await onMirror(
            { try await extractor.search(query, baseURL: $0) },
            empty: { $0.isEmpty }
        ) ?? []
    }

    /// Разделы каталога из конфига: новинки и фильмы. Фильтры и лента общие,
    /// поэтому третий раздел появится в конфиге, без правок источника.
    var sections: [CatalogSection] { config.sections }

    /// Подборки источника: плашки одной страницы. Пустой список — законный
    /// ответ (на сайте их нет), поэтому зеркало с пустым списком пробуем
    /// следующее, как у поиска.
    func collections() async throws -> [CatalogCollection] {
        try await onMirror(
            { try await extractor.collections(baseURL: $0) },
            empty: { $0.isEmpty }
        ) ?? []
    }

    func listing(
        _ section: CatalogSection,
        page: Int,
        filter: ListingFilter?
    ) async throws -> ListingPage {
        // Пустая страница — законный ответ (под фильтром ничего не нашлось),
        // поэтому здесь не переходим к следующему зеркалу, в отличие от поиска.
        try await onMirror(
            { try await extractor.listing(section, page: page, filter: filter, baseURL: $0) },
            empty: { _ in false }
        ) ?? ListingPage(movies: [], catalog: nil, total: nil)
    }

    /// Первое зеркало, ответившее непустой выдачей. Все ответили пусто —
    /// это «ничего не нашлось» или конец страниц, а не сбой.
    private func onMirror<T>(
        _ load: (URL) async throws -> T,
        empty: (T) -> Bool
    ) async throws -> T? {
        var lastError: Error?
        for base in pool.urls {
            do {
                let value = try await load(base)
                guard !empty(value) else { continue }
                pool.remember(base)
                return value
            } catch {
                lastError = error
            }
        }
        if let lastError, pool.urls.count == 1 { throw lastError }
        return nil
    }

    func resolve(_ movie: Movie, track: Track?, episode: Episode?) async throws -> ResolvedStream {
        // Адрес страницы уже содержит живое зеркало — берём origin оттуда.
        try await extractor.resolve(
            pageURL: movie.pageURL,
            baseURL: movie.pageURL.origin,
            trackID: track?.id,
            episodeID: episode?.id
        )
    }

    /// Тот же поток другим плеером: `preferring` — выбранный человеком,
    /// `avoiding` — играющий сейчас (переключение в плеере).
    ///
    /// Когда плеер задан (явный выбор студии через `accurateTrackPlayer` или
    /// рукой человека) и выбрана озвучка, требуем её: нет у этого плеера —
    /// уходим на другой, а не играем чужую дорожку.
    func resolve(
        _ movie: Movie,
        track: Track?,
        episode: Episode?,
        preferring preferred: String?,
        avoiding player: String?
    ) async throws -> ResolvedStream {
        try await extractor.resolve(
            pageURL: movie.pageURL,
            baseURL: movie.pageURL.origin,
            trackID: track?.id,
            episodeID: episode?.id,
            preferring: preferred,
            avoiding: player,
            requireTrack: track?.id != nil && preferred != nil && player == nil
        )
    }

    /// Плеер, чьи подписи озвучек честны: у cinemar каждая студия — отдельная
    /// ссылка, подпись не съедет, в отличие от параллельного списка имён у
    /// datavex. Туда и уходим на явный выбор студии. Нет cinemar в конфиге —
    /// некуда уходить.
    var accurateTrackPlayer: String? {
        playerNames.first { $0 == "cinemar" }
    }

    func tracks(_ movie: Movie) async throws -> [Track] {
        try await extractor.tracks(pageURL: movie.pageURL, baseURL: movie.pageURL.origin)
    }

    func seasons(_ movie: Movie) async throws -> [Season] {
        try await extractor.seasons(pageURL: movie.pageURL, baseURL: movie.pageURL.origin)
    }

    func subtitles(_ movie: Movie) async throws -> [Track] {
        try await extractor.subtitles(pageURL: movie.pageURL, baseURL: movie.pageURL.origin)
    }

    func info(_ movie: Movie) async throws -> MovieInfo? {
        try await extractor.info(pageURL: movie.pageURL, baseURL: movie.pageURL.origin)
    }

    func card(_ movie: Movie) async -> MovieCard {
        await extractor.card(pageURL: movie.pageURL, baseURL: movie.pageURL.origin)
    }
}

extension URL {
    /// Схема и хост без пути: `https://host/film.html` → `https://host`.
    var origin: URL {
        var components = URLComponents()
        components.scheme = scheme ?? "https"
        components.host = host
        components.port = port
        return components.url ?? self
    }
}
