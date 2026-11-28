import Foundation

/// Экстрактор Kinogo: страница фильма → iframe плеера → плейлист → m3u8.
///
/// Цепочка (проверено на живом сайте 2026-11-27):
///
/// 1. `data-src` iframe ведёт на `https://<player>/embed/<vid>/+<токен>`.
///    Токен в пути обязателен: без него embed отдаёт 404. Он одноразовый —
///    берём со свежей страницы фильма при каждом resolve.
/// 2. Embed-страница содержит вызов `Cinemar({...,"file":"#2…"})`.
///    `file` — не base64: это base64, разрезанный разделителем и завёрнутый
///    в куски с ротацией и цифрой-указателем в конце каждого куска.
/// 3. После разрезания и декодирования получается JSON-плейлист озвучек
///    (у каждой свой `data`), сам поток в нём не лежит.
/// 4. `POST https://<player>/api/playlist/load` с телом `"<data>"` отдаёт
///    ссылку на мастер-плейлист HLS. Ссылка живёт недолго (`:2026112707` в
///    пути — час выдачи), поэтому resolve выполняется перед каждым запуском.
///
/// Домены сайта и плеера приходят из `config/sources.json`, разметка — из
/// `KinogoRecipe`. Точки поломки перечислены в `docs/kinogo.md`.
struct KinogoExtractor {
    let config: SourceConfig

    /// Сеть. В тестах подменяется заглушкой с записанными ответами.
    var client: any HTTPClient = HTTP()

    // MARK: - Шаг 1. Поиск

    func search(_ query: String, baseURL: URL) async throws -> [Movie] {
        guard let url = config.searchURL(base: baseURL, query: query) else {
            throw KinogoError.malformedURL
        }
        let html = try await client.string(url)
        return Self.parseSearch(html, base: baseURL, name: config.name)
    }

    /// Результат поиска — блоки `<div id="…" class="shortstory">`.
    static func parseSearch(_ html: String, base: URL, name: String = "Kinogo") -> [Movie] {
        let blocks = html.components(separatedBy: KinogoRecipe.searchBlock)
        var seen = Set<String>()
        var movies: [Movie] = []

        for block in blocks {
            // Заголовок — единственный <h2> внутри ссылки на фильм; постер ленивый (data-src).
            guard let href = HTTP.firstMatch(in: block, pattern: KinogoRecipe.searchLink, group: 1),
                  let title = HTTP.firstMatch(in: block, pattern: KinogoRecipe.searchTitle, group: 1),
                  let pageURL = URL(string: href),
                  pageURL.host == base.host,
                  !seen.contains(href) else { continue }

            seen.insert(href)
            let poster = HTTP.firstMatch(in: block, pattern: KinogoRecipe.poster, group: 1)
            movies.append(Movie(
                id: href,
                sourceName: name,
                title: Self.decodeHTMLEntities(title),
                pageURL: pageURL,
                posterURL: poster.flatMap { URL(string: $0, relativeTo: base)?.absoluteURL },
                countries: Self.countries(in: block)
            ))
        }
        return movies
    }

