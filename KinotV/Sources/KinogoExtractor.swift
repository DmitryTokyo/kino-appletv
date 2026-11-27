import Foundation

/// Экстрактор Kinogo: страница фильма → iframe плеера cinemar.cc → плейлист → m3u8.
///
/// Цепочка (проверено на живом kinogo.ec 2026-11-27):
///
/// 1. `data-src` iframe ведёт на `https://cinemar.cc/embed/<vid>/+<токен>`.
///    Токен в пути обязателен: без него embed отдаёт 404. Он одноразовый —
///    берём со свежей страницы фильма при каждом resolve.
/// 2. Embed-страница содержит вызов `Cinemar({...,"file":"#2…"})`.
///    `file` — не base64: это base64, разрезанный разделителем и завёрнутый
///    в куски с ротацией и цифрой-указателем в конце каждого куска.
/// 3. После разрезания и декодирования получается JSON-плейлист озвучек
///    (у каждой свой `data`), сам поток в нём не лежит.
/// 4. `POST https://cinemar.cc/api/playlist/load` с телом `"<data>"` отдаёт
///    ссылку на мастер-плейлист HLS. Ссылка живёт недолго (`:2026112707` в
///    пути — час выдачи), поэтому resolve выполняется перед каждым запуском.
///
/// Точки, которые ломаются при смене плеера, перечислены в `docs/kinogo.md`.
struct KinogoExtractor {
    /// Домен плеера. Если плеер переехал на другой домен — менять здесь.
    var playerHost = "cinemar.cc"

    private let http = HTTP()

    // MARK: - Шаг 1. Поиск

