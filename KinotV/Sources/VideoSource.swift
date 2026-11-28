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

struct ResolvedStream {
    /// m3u8 или mp4 — то, что играет AVPlayer.
    let url: URL
    /// Referer и User-Agent, без которых CDN часто отдаёт 403.
    /// Передаются в AVURLAsset через AVURLAssetHTTPHeadersKey.
    let headers: [String: String]
    var qualities: [String] = []
}

protocol VideoSource {
    var name: String { get }
    func search(_ query: String) async throws -> [Movie]
    /// Озвучки фильма. Пусто — у источника нет выбора (прямая ссылка).
    func tracks(_ movie: Movie) async throws -> [Track]
    /// Поток выбранной озвучки; `nil` — первая из плейлиста.
    func resolve(_ movie: Movie, track: Track?) async throws -> ResolvedStream
    /// Карточка фильма для внутренней страницы. Источники без неё (прямая
    /// ссылка) возвращают nil — страница тогда показывает только название.
    func info(_ movie: Movie) async throws -> MovieInfo?
}

extension VideoSource {
    func info(_ movie: Movie) async throws -> MovieInfo? { nil }
    func tracks(_ movie: Movie) async throws -> [Track] { [] }
    func resolve(_ movie: Movie) async throws -> ResolvedStream {
        try await resolve(movie, track: nil)
    }
}