    /// Страны из карточки выдачи: `<b>Страна:</b><a …>США</a>, <a …>Австралия</a>`.
    /// Список бывает пустым — тогда подпись остаётся без страны, но не ломается.
    static func countries(in block: String) -> [String] {
        guard let span = HTTP.firstMatch(in: block, pattern: KinogoRecipe.countryBlock, group: 1) else {
            return []
        }
        return matches(in: span, pattern: KinogoRecipe.countryLink)
            .map { decodeHTMLEntities($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    // MARK: - Шаг 1.5. Карточка фильма

    /// Внутренняя страница: метаданные и описание.
    ///
    /// Берём из JSON-LD (`<script type="application/ld+json">`, schema.org Movie):
    /// там лежат название, оригинальное название, год, жанры, страна, актёры,
    /// режиссёр, длительность и полноразмерный постер. Разметка сама по себе
    /// стабильнее вёрстки — при редизайне страницы ломается реже.
    /// Оценки КП/ИМДб и запасное описание — регуляркой из HTML.
    func info(pageURL: URL, baseURL: URL) async throws -> MovieInfo {
        let pageHTTP = client.with(headers: ["Referer": baseURL.absoluteString])
        return try Self.parseInfo(try await pageHTTP.string(pageURL), base: baseURL)
    }

    static func parseInfo(_ html: String, base: URL) throws -> MovieInfo {
        let schemas = matches(in: html, pattern: KinogoRecipe.jsonLD)
            .compactMap { $0.data(using: .utf8) }
            .compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        guard let schema = schemas.first(where: { schema in
            let type = schema["@type"] as? String
            return KinogoRecipe.jsonTypes.contains(type ?? "")
        }) else {
            throw KinogoError.infoNotFound
        }

        let rawTitle = schema["name"] as? String ?? ""
        let year = (schema["dateCreated"] as? String)
            .flatMap { Int($0.prefix(4)) }
            ?? Int(HTTP.firstMatch(in: rawTitle, pattern: KinogoRecipe.yearInTitle, group: 1) ?? "")
        let poster = (schema["image"] as? String)
            .flatMap { URL(string: $0, relativeTo: base)?.absoluteURL }

        var info = MovieInfo(title: strippingYear(rawTitle), year: year)
        info.originalTitle = (schema["alternateName"] as? String).flatMap {
            $0 == rawTitle || $0.isEmpty ? nil : $0
        }
        info.posterURL = poster
        info.genres = schema["genre"] as? [String] ?? []
        info.countries = names(in: schema["countryOfOrigin"])
        info.cast = names(in: schema["actor"])
        info.director = names(in: schema["director"]).first
        info.duration = humanDuration(schema["duration"] as? String)

        if let rating = schema["aggregateRating"] as? [String: Any] {
            info.siteRating = number(rating["ratingValue"])
            info.votes = number(rating["ratingCount"]).map(Int.init)
        }

        info.description = Self.plainText(
            schema["description"] as? String
                ?? HTTP.firstMatch(in: html, pattern: KinogoRecipe.descriptionBlock, group: 1)
                ?? ""
        )

        // КП и ИМДб стоят рядом с постером, в JSON-LD их нет.
        info.kpRating = HTTP.firstMatch(in: html, pattern: KinogoRecipe.kpRating, group: 1)
        info.imdbRating = HTTP.firstMatch(in: html, pattern: KinogoRecipe.imdbRating, group: 1)
        return info
    }

    /// `PT1H45M` → «1 ч 45 мин». Секунды не показываем.
    static func humanDuration(_ iso: String?) -> String? {
        guard let iso, iso.hasPrefix(KinogoRecipe.durationPrefix) else { return nil }
        let hours = Int(matches(in: iso, pattern: KinogoRecipe.durationHours).first ?? "")
        let minutes = Int(matches(in: iso, pattern: KinogoRecipe.durationMinutes).first ?? "")
        switch (hours, minutes) {
        case let (h?, m?): return "\(h) ч \(m) мин"
        case let (h?, nil): return "\(h) ч"
        case let (nil, m?): return "\(m) мин"
        default: return nil
        }
    }

    static func names(in value: Any?) -> [String] {
        (value as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
    }

    static func number(_ value: Any?) -> Double? {
        if let text = value as? String { return Double(text.replacingOccurrences(of: ",", with: ".")) }
        return (value as? NSNumber)?.doubleValue
    }

    /// Текст без тегов и лишних пробелов.
    static func plainText(_ html: String) -> String {
        let stripped = html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        return decodeHTMLEntities(stripped)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Шаг 2. Страница фильма → iframe плеера

    /// Плееры на странице лежат в `data-src` (ленивая загрузка), а не в `src`:
    /// `<iframe data-src="https://<player>/embed/…">` и запасные
    /// `<li data-provider="N" data-src="…">`. Берём iframe на известном домене
    /// плеера, иначе — первый не-трейлер.
    static func playerIframe(in html: String, playerHosts: [String]) -> URL? {
        let urls = matches(in: html, pattern: KinogoRecipe.lazySource)
            .compactMap(URL.init(string:))
        if let player = urls.first(where: { url in
            guard let host = url.host else { return false }
            return playerHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
        }) {
            return player
        }
        return urls.first { $0.host?.contains(KinogoRecipe.trailerHost) != true }
    }

    /// Один хост: короткая форма для тестов и для вызова без конфига.
    static func playerIframe(in html: String, playerHost: String) -> URL? {
        playerIframe(in: html, playerHosts: [playerHost])
    }

    // MARK: - Шаг 3. Плейлист из embed-страницы

    /// Что даёт embed-страница: адрес плеера (токен в пути) и развёрнутый
    /// список озвучек. Общее для выбора озвучки и для resolve.
    struct Playlist {
        let playerURL: URL
        let tracks: [KinogoTrack]
    }

    func playlist(pageURL: URL, baseURL: URL) async throws -> Playlist {
        let pageHTML = try await resolvePageHTML(pageURL: pageURL, baseURL: baseURL)

        guard let playerURL = Self.playerIframe(in: pageHTML, playerHosts: config.playerHosts) else {
            throw KinogoError.playerIframeNotFound
        }

        let embedHTTP = client.with(headers: ["Referer": pageURL.absoluteString])
        let embedHTML = try await embedHTTP.string(playerURL)

        guard let blob = Self.playlistBlob(in: embedHTML) else {
            throw KinogoError.playlistNotFound
        }
        return Playlist(playerURL: playerURL, tracks: Self.flatten(try Self.decodePlaylist(blob)))
    }

    /// Озвучки фильма: то, из чего выбирает человек на странице.
    /// Заголовки чистим от разметки — у части озвучек в `title` лежит флаг
    /// страны (`<img src="/flags/us.png" alt=""> English (Original)`).
    func tracks(pageURL: URL, baseURL: URL) async throws -> [Track] {
        let playlist = try await playlist(pageURL: pageURL, baseURL: baseURL)
        return Self.selectable(playlist.tracks).map {
            Track(id: $0.id, title: Self.plainText($0.track.title))
        }
    }

    /// `trackID` — id озвучки из `tracks()`. `nil` или неизвестный id —
    /// первая озвучка: плейлист мог обновиться между показом списка и запуском.
    func resolve(pageURL: URL, baseURL: URL, trackID: String? = nil) async throws -> ResolvedStream {
        let playlist = try await playlist(pageURL: pageURL, baseURL: baseURL)
        let options = Self.selectable(playlist.tracks)
        guard let picked = options.first(where: { $0.id == trackID }) ?? options.first else {
            throw KinogoError.playlistEmpty
        }

        let stream = try await loadStream(picked.track, playerURL: playlist.playerURL)
        guard let streamURL = URL(string: stream.file) else { throw KinogoError.malformedURL }

        // CDN отдаёт поток и без Referer, но с ним ведёт себя стабильнее.
        let origin = "https://\(playlist.playerURL.host ?? config.playerHosts.first ?? "")/"
        return ResolvedStream(
            url: streamURL,
            headers: ["Referer": origin, "User-Agent": HTTP.defaultUserAgent]
        )
    }

    /// Плоский список озвучек с устойчивым id: id плеера, а если его нет —
    /// позиция. Тот же id видят `Track` и `resolve`.
    static func selectable(_ leaves: [KinogoTrack]) -> [(id: String, track: KinogoTrack)] {
        leaves.enumerated().map { (id: $0.element.id ?? "index-\($0.offset)", track: $0.element) }
    }

    /// HTML страницы фильма: нужен и resolve, и диагностике (`info.parse`).
    func resolvePageHTML(pageURL: URL, baseURL: URL) async throws -> String {
        let pageHTTP = client.with(headers: ["Referer": baseURL.absoluteString])
        return try await pageHTTP.string(pageURL)
    }

    /// POST /api/playlist/load, тело — JSON-строка с `data` озвучки.
    func loadStream(_ track: KinogoTrack, playerURL: URL) async throws -> KinogoStream {
        guard let origin = URL(string: "https://\(playerURL.host ?? config.playerHosts.first ?? "")"),
              let trackData = track.data else {
            throw KinogoError.playlistEmpty
        }
        var request = URLRequest(url: origin.appendingPathComponent(config.playlistAPIPath))
        request.timeoutInterval = 20
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://\(playerURL.host ?? config.playerHosts.first ?? "")/", forHTTPHeaderField: "Origin")
        request.setValue(playerURL.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue(HTTP.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        // Сервер ждёт именно JSON-строку, а не объект: JSON.stringify(currentItem.data).
        request.httpBody = try JSONEncoder().encode(trackData)

        let (data, http) = try await client.data(for: request)
        guard (200..<300).contains(http.statusCode) else {
            throw KinogoError.apiFailed(http.statusCode)
        }
        do {
            return try JSONDecoder().decode(KinogoStream.self, from: data)
        } catch {
            throw KinogoError.apiFailed(http.statusCode)
        }
    }

    // MARK: - Обфускация плейлиста

    /// Блоб плейлиста из embed-страницы: `"file":"#2…"`.
    static func playlistBlob(in html: String) -> String? {
        HTTP.firstMatch(in: html, pattern: KinogoRecipe.playerBlob, group: 1)
    }

    /// `file` → JSON-плейлист озвучек.
    ///
    /// Формат: `#2` + два символа — десятичный код разделителя (обычно `35` = `#`)
    /// + куски, разделённые этим символом. В каждом куске длиннее 32 символов
    /// последний символ — цифра `e`: первые `e` символов переехали в конец,
    /// а перед ними лежат `e` символов-заглушек. Куски склеиваются, а результат
    /// декодируется как base64 → `escape()` → `decodeURIComponent()` → JSON.
    static func decodePlaylist(_ blob: String) throws -> [KinogoTrack] {
        let prefix = KinogoRecipe.blobPrefix
        guard blob.hasPrefix(prefix) else { throw KinogoError.playlistNotFound }
        let body = blob.dropFirst(prefix.count)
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
            guard part.count > KinogoRecipe.chunkLimit, let pointer = part.last?.wholeNumberValue else {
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
            guard src[i] == 37 else {  // '%'
                out.append(src[i])
                i += 1
                continue
            }
            // `%uXXXX` проверяется первым: 'u' не hex-цифра, до %XX дело не доходит.
            if i + 5 < src.count, src[i + 1] == 117,
               let a = hexValue(src[i + 2]), let b = hexValue(src[i + 3]),
               let c = hexValue(src[i + 4]), let d = hexValue(src[i + 5]) {
                let unit = UInt32(a) << 12 | UInt32(b) << 8 | UInt32(c) << 4 | UInt32(d)
                out.append(contentsOf: Array(String(UnicodeScalar(unit) ?? "?").utf8))
                i += 6
                continue
            }
            if i + 2 < src.count, let hi = hexValue(src[i + 1]), let lo = hexValue(src[i + 2]) {
                out.append(hi << 4 | lo)
                i += 3
                continue
            }
            out.append(src[i])
            i += 1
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
    case infoNotFound
}
