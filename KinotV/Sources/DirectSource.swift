import Foundation

/// Ручная вставка прямой ссылки (mp4/HLS) — работает без всяких сайтов.
/// Заодно служит проверкой плеера: путь «ссылка → видео» не зависит от экстракторов.
final class DirectSource: VideoSource {
    let name = "Ссылка"

    func search(_ query: String) async throws -> [Movie] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("http"), let url = URL(string: trimmed) else { return [] }
        return [Movie(
            id: trimmed,
            sourceName: name,
            title: url.lastPathComponent.isEmpty ? trimmed : url.lastPathComponent,
            pageURL: url,
            posterURL: nil
        )]
    }

    func resolve(_ movie: Movie, track: Track?, episode: Episode?) async throws -> ResolvedStream {
        ResolvedStream(url: movie.pageURL, headers: [:], player: name)
    }
}
