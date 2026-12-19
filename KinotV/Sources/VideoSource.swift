import Foundation

struct Movie: Identifiable, Hashable {
    /// Стабильный id в рамках источника (URL страницы или хеш).
    let id: String
    let sourceName: String
    let title: String
    /// Страница фильма на сайте — вход в resolve.
    let pageURL: URL
    let posterURL: URL?
    /// Страны производства из карточки выдачи: «США», «Корея Южная».
    /// Пусто, если источник их не печатает (прямая ссылка).
    var countries: [String] = []
}

/// Что человек выбирает перед просмотром: озвучка, а у сериалов — серия.
/// `id` приходит от источника и уходит обратно в `resolve` без разбора.
struct Track: Identifiable, Hashable {
    let id: String
    let title: String
}

/// Дорожка субтитров: имя в меню и свежий адрес WebVTT.
///
/// Адрес живёт около часа, как и ссылка на поток: он приходит из `resolve()`.
/// Хранить его между запусками нельзя — перед каждым запуском берём новый.
struct SubtitleTrack: Identifiable, Hashable {
    let name: String
    let url: URL

    var id: String { name }
}

/// Сезон сериала: номер и серии по порядку.
///
/// Сезон — не запись в плейлисте, а группировка: у источника серии лежат
/// плоским списком, а человек ищет их «второй сезон, пятая серия».
struct Season: Identifiable, Hashable {
    let number: Int
    let episodes: [Episode]

    var id: Int { number }
}

/// Серия: то, что видно на карточке и уходит в `resolve`.
///
/// Потока здесь нет намеренно: ссылки на HLS короткоживущие, их берём заново
/// перед каждым запуском (решение 4 в `AGENTS.md`).
struct Episode: Identifiable, Hashable {
    /// Opaque id источника — уходит в `resolve` без разбора.
    let id: String
    let season: Int
    let number: Int
    /// Название серии со страницы; у плеера его нет — там «2 сезон 1 серия».
    let title: String?
    /// Дата выхода со страницы: «21 ноя 2026».
    let date: String?
    /// Готовое «48 мин», если источник отдал длительность.
    let duration: String?
    /// Озвучки именно этой серии. У источника набор и порядок у серий разные,
    /// поэтому список серии нельзя подменить списком сериала.
    var tracks: [Track] = []
    /// Субтитры именно этой серии. Здесь только имена: адреса WebVTT
    /// короткоживущие и приходят заново в `resolve()`.
    var subtitles: [Track] = []
}

struct ResolvedStream {
    /// m3u8 или mp4 — то, что играет AVPlayer.
    let url: URL
    /// Referer и User-Agent, без которых CDN часто отдаёт 403.
    /// Передаются в AVURLAsset через AVURLAssetHTTPHeadersKey.
    let headers: [String: String]
    var qualities: [String] = []
    /// Номер дорожки звука в мастере HLS, если источник знает её имена.
    /// `nil` — играет та, что помечена в мастере как DEFAULT.
    var audio: Int? = nil
    /// Сколько дорожек звука было в источнике, когда выбирали `audio`.
    var audioCount: Int? = nil
    /// Все субтитры серии или фильма со свежими адресами WebVTT.
    /// Пусто — у источника субтитров нет (или это прямая ссылка).
    var subtitles: [SubtitleTrack] = []
    /// Длительность потока в секундах: по ней строится дорожка субтитров в HLS.
    var duration: Double? = nil
    /// Плеер, который отдал поток: «cinemar», «datavex», у прямой ссылки —
    /// имя источника. Заполняется там же, где выбирается ответивший кандидат,
    /// поэтому шторка в плеере и диагностика показывают одно и то же.
    var player: String? = nil

    /// Номер дорожки для плеера: только если список дорожек не разъехался.
    ///
    /// Номер считается по порядку имён у источника, а плеер нумерует дорожки
    /// мастера. Список между показом карточки и запуском мог обновиться —
    /// тогда лучше сыграть дорожку по умолчанию, чем чужую озвучку.
    func audioOption(optionsCount: Int) -> Int? {
        guard let audio, let audioCount, audioCount == optionsCount else { return nil }
        return audio
    }
}

