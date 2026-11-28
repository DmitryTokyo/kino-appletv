import Foundation

/// Источник kinogo: поиск по каталогу → страница фильма → обфусцированный
/// плейлист плеера cinemar.cc → мастер-плейлист HLS.
///
/// Вся работа с плеером и обфускацией — в `KinogoExtractor`, здесь только
/// адреса и приведение к протоколу. Клоны вращаются (kinogo.biz, kinogo.ec, …):
/// базовый URL — изменяемое свойство, по умолчанию живой на 2026-11-27 домен.
final class KinogoSource: VideoSource {
    let name = "Kinogo"
    /// Домен сайта. Меняется, когда очередной клон умирает (сейчас живой — kinogo.ec).
    var baseURL = URL(string: "https://kinogo.ec")!

    private let extractor = KinogoExtractor()

    func search(_ query: String) async throws -> [Movie] {
        try await extractor.search(query, baseURL: baseURL)
    }

    func resolve(_ movie: Movie) async throws -> ResolvedStream {
        try await extractor.resolve(pageURL: movie.pageURL, baseURL: baseURL)
    }

    func info(_ movie: Movie) async throws -> MovieInfo? {
        try await extractor.info(pageURL: movie.pageURL, baseURL: baseURL)
    }
}
