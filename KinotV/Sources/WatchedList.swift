import Foundation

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

    init(
        id: String,
        title: String,
        sourceName: String,
        pageURL: URL,
        posterURL: URL? = nil,
        watchedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.sourceName = sourceName
        self.pageURL = pageURL
        self.posterURL = posterURL
        self.watchedAt = watchedAt
    }

    init(movie: Movie, watchedAt: Date = Date()) {
        self.init(
            id: movie.id,
            title: movie.title,
            sourceName: movie.sourceName,
            pageURL: movie.pageURL,
            posterURL: movie.posterURL,
            watchedAt: watchedAt
        )
    }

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
    /// остаётся более ранняя отметка, дубликаты выкидываются.
    static func merged(_ lhs: WatchedList, _ rhs: WatchedList) -> WatchedList {
        var result = lhs
        for entry in rhs.entries {
            if let index = result.entries.firstIndex(where: { $0.id == entry.id }) {
                if entry.watchedAt < result.entries[index].watchedAt {
                    result.entries[index] = entry
                }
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