protocol VideoSource {
    var name: String { get }
    func search(_ query: String) async throws -> [Movie]
    /// Разделы каталога, которые источник умеет листать: «Новинки», «Фильмы».
    /// Пусто — источник их не отдаёт (прямая ссылка).
    var sections: [CatalogSection] { get }
    /// Подборки источника: плашки со страницы подборок. Пусто — их нет.
    func collections() async throws -> [CatalogCollection]
    /// Страница раздела: карточки, каталог фильтров и общее число под фильтром.
    /// `filter` уходит cookie; `nil` — обычная выдача без фильтров.
    func listing(
        _ section: CatalogSection,
        page: Int,
        filter: ListingFilter?
    ) async throws -> ListingPage
    /// Озвучки фильма. Пусто — у источника нет выбора (прямая ссылка).
    func tracks(_ movie: Movie) async throws -> [Track]
    /// Сезоны сериала. Пусто — это фильм или источник не делит на сезоны.
    func seasons(_ movie: Movie) async throws -> [Season]
    /// Субтитры фильма или объединение по сериям. Пусто — их нет.
    func subtitles(_ movie: Movie) async throws -> [Track]
    /// Поток серии и/или выбранной озвучки; `nil` — то, что источник считает
    /// первым: у фильма первая озвучка, у сериала первая серия.
    func resolve(_ movie: Movie, track: Track?, episode: Episode?) async throws -> ResolvedStream
    /// Плееры источника, между которыми можно выбирать: «cinemar», «datavex».
    /// Пусто — выбора нет, играет единственный.
    var playerNames: [String] { get }
    /// Тот же поток другим плеером источника: `preferring` — выбранный
    /// человеком, `avoiding` — играющий сейчас. Источник без второго плеера
    /// ошибку не бросает, а играет то, что умеет.
    func resolve(
        _ movie: Movie,
        track: Track?,
        episode: Episode?,
        preferring preferred: String?,
        avoiding player: String?
    ) async throws -> ResolvedStream
    /// Карточка фильма для внутренней страницы. Источники без неё (прямая
    /// ссылка) возвращают nil — страница тогда показывает только название.
    func info(_ movie: Movie) async throws -> MovieInfo?
    /// Всё для внутренней страницы за один заход на сайт.
    func card(_ movie: Movie) async -> MovieCard
    /// Плеер источника с честными подписями озвучек — на него экран уходит,
    /// когда человек явно выбрал студию. `nil` — такого нет, выбор остаётся
    /// на основном плеере.
    var accurateTrackPlayer: String? { get }
}

extension VideoSource {
    /// По умолчанию отдельного «честного» плеера нет (прямая ссылка, один плеер).
    var accurateTrackPlayer: String? { nil }
}

/// Что карточка узнаёт о фильме.
///
/// Одна загрузка вместо четырёх: страница и embed плеера нужны сразу всем
/// разборщикам. Пока они не пришли, экран не знает, сериал это или фильм,
/// поэтому кнопки «Смотреть» и «Просмотрено» до готовности карточки не рисуются.
struct MovieCard {
    var info: MovieInfo?
    /// Страница говорит, что это сериал. Нужно, чтобы отличить фильм от
    /// сериала, у которого серии не разобрались.
    var isSeries: Bool = false
    var tracks: [Track] = []
    var subtitles: [Track] = []
    var seasons: [Season] = []
}

extension VideoSource {
    /// У источника нет разделов каталога — раздел остаётся пустым.
    var sections: [CatalogSection] { [] }
    /// У источника нет подборок — раздел остаётся пустым.
    func collections() async throws -> [CatalogCollection] { [] }
    func listing(
        _ section: CatalogSection,
        page: Int,
        filter: ListingFilter?
    ) async throws -> ListingPage {
        ListingPage(movies: [], catalog: nil, total: nil)
    }
    func info(_ movie: Movie) async throws -> MovieInfo? { nil }
    func tracks(_ movie: Movie) async throws -> [Track] { [] }
    func seasons(_ movie: Movie) async throws -> [Season] { [] }
    func subtitles(_ movie: Movie) async throws -> [Track] { [] }
    /// У источника один плеер — выбора нет.
    var playerNames: [String] { [] }

    /// По умолчанию — те же четыре запроса по очереди. Источник, у которого
    /// они делят одну страницу, переопределяет и качает её один раз.
    func card(_ movie: Movie) async -> MovieCard {
        MovieCard(
            info: try? await info(movie),
            tracks: (try? await tracks(movie)) ?? [],
            subtitles: (try? await subtitles(movie)) ?? [],
            seasons: (try? await seasons(movie)) ?? []
        )
    }

    /// Самый частый вызов: играем то, что источник считает первым.
    func resolve(_ movie: Movie) async throws -> ResolvedStream {
        try await resolve(movie, track: nil, episode: nil)
    }

    /// У источника один плеер — переключать некуда.
    func resolve(
        _ movie: Movie,
        track: Track?,
        episode: Episode?,
        preferring preferred: String?,
        avoiding player: String?
    ) async throws -> ResolvedStream {
        try await resolve(movie, track: track, episode: episode)
    }
}
