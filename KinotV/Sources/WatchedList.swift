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

    init(
        id: String,
        title: String,
        sourceName: String,
        pageURL: URL,
        posterURL: URL? = nil,
        watchedAt: Date = Date(),
        progress: Double = 1
    ) {
        self.id = id
        self.title = title
        self.sourceName = sourceName
        self.pageURL = pageURL
        self.posterURL = posterURL
        self.watchedAt = watchedAt
        self.progress = progress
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
    }

    /// Что показать рядом с названием.
    var status: WatchStatus {
        if progress >= Self.watchedThreshold { return .watched }
        if progress > Self.startedThreshold { return .inProgress(progress) }
        return .unstarted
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

    func contains(_ id: String) -> Bool {
        entries.contains { $0.id == id }
    }

    /// Что показать рядом с названием в выдаче.
    func status(of id: String) -> WatchStatus {
        entries.first { $0.id == id }?.status ?? .unstarted
    }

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
    /// остаётся более ранняя отметка и больший прогресс, дубликаты выкидываются.
    static func merged(_ lhs: WatchedList, _ rhs: WatchedList) -> WatchedList {
        var result = lhs
        for entry in rhs.entries {
            if let index = result.entries.firstIndex(where: { $0.id == entry.id }) {
                var kept = result.entries[index]
                kept.progress = max(kept.progress, entry.progress)
                if entry.watchedAt < kept.watchedAt { kept.watchedAt = entry.watchedAt }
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
