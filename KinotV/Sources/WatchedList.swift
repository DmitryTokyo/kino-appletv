import Foundation

/// Состояние просмотра — то, что видно на постере в выдаче.
enum WatchStatus: Equatable {
    /// Не начинали.
    case unstarted
    /// Начали, но не дошли до конца: доля 0…1 для жёлтого кольца.
    case inProgress(Double)
    /// Досмотрели (или отметили вручную) — зелёная галочка.
    case watched
}

/// Запись о просмотре: снимок карточки на момент отметки.
///
/// Метаданные копируются, а не подтягиваются с сайта заново: список остаётся
/// читаемым, когда домен источника умер или страница фильма пропала.
struct WatchedEntry: Codable, Identifiable, Hashable {
    /// `Movie.id` — стабильный id в рамках источника.
    let id: String
    let title: String
    let sourceName: String
    let pageURL: URL
    var posterURL: URL?
    var watchedAt: Date
    /// Доля просмотра 0…1. Единица — досмотрели или отметили вручную.
    /// В старых записях поля нет — тогда фильм считается просмотренным.
    var progress: Double = 1
    /// Просмотренные серии сериала: ключ `сезон:серия`. `nil` — запись о
    /// фильме или старый формат, где сериал отмечали целиком.
    var episodes: [String]?
    /// Сколько серий в каждом сезоне на момент отметки: ключ — номер сезона.
    /// Знаменатель значка: без него долю просмотренных серий не посчитать.
    var seasonCounts: [String: Int]?

    init(
        id: String,
        title: String,
        sourceName: String,
        pageURL: URL,
        posterURL: URL? = nil,
        watchedAt: Date = Date(),
        progress: Double = 1,
        episodes: [String]? = nil,
        seasonCounts: [String: Int]? = nil
    ) {
        self.id = id
        self.title = title
        self.sourceName = sourceName
        self.pageURL = pageURL
        self.posterURL = posterURL
        self.watchedAt = watchedAt
        self.progress = progress
        self.episodes = episodes
        self.seasonCounts = seasonCounts
    }

    init(movie: Movie, watchedAt: Date = Date(), progress: Double = 1) {
        self.init(
            id: movie.id,
            title: movie.title,
            sourceName: movie.sourceName,
            pageURL: movie.pageURL,
            posterURL: movie.posterURL,
            watchedAt: watchedAt,
            progress: progress
        )
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        sourceName = try container.decode(String.self, forKey: .sourceName)
        pageURL = try container.decode(URL.self, forKey: .pageURL)
        posterURL = try container.decodeIfPresent(URL.self, forKey: .posterURL)
        watchedAt = try container.decode(Date.self, forKey: .watchedAt)
        progress = try container.decodeIfPresent(Double.self, forKey: .progress) ?? 1
        episodes = try container.decodeIfPresent([String].self, forKey: .episodes)
        seasonCounts = try container.decodeIfPresent([String: Int].self, forKey: .seasonCounts)
    }

    /// Что показать рядом с названием.
    ///
    /// У сериала состояние считается по сериям: доля просмотренных серий —
    /// это доля всего сериала. Старая запись без списка серий остаётся
    /// «просмотрено», пока её не тронули.
    var status: WatchStatus {
        if let episodes {
            guard let seasonCounts, !seasonCounts.isEmpty else {
                return episodes.isEmpty ? .unstarted : .watched
            }
            let total = seasonCounts.values.reduce(0, +)
            if total == 0 || episodes.count >= total { return .watched }
            if episodes.isEmpty { return .unstarted }
            return .inProgress(Double(episodes.count) / Double(total))
        }
        if progress >= Self.watchedThreshold { return .watched }
        if progress > Self.startedThreshold { return .inProgress(progress) }
        return .unstarted
    }

