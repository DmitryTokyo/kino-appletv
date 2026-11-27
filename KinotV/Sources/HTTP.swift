import Foundation

/// Тонкая обёртка над URLSession с браузерными заголовками.
/// Сайты-источники проверяют User-Agent и Referer — голый URLSession ловит 403.
struct HTTP {
    let headers: [String: String]

    static let defaultUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    init(headers: [String: String] = [:]) {
        var merged = ["User-Agent": Self.defaultUserAgent, "Accept-Language": "ru,en;q=0.9"]
        for (key, value) in headers { merged[key] = value }
        self.headers = merged
    }

    func data(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }

    func string(_ url: URL) async throws -> String {
        let (data, http) = try await data(url)
        guard http.statusCode == 200 else {
            // TODO: нормальные ошибки с кодом ответа, чтобы апка показывала причину
            throw HTTPError.status(http.statusCode)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Первое совпадение регэкспа в тексте. group = 0 — всё совпадение.
    static func firstMatch(in text: String, pattern: String, group: Int = 0) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(
            in: text,
            range: NSRange(location: 0, length: ns.length)
        ), group < match.numberOfRanges else { return nil }
        let range = match.range(at: group)
        return range.location == NSNotFound ? nil : ns.substring(with: range)
    }
}

enum HTTPError: Error {
    case status(Int)
}
