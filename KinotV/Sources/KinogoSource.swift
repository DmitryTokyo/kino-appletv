import Foundation

/// Источник kinogo: страница фильма → iframe плеера (обычно hdvb) → .m3u8.
/// Простейший случай экстракции: без подписей и JS-песочницы, регэкспами.
///
/// Клоны вращаются (kinogo.biz, kinogo.ec, ...) — базовый URL меняется,
/// когда очередной домен умирает.
final class KinogoSource: VideoSource {
    let name = "Kinogo"
    var baseURL = URL(string: "https://kinogo.biz")!

    private let http = HTTP()

    func search(_ query: String) async throws -> [Movie] {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "do", value: "search"),
            URLQueryItem(name: "subaction", value: "search"),
            URLQueryItem(name: "story", value: query),
        ]
        let html = try await http.string(components.url!)
        return Self.parseSearch(html, base: baseURL)
    }

    func resolve(_ movie: Movie) async throws -> ResolvedStream {
        let html = try await http.string(movie.pageURL)

        // 1. Ищем iframe плеера. У kinogo это сторонний плеер (hdvb и родня).
        // TODO(агент): селектор не проверен по живому сайту — уточнить при отладке.
        guard let iframeURLString = HTTP.firstMatch(
            in: html,
            pattern: #"<iframe[^>]+src="(https?://[^"]+)""#,
            group: 1
        ), let iframeURL = URL(string: iframeURLString) else {
            throw SourceError.playerIframeNotFound
        }

        // 2. Внутри iframe лежит прямая ссылка на плейлист.
        // CDN требует Referer со страницы плеера.
        let referer = "https://\(iframeURL.host ?? baseURL.host ?? "")/"
        let playerHTTP = HTTP(headers: ["Referer": referer])
        let playerHTML = try await playerHTTP.string(iframeURL)

        guard let m3u8 = HTTP.firstMatch(
            in: playerHTML,
            pattern: #"https?://[^"'\s\\]+\.m3u8[^"'\s\\]*"#
        ) else {
            throw SourceError.streamURLNotFound
        }

        return ResolvedStream(
            url: URL(string: m3u8)!,
            headers: ["Referer": referer]
        )
    }

    /// Разбор страницы результатов поиска.
    /// TODO(агент): разметка не проверена — снять живую страницу и уточнить.
    static func parseSearch(_ html: String, base: URL) -> [Movie] {
        guard let regex = try? NSRegularExpression(
            pattern: #"<a[^>]+href="(https?://[^"]+)"[^>]*>([^<]{3,120})</a>"#
        ) else { return [] }
        let ns = html as NSString
        var seen = Set<String>()
        var movies: [Movie] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let url = ns.substring(with: match.range(at: 1))
            let title = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let pageURL = URL(string: url),
                  pageURL.host == base.host,
                  !seen.contains(url),
                  title.count > 3 else { continue }
            seen.insert(url)
            movies.append(Movie(
                id: url,
                sourceName: "Kinogo",
                title: title,
                pageURL: pageURL,
                posterURL: nil
            ))
        }
        return movies
    }
}

enum SourceError: Error {
    case playerIframeNotFound
    case streamURLNotFound
}