    /// Следующая серия: первый непросмотренный эпизод в порядке сезонов.
    /// `nil` — это фильм или все серии отмечены. Нужна ряду «Продолжить
    /// просмотр»: у сериала номер серии полезнее доли всего сериала.
    var nextEpisode: (season: Int, number: Int)? {
        guard let seasonCounts, !seasonCounts.isEmpty else { return nil }
        let seen = Set(episodes ?? [])
        let seasons = seasonCounts.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 1) }
        for season in seasons {
            guard let count = seasonCounts[season], count > 0 else { continue }
            for number in 1...count where !seen.contains("\(season):\(number)") {
                return (season: Int(season) ?? 0, number: number)
            }
        }
        return nil
    }

    /// Отмеченные и все серии — числитель и знаменатель полоски у сериала.
    /// `nil` — это фильм: у него прогресс лежит в `progress`.
    var episodeProgress: (watched: Int, total: Int)? {
        guard let seasonCounts, !seasonCounts.isEmpty else { return nil }
        return (episodes?.count ?? 0, seasonCounts.values.reduce(0, +))
    }

    /// Серии, выведенные из знаменателя: `{"1": 8}` → `["1:1" … "1:8"]`.
    /// Нужны, когда старая запись «просмотрено целиком» встречается со списком.
    static func allEpisodeIDs(in counts: [String: Int]?) -> [String] {
        guard let counts else { return [] }
        var ids: [String] = []
        for (season, count) in counts where count > 0 {
            for number in 1...count { ids.append("\(season):\(number)") }
        }
        return ids
    }

    /// Слияние двух записей по сериям: списки объединяются, знаменатель
    /// берётся по большему числу серий в сезоне.
    mutating func mergeEpisodes(from other: WatchedEntry) {
        var counts = seasonCounts ?? [:]
        for (season, count) in other.seasonCounts ?? [:] {
            counts[season] = max(counts[season] ?? 0, count)
        }
        let mergedCounts: [String: Int]? = counts.isEmpty ? nil : counts

        switch (episodes, other.episodes) {
        case let (mine?, theirs?):
            episodes = Array(Set(mine).union(theirs)).sorted()
        case (nil, let theirs?):
            // Наша сторона — старая запись «целиком»: до первой правки все
            // серии считаются просмотренными.
            let base = status == .watched ? Self.allEpisodeIDs(in: mergedCounts) : []
            episodes = Array(Set(base).union(theirs)).sorted()
        case (let mine?, nil):
            let base = other.status == .watched ? Self.allEpisodeIDs(in: mergedCounts) : []
            episodes = Array(Set(mine).union(base)).sorted()
        case (nil, nil):
            break
        }
        seasonCounts = mergedCounts
    }

    /// Досмотрели: 90% достаточно, титры и обрыв записи не мешают.
    static let watchedThreshold = 0.9
    /// Начали: 0.5% — это примерно полминуты фильма; заставка ещё не в счёт.
    static let startedThreshold = 0.005
    /// Мельче этого прогресс не двигаем: иначе каждый тик плеера уходит в Gist.
    static let progressStep = 0.01

    /// Карточка для сетки и страницы фильма: страны в списке не нужны.
    var movie: Movie {
        Movie(id: id, sourceName: sourceName, title: title, pageURL: pageURL, posterURL: posterURL)
    }
}

/// Список просмотренного: чистые данные, без UI, UserDefaults и сети.
///
/// Файл лежит в `Sources/` и компилируется в тест-таргет как есть, поэтому
/// правила отметок проверяются офлайн, без приставки.
struct WatchedList: Codable, Equatable {
    /// Свежие сверху: последнее отмеченное видно первым.
    private(set) var entries: [WatchedEntry] = []

    init(entries: [WatchedEntry] = []) {
        self.entries = entries
    }