    func search(_ query: String, baseURL: URL) async throws -> [Movie] {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "do", value: "search"),
            URLQueryItem(name: "subaction", value: "search"),
            URLQueryItem(name: "story", value: query),
        ]
        guard let url = components.url else { throw KinogoError.malformedURL }
        let html = try await http.string(url)
        return Self.parseSearch(html, base: baseURL)
    }

    /// Результат поиска — блоки `<div id="…" class="shortstory">`.
    static func parseSearch(_ html: String, base: URL) -> [Movie] {
        let blocks = html.components(separatedBy: #"class="shortstory""#)
        var seen = Set<String>()
        var movies: [Movie] = []

        for block in blocks {
            // Заголовок — единственный <h2> внутри ссылки на фильм; постер ленивый (data-src).
            guard let href = HTTP.firstMatch(
                in: block,
                pattern: #"<a href="(https?://[^"]+)">\s*<h2>(.*?)</h2>"#,
                group: 1
            ), let title = HTTP.firstMatch(
                in: block,
                pattern: #"<a href="https?://[^"]+">\s*<h2>(.*?)</h2>"#,
                group: 1
            ), let pageURL = URL(string: href),
                  pageURL.host == base.host,
                  !seen.contains(href) else { continue }

            seen.insert(href)
            let poster = HTTP.firstMatch(in: block, pattern: #"<img data-src="([^"]+)""#, group: 1)
            movies.append(Movie(
                id: href,
                sourceName: "Kinogo",
                title: Self.decodeHTMLEntities(title),
                pageURL: pageURL,
                posterURL: poster.flatMap { URL(string: $0, relativeTo: base)?.absoluteURL }
            ))
        }
        return movies
    }

    // MARK: - Шаг 2. Страница фильма → iframe плеера

    /// Плееры на странице лежат в `data-src` (ленивая загрузка), а не в `src`:
    /// `<iframe data-src="https://cinemar.cc/embed/…">` и запасные
    /// `<li data-provider="N" data-src="…">`. Берём iframe на домене плеера,
    /// иначе — первый не-youtube (трейлер идёт первым в разметке).
    static func playerIframe(in html: String, playerHost: String) -> URL? {
        let urls = matches(in: html, pattern: #"data-src="(https?://[^"]+)""#)
            .compactMap(URL.init(string:))
        if let player = urls.first(where: { $0.host?.hasSuffix(playerHost) == true }) {
            return player
        }
        return urls.first { $0.host?.contains("youtube") != true }
    }

    // MARK: - Шаг 3. Плейлист из embed-страницы

    func resolve(pageURL: URL, baseURL: URL) async throws -> ResolvedStream {
        let pageHTTP = HTTP(headers: ["Referer": baseURL.absoluteString])
        let pageHTML = try await pageHTTP.string(pageURL)

        guard let playerURL = Self.playerIframe(in: pageHTML, playerHost: playerHost) else {
            throw KinogoError.playerIframeNotFound
        }

        let embedHTTP = HTTP(headers: ["Referer": pageURL.absoluteString])
        let embedHTML = try await embedHTTP.string(playerURL)

        guard let blob = HTTP.firstMatch(in: embedHTML, pattern: #""file":"(#2[^"]+)""#, group: 1) else {
            throw KinogoError.playlistNotFound
        }
        let tracks = try Self.decodePlaylist(blob)
        guard let track = tracks.first else { throw KinogoError.playlistEmpty }

        let stream = try await loadStream(track, playerURL: playerURL)
        guard let streamURL = URL(string: stream.file) else { throw KinogoError.malformedURL }

        // CDN отдаёт поток и без Referer, но с ним ведёт себя стабильнее.
        let origin = "https://\(playerURL.host ?? playerHost)/"
        return ResolvedStream(
            url: streamURL,
            headers: ["Referer": origin, "User-Agent": HTTP.defaultUserAgent]
        )
    }

    /// POST /api/playlist/load, тело — JSON-строка с `data` озвучки.
    func loadStream(_ track: KinogoTrack, playerURL: URL) async throws -> KinogoStream {
        guard let origin = URL(string: "https://\(playerURL.host ?? playerHost)"),
              let trackData = track.data else {
            throw KinogoError.playlistEmpty
        }
        var request = URLRequest(url: origin.appendingPathComponent("api/playlist/load"))
        request.timeoutInterval = 20
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://\(playerURL.host ?? playerHost)/", forHTTPHeaderField: "Origin")
        request.setValue(playerURL.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue(HTTP.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        // Сервер ждёт именно JSON-строку, а не объект: JSON.stringify(currentItem.data).
        request.httpBody = try JSONEncoder().encode(trackData)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw KinogoError.apiFailed((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        do {
            return try JSONDecoder().decode(KinogoStream.self, from: data)
        } catch {
            throw KinogoError.apiFailed(http.statusCode)
        }
    }

    // MARK: - Обфускация плейлиста

    /// Размер куска, после которого применяется ротация (`self._ml` в плеере).
    static let chunkLimit = 32

    /// Маркер обфусцированного плейлиста в поле `file` (`load()` проверяет `#2`).
    static let blobPrefix = "#2"

    /// `file` → JSON-плейлист озвучек.
    ///
    /// Формат: `#2` + два символа — десятичный код разделителя (обычно `35` = `#`)
    /// + куски, разделённые этим символом. В каждом куске длиннее 32 символов
    /// последний символ — цифра `e`: первые `e` символов переехали в конец,
    /// а перед ними лежат `e` символов-заглушек. Куски склеиваются, а результат
    /// декодируется как base64 → `escape()` → `decodeURIComponent()` → JSON.
    static func decodePlaylist(_ blob: String) throws -> [KinogoTrack] {
        guard blob.hasPrefix(blobPrefix) else { throw KinogoError.playlistNotFound }
        let body = blob.dropFirst(blobPrefix.count)
        guard body.count > 2, let separatorCode = Int(body.prefix(2)),
              let separator = UnicodeScalar(UInt32(separatorCode)) else {
            throw KinogoError.playlistNotFound
        }

        let joined = detokenize(String(body.dropFirst(2)), separator: Character(separator))
        // atob терпит длину не кратно 4 только с добивкой: readString() в плеере дописывает «=».
        let padded = joined.count % 4 == 0 ? joined : joined + String(repeating: "=", count: 4 - joined.count % 4)
        guard let packed = Data(base64Encoded: padded, options: [.ignoreUnknownCharacters]) else {
            throw KinogoError.playlistNotFound
        }
        let json = jsUnescape(packed)
        do {
            return Self.flatten(try JSONDecoder().decode([KinogoTrack].self, from: json))
        } catch {
            throw KinogoError.playlistDecodeFailed
        }
    }

    /// Разворачивает дерево папок и оставляет только листья с ключом `data`.
    static func flatten(_ nodes: [KinogoTrack]) -> [KinogoTrack] {
        var tracks: [KinogoTrack] = []
        for node in nodes {
            if let folder = node.folder, !folder.isEmpty {
                tracks += flatten(folder)
            } else if node.data != nil {
                tracks.append(node)
            }
        }
        return tracks
    }

    /// Обратная операция к `slice()` плеера.
    ///
    /// Кусок длиннее 32 символов: `A(e)` + мусор(e) + `B` + мусор(e) + цифра `e`.
    /// Результат — `B` + `A`: середина куска плюс первые `e` символов.
    static func detokenize(_ payload: String, separator: Character) -> String {
        payload.split(separator: separator, omittingEmptySubsequences: false).map { part -> String in
            guard part.count > chunkLimit, let pointer = part.last?.wholeNumberValue else {
                return String(part)
            }
            let body = part.dropLast() // без цифры-указателя
            guard 3 * pointer <= body.count else { return String(body) }
            let middleStart = body.index(body.startIndex, offsetBy: 2 * pointer)
            let middleEnd = body.index(body.endIndex, offsetBy: -pointer)
            let prefixEnd = body.index(body.startIndex, offsetBy: pointer)
            // Порядок: середина куска, затем префикс из начала.
            return String(body[middleStart..<middleEnd]) + String(body[body.startIndex..<prefixEnd])
        }.joined()
    }

    /// `escape()` → `decodeURIComponent()` из плеера: `%XX` — байт, `%uXXXX` — UTF-16.
    static func jsUnescape(_ bytes: Data) -> Data {
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        func hexValue(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 48...57: return byte - 48
            case 65...70: return byte - 55
            case 97...102: return byte - 87
            default: return nil
            }
        }
        let src = [UInt8](bytes)
        var i = 0
        while i < src.count {
            if src[i] == 37, i + 2 < src.count, let hi = hexValue(src[i + 1]), let lo = hexValue(src[i + 2]) {
                if src[i + 1] == 117, i + 5 < src.count, // %uXXXX
                   let a = hexValue(src[i + 2]), let b = hexValue(src[i + 3]),
                   let c = hexValue(src[i + 4]), let d = hexValue(src[i + 5]) {
                    let unit = UInt32(a) << 12 | UInt32(b) << 8 | UInt32(c) << 4 | UInt32(d)
                    out.append(contentsOf: Array(String(UnicodeScalar(unit) ?? "?").utf8))
                    i += 6
                    continue
                }
                out.append(hi << 4 | lo)
                i += 3
            } else {
                out.append(src[i])
                i += 1
            }
        }
        return Data(out)
    }

    // MARK: - Вспомогательное

    static func matches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            guard $0.numberOfRanges > 1 else { return nil }
            return ns.substring(with: $0.range(at: 1))
        }
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&laquo;", with: "«")
            .replacingOccurrences(of: "&raquo;", with: "»")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}

/// Узел плейлиста. У сериалов вложенность: сезон → серия → озвучки,
/// поэтому `folder` разворачивается в плоский список перед выбором.
struct KinogoTrack: Decodable {
    let id: String?
    let title: String
    let data: String?
    let folder: [KinogoTrack]?
}

/// Ответ `/api/playlist/load`: ссылка на мастер-плейлист HLS.
struct KinogoStream: Decodable {
    let file: String
    let duration: Double?
    let subtitle: String?
}

enum KinogoError: Error {
    case malformedURL
    case playerIframeNotFound
    case playlistNotFound
    case playlistEmpty
    case playlistDecodeFailed
    case apiFailed(Int)
}
