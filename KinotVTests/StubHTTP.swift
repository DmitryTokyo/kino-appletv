import Foundation

/// Подмена сети для тестов: ответы по префиксу URL из фикстур, все запросы
/// пишутся в общий журнал — так проверяется не только результат, но и то, что
/// именно улетает на сайт (Referer, Content-Type, тело POST).
final class StubHTTP: HTTPClient {
    /// Журнал общий для копий, которые создаёт `with(headers:)`.
    final class Log {
        var requests: [URLRequest] = []
    }

    private struct Route {
        let prefix: String
        let status: Int
        let body: Data
    }

    private var routes: [Route] = []
    private let headers: [String: String]
    private let log: Log

    init(headers: [String: String] = [:], log: Log = Log()) {
        self.headers = headers
        self.log = log
    }

    var requests: [URLRequest] { log.requests }

    /// Ответ на запросы, URL которых начинается с `prefix`. Повторная
    /// регистрация того же префикса заменяет ответ.
    @discardableResult
    func on(_ prefix: String, status: Int = 200, body: Data) -> StubHTTP {
        routes.removeAll { $0.prefix == prefix }
        routes.append(Route(prefix: prefix, status: status, body: body))
        return self
    }

    @discardableResult
    func on(_ prefix: String, fixture: String) throws -> StubHTTP {
        on(prefix, body: try Fixture.data(fixture))
    }

    func with(headers extra: [String: String]) -> any HTTPClient {
        let copy = StubHTTP(headers: headers.merging(extra) { _, new in new }, log: log)
        copy.routes = routes
        return copy
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // Заголовки копятся как у настоящего HTTP: сначала клиента, потом свои.
        var request = request
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        log.requests.append(request)

        guard let url = request.url else { throw URLError(.badURL) }
        let route = routes.first { url.absoluteString.hasPrefix($0.prefix) }
        let response = HTTPURLResponse(
            url: url,
            statusCode: route?.status ?? 404,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )
        guard let response else { throw URLError(.badServerResponse) }
        return (route?.body ?? Data(), response)
    }
}