    /// Файл в гисте можно править руками: пустой объект или пропавший ключ
    /// читаются как пустой список, а не как ошибка декодирования.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = try container.decodeIfPresent([WatchedEntry].self, forKey: .entries) ?? []
    }

    var isEmpty: Bool { entries.isEmpty }
    var count: Int { entries.count }

    /// Начатые, но не досмотренные записи — ряд «Продолжить просмотр».
    /// Порядок тот же, что у списка: свежая отметка сверху.
    var inProgress: [WatchedEntry] {
        entries.filter {
            if case .inProgress = $0.status { return true }
            return false
        }
    }

    func contains(_ id: String) -> Bool {
        entries.contains { $0.id == id }
    }

    /// Что показать рядом с названием в выдаче.
    func status(of id: String) -> WatchStatus {
        entries.first { $0.id == id }?.status ?? .unstarted
    }

    // MARK: - Сериалы

    /// Серия просмотрена. Старая запись «сериал целиком» считается
    /// просмотренной во всех сериях, пока её не тронули.
    func isWatched(_ episode: Episode, of id: String) -> Bool {
        guard let entry = entries.first(where: { $0.id == id }) else { return false }
        if let episodes = entry.episodes { return episodes.contains(episode.id) }
        return entry.status == .watched
    }

    /// Сезон просмотрен, когда отмечены все его серии.
    func isWatched(_ season: Season, of id: String) -> Bool {
        guard !season.episodes.isEmpty else { return false }
        return season.episodes.allSatisfy { isWatched($0, of: id) }
    }

    /// Первый сезон, где отмечены не все серии: с него и продолжается просмотр.
    /// Сезон с половиной просмотренных серий — недосмотренный. Все сезоны
    /// просмотрены — первый.
    func firstUnwatchedSeason(in seasons: [Season], of id: String) -> Season? {
        seasons.first { !isWatched($0, of: id) } ?? seasons.first
    }

    /// Поставить или снять отметку одной серии.
    mutating func toggle(_ episode: Episode, of entry: WatchedEntry, seasons: [Season]) {
        setEpisodes(
            [episode.id],
            watched: !isWatched(episode, of: entry.id),
            of: entry,
            seasons: seasons
        )
    }

    /// Поставить или снять отметки всех серий сезона.
    mutating func setSeason(
        _ season: Season,
        watched: Bool,
        of entry: WatchedEntry,
        seasons: [Season]
    ) {
        setEpisodes(season.episodes.map(\.id), watched: watched, of: entry, seasons: seasons)
    }

    /// Прогресс серии из плеера: по 90% серия становится просмотренной.
    /// До порога ничего не пишем — серия просто остаётся неотмеченной.
    mutating func setProgress(
        _ value: Double,
        episode: Episode,
        of entry: WatchedEntry,
        seasons: [Season]
    ) {
        guard value >= WatchedEntry.watchedThreshold else { return }
        setEpisodes([episode.id], watched: true, of: entry, seasons: seasons)
    }

    /// Общая точка отметки серий: создаёт запись, а старую «сериал целиком»
    /// разворачивает в явный список — иначе снятие одной серии ничего бы не
    /// изменило, ведь у записи без списка просмотрены все серии.
    mutating func setEpisodes(
        _ ids: [String],
        watched: Bool,
        of template: WatchedEntry,
        seasons: [Season]
    ) {
        let counts = Self.seasonCounts(in: seasons)

        guard let index = entries.firstIndex(where: { $0.id == template.id }) else {
            guard watched else { return }
            var fresh = template
            fresh.episodes = Array(Set(ids)).sorted()
            fresh.seasonCounts = counts.isEmpty ? nil : counts
            entries.append(fresh)
            sort()
            return
        }

        var entry = entries[index]
        if entry.episodes == nil {
            entry.episodes = entry.status == .watched ? Self.episodeIDs(in: seasons) : []
        }
        if !counts.isEmpty { entry.seasonCounts = counts }

        var set = Set(entry.episodes ?? [])
        if watched { set.formUnion(ids) } else { set.subtract(ids) }

        // Ни одной серии — и записи нет: пустая строка в «Просмотрено» и
        // знаменатель без отметок не нужны.
        if set.isEmpty {
            entries.remove(at: index)
            return
        }
        entry.episodes = set.sorted()
        entries[index] = entry
        sort()
    }

    /// «1:1», «1:2» … по всем сезонам.
    static func episodeIDs(in seasons: [Season]) -> [String] {
        seasons.flatMap { $0.episodes.map(\.id) }
    }

    /// «1»: 8, «2»: 10 — знаменатель для доли на значке.
    static func seasonCounts(in seasons: [Season]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for season in seasons { counts[String(season.number)] = season.episodes.count }
        return counts
    }

    // MARK: - Фильмы

    /// Начать или продолжить просмотр. Прогресс только растёт: вернулись к
    /// началу — кольцо не должно откатиться назад.
    mutating func setProgress(_ value: Double, for entry: WatchedEntry) {
        let clamped = min(max(value, 0), 1)
        let finished = clamped >= WatchedEntry.watchedThreshold

        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            let current = entries[index]
            let next = finished ? 1 : max(current.progress, clamped)
            guard next != current.progress else { return }
            // Мельче шага не пишем: иначе тики плеера каждую секунду уходят в Gist.
            guard next == 1 || next - current.progress >= WatchedEntry.progressStep else { return }
            entries[index].progress = next
        } else {
            var fresh = entry
            fresh.progress = finished ? 1 : clamped
            entries.append(fresh)
            sort()
        }
    }

    /// Отметить просмотренным или снять отметку.
    mutating func toggle(_ entry: WatchedEntry) {
        if contains(entry.id) {
            remove(entry.id)
        } else {
            add(entry)
        }
    }

    /// Повторная отметка того же фильма время не двигает: дата — момент,
    /// когда фильм посмотрели, а не когда в последний раз нажали кнопку.
    mutating func add(_ entry: WatchedEntry) {
        guard !contains(entry.id) else { return }
        entries.append(entry)
        sort()
    }

    mutating func remove(_ id: String) {
        entries.removeAll { $0.id == id }
    }

    mutating func removeAll() {
        entries.removeAll()
    }

    /// Объединение двух списков (локальный и удалённый): по каждому id
    /// остаётся более ранняя отметка и больший прогресс, серии объединяются.
    static func merged(_ lhs: WatchedList, _ rhs: WatchedList) -> WatchedList {
        var result = lhs
        for entry in rhs.entries {
            if let index = result.entries.firstIndex(where: { $0.id == entry.id }) {
                var kept = result.entries[index]
                kept.progress = max(kept.progress, entry.progress)
                if entry.watchedAt < kept.watchedAt { kept.watchedAt = entry.watchedAt }
                kept.mergeEpisodes(from: entry)
                result.entries[index] = kept
            } else {
                result.entries.append(entry)
            }
        }
        result.sort()
        return result
    }

    private mutating func sort() {
        entries.sort { $0.watchedAt > $1.watchedAt }
    }

    // MARK: - JSON

    /// Даты — ISO 8601: файл читается глазами в гисте и не зависит от локали.
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    func encoded() -> Data? {
        try? Self.encoder().encode(self)
    }

    static func decoded(from data: Data) -> WatchedList? {
        try? decoder().decode(WatchedList.self, from: data)
    }
}
