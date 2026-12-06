import Foundation

/// Локальный HTTP-прокси для HLS.
///
/// Зачем он нужен: CDN (datavex/interkh) отдаёт `410` на сегменты любому не
/// браузерному User-Agent, включая `AppleCoreMedia`, которым ходит AVFoundation.
/// Подменить UA нельзя — на tvOS у `AVURLAsset` нет `AVURLAssetHTTPHeaderFieldsKey`,
/// а HLS-сегменты Apple не пускает через `AVAssetResourceLoader`
/// (`CoreMediaErrorDomain -12881, custom url not redirect`).
///
/// Поэтому плеер ходит на `http://127.0.0.1:<порт>`, а сервер качает мастер,
/// варианты и сегменты своим `URLSession` с Safari-UA. Заодно здесь качество:
/// в мастере остаётся только верхний вариант источника, но не ниже 720p-класса.
///
/// Сервер живёт только пока открыт плеер и слушает только петлю.
///
/// Сокеты, а не `NWListener`: `NWListener` в сетевой песочнице сборки падает
/// с `EINVAL`, а BSD-сокеты работают и на Mac, и на tvOS одинаково.
final class LocalStreamServer {
    /// Порт слушателя. Мастер — `http://127.0.0.1:<порт>/m`.
    let port: UInt16

    private let remoteURL: URL
    private let floor: Int
    /// Субтитры, которые прокси добавляет в мастер: источник отдаёт их
    /// отдельными `.vtt`, и без группы в HLS плеер их не видит.
    private let subtitles: [SubtitleTrack]
    private let duration: Double?
    private let session: URLSession
    private let diagnostics: PlaybackDiagnostics?
    /// Последние сегменты: `AVPlayer` просит куски одного и того же сегмента
    /// параллельно, и без кеша каждый кусок тянул бы весь сегмент из сети
    /// заново. Держим не больше ~90 МБ — это примерно полторы минуты кино.
    private let cache = NSCache<NSString, NSData>()
    /// Плеер просит один адрес помногу раз подряд: качает первый, остальные
    /// ждут его результат. Иначе тринадцать загрузок одного сегмента давят
    /// на CDN, и он рвёт соединение — 06.12.2026 это и висело в журнале.
    private let singleFlight = SingleFlight<Payload>()
    /// Сколько загрузок к CDN идёт одновременно. Плеер на старте просит
    /// больше десяти сегментов сразу, а десятки соединений CDN не держит.
    private let upstream = DispatchSemaphore(value: 4)
    private let queue = DispatchQueue(label: "kinotv.local-stream", attributes: .concurrent)
    private let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    private var listenSocket: Int32 = -1
    private var stopped = false

    init?(
        remoteURL: URL,
        floor: Int = StreamQuality.hdWidth,
        subtitles: [SubtitleTrack] = [],
        duration: Double? = nil,
        session: URLSession = .shared,
        diagnostics: PlaybackDiagnostics? = nil
    ) {
        self.remoteURL = remoteURL
        self.floor = floor
        self.subtitles = subtitles
        self.duration = duration
        self.session = session
        self.diagnostics = diagnostics
        self.cache.totalCostLimit = 90 << 20

        let socketFD = socket(AF_INET, SOCK_STREAM, 0)
        guard socketFD >= 0 else { return nil }
        var reuse: Int32 = 1
        setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(socketFD, $0, length) }
        }
        guard bound == 0, listen(socketFD, 16) == 0 else {
            close(socketFD)
            return nil
        }

        var actual = sockaddr_in()
        var actualLength = length
        let named = withUnsafeMutablePointer(to: &actual) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(socketFD, $0, &actualLength) }
        }
        guard named == 0 else {
            close(socketFD)
            return nil
        }
        self.listenSocket = socketFD
        self.port = UInt16(bigEndian: actual.sin_port)
        queue.async { [weak self] in self?.acceptLoop() }
    }

    deinit {
        stop()
    }

    /// Мастер-плейлист для `AVURLAsset`: дальше плеер сам попросит варианты и
    /// сегменты, а мы перепишем адреса на себя.
    var masterURL: URL? {
        URL(string: "http://127.0.0.1:\(port)/m")
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        if listenSocket >= 0 {
            close(listenSocket)
            listenSocket = -1
        }
    }

    // MARK: - Приём соединений

    private func acceptLoop() {
        while !stopped {
            let client = accept(listenSocket, nil, nil)
            guard client >= 0 else {
                if stopped { return }
                continue
            }
            // По потоку на соединение, а не в `DispatchQueue.concurrentPerform`:
            // `fetch` блокирует поток семафором, а у пула GCD есть предел
            // потоков. Когда плеер на перемотке открывает много соединений,
            // пул выдыхается, и новые запросы ждут освободившийся поток вечно —
            // картинка встаёт и сама уже не оживает.
            let worker = Thread { [weak self] in self?.serve(client) }
            worker.name = "kinotv.local-stream"
            worker.start()
        }
    }

    private func serve(_ client: Int32) {
        defer { close(client) }
        // До первого `send`: плеер закрывает соединение на перемотке и смене
        // варианта, и без опции `send` убивает процесс сигналом SIGPIPE.
        SocketOptions.ignoreSIGPIPE(client)
        var timeout = timeval(tv_sec: 15, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var sendTimeout = timeval(tv_sec: 60, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &sendTimeout, socklen_t(MemoryLayout<timeval>.size))

        guard let head = readHead(client) else {
            Self.log("drop  no head")
            return
        }
        let lines = head.components(separatedBy: "\r\n")
        guard let request = lines.first else { return }
        let parts = request.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else {
            respond(client, status: 405, contentType: "text/plain", body: Data())
            return
        }
        let path = String(parts[1])
        let started = Date()
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let resource = PlaybackDiagnostics.resourceID(path)
        let requestID = UUID().uuidString.prefix(8)
        let trace = "\(requestID) resource=\(resource)"
        note("request \(trace) range=\(headers["range"] != nil)")
        // Субтитры живут только в прокси: плейлист дорожки и сам `.vtt`.
        if let local = localPayload(for: path, trace: trace) {
            respond(client, status: 200, contentType: local.contentType, body: local.body, trace: trace)
            note("200 \(trace) subtitles \(local.body.count)B \(Self.took(started))")
            return
        }
        guard let target = target(path: path) else {
            respond(client, status: 404, contentType: "text/plain", body: Data(), trace: trace)
            note("404 \(trace)")
            return
        }
        guard let payload = fetch(target, trace: trace) else {
            respond(client, status: 502, contentType: "text/plain", body: Data(), trace: trace)
            note("502 \(trace) \(Self.took(started))")
            return
        }
        let body = self.body(payload, target: target)
        // Byte-range режем сами. CDN `Range` игнорирует и отдаёт весь сегмент
        // с `200`, а `AVPlayer` просит куски параллельно: на каждый кусок
        // приезжало по 4–5 МБ целиком, плеер ждал свой диапазон, буфер
        // разъезжался, и картинка вставала на 20–60 с.
        if let header = headers["range"],
           !isPlaylist(payload, target: target),
           let slice = ByteRange(header: header, total: body.count) {
            respond(
                client,
                status: 206,
                contentType: payload.contentType,
                body: body.subdata(in: slice.start..<(slice.end + 1)),
                extra: [
                    "Content-Range": "bytes \(slice.start)-\(slice.end)/\(body.count)",
                    "Accept-Ranges": "bytes",
                ],
                trace: trace
            )
            note("206 \(trace) bytes=\(slice.start)-\(slice.end) \(Self.took(started))")
            return
        }
        respond(
            client,
            status: 200,
            contentType: payload.contentType,
            body: body,
            extra: ["Accept-Ranges": "bytes"],
            trace: trace
        )
        note("200 \(trace) \(body.count)B \(Self.took(started))")
    }

    /// Строка в системный журнал: `tools/deploy.sh` запускает приложение без
    /// консоли, а `devicectl device process launch --console` показывает эти же
    /// строки живьём. Коротко и без адресов целиком — в журнал не должно
    /// попадать ничего, кроме «кто, сколько, за сколько».
    private static func log(_ text: String) {
        NSLog("kinotv-proxy: %@", text)
    }

    private static func took(_ started: Date) -> String {
        "\(Int(Date().timeIntervalSince(started) * 1000))ms"
    }

    private func note(_ event: String) {
        diagnostics?.record(event)
        Self.log(event)
    }

    private func readHead(_ client: Int32) -> String? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while buffer.count < 64 * 1024 {
            let count = recv(client, &chunk, chunk.count, 0)
            guard count > 0 else { return nil }
            buffer.append(contentsOf: chunk[0..<count])
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                return String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
            }
        }
        return nil
    }

    /// `/m` — мастер, `/r/<base64url>` — остальное (вариант, сегмент, звук).
    private func target(path: String) -> URL? {
        if path == "/m" { return remoteURL }
        guard path.hasPrefix("/r/") else { return nil }
        guard let data = Self.decode(String(path.dropFirst(3))),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return URL(string: text)
    }

    private func localURL(_ url: URL) -> String {
        "http://127.0.0.1:\(port)/r/\(Self.encode(Data(url.absoluteString.utf8)))"
    }

    /// `/s/<номер>` — плейлист дорожки субтитров, `/v/<номер>` — сам `.vtt`.
    ///
    /// Плейлист один на дорожку: один сегмент с картой времени. Сам `.vtt` не
    /// переписываем, только добавляем `X-TIMESTAMP-MAP`, и качаем его через
    /// прокси: CDN отвечает на Safari-UA, а AVFoundation ходит со своим.
    private func localPayload(for path: String, trace: String) -> (body: Data, contentType: String)? {
        // Расширения обязательны: HLS знает сегмент субтитров по `.vtt`,
        // а AVPlayer без него может не принять дорожку.
        if let index = localIndex(in: path, prefix: "/s/", suffix: ".m3u8"),
           subtitles.indices.contains(index) {
            let address = "http://127.0.0.1:\(port)/v/\(index).vtt"
            let playlist = HLSSubtitles.playlist(duration: duration, address: address)
            return (Data(playlist.utf8), "application/vnd.apple.mpegurl")
        }
        if let index = localIndex(in: path, prefix: "/v/", suffix: ".vtt"),
           subtitles.indices.contains(index) {
            guard let payload = fetch(subtitles[index].url, trace: trace) else { return nil }
            let text = HLSSubtitles.timestamped(String(decoding: payload.data, as: UTF8.self))
            return (Data(text.utf8), "text/vtt")
        }
        return nil
    }

    private func localIndex(in path: String, prefix: String, suffix: String) -> Int? {
        guard path.hasPrefix(prefix), path.hasSuffix(suffix) else { return nil }
        return Int(path.dropFirst(prefix.count).dropLast(suffix.count))
    }

    /// Плейлист переписываем (адреса — на себя, у мастера — верхний вариант),
    /// сегмент отдаём как есть.
    private func body(_ payload: Payload, target: URL) -> Data {
        guard isPlaylist(payload, target: target) else { return payload.data }
        let text = String(decoding: payload.data, as: UTF8.self)
        let rewritten = StreamQuality.rewritten(
            text,
            base: payload.finalURL,
            minWidth: target == remoteURL ? floor : nil
        ) { [weak self] url in
            self?.localURL(url) ?? url.absoluteString
        }
        guard target == remoteURL, !subtitles.isEmpty else {
            return Data(rewritten.utf8)
        }
        let withSubtitles = HLSSubtitles.injecting(rewritten, tracks: subtitles) { index in
            "http://127.0.0.1:\(self.port)/s/\(index).m3u8"
        }
        return Data(withSubtitles.utf8)
    }

    private func isPlaylist(_ payload: Payload, target: URL) -> Bool {
        if payload.contentType.contains("mpegurl") { return true }
        if payload.finalURL.pathExtension.lowercased() == "m3u8" { return true }
        return payload.data.starts(with: Data("#EXTM3U".utf8))
    }

    private func respond(
        _ client: Int32,
        status: Int,
        contentType: String,
        body: Data,
        extra: [String: String] = [:],
        trace: String? = nil
    ) {
        let phrase = status == 200 ? "OK" : status == 206 ? "Partial Content" : "Error"
        var head = "HTTP/1.1 \(status) \(phrase)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        for (name, value) in extra { head += "\(name): \(value)\r\n" }
        head += "Connection: close\r\n\r\n"
        var data = Data(head.utf8)
        data.append(body)
        var sent = 0
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while sent < data.count {
                let count = send(client, base + sent, data.count - sent, 0)
                guard count > 0 else {
                    let code = errno
                    if let trace { note("send failed \(trace) errno=\(code) sent=\(sent)/\(data.count)B") }
                    return
                }
                sent += count
            }
        }
    }

    // MARK: - Сеть

    private struct Payload {
        let data: Data
        let status: Int
        let contentType: String
        let finalURL: URL
    }

    /// Диапазон из заголовка `Range`. Понимаем три вида, которые шлёт
    /// `AVFoundation`: `bytes=0-1023`, `bytes=1024-` и `bytes=-2048` (хвост).
    /// Что не разобрали — `nil`: отдаём ресурс целиком, как раньше.
    private struct ByteRange {
        let start: Int
        let end: Int

        init?(header: String, total: Int) {
            guard total > 0 else { return nil }
            let text = header.trimmingCharacters(in: .whitespaces).lowercased()
            guard text.hasPrefix("bytes="), !text.contains(",") else { return nil }
            let parts = text.dropFirst("bytes=".count)
                .split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let left = String(parts[0])
            let right = String(parts[1])
            if left.isEmpty {
                guard let suffix = Int(right), suffix > 0 else { return nil }
                start = max(total - suffix, 0)
                end = total - 1
            } else {
                guard let from = Int(left), from < total else { return nil }
                start = from
                if right.isEmpty {
                    end = total - 1
                } else if let to = Int(right) {
                    end = min(to, total - 1)
                } else {
                    return nil
                }
            }
            guard end >= start else { return nil }
        }
    }

    /// Синхронный запрос: `serve` и так на своём потоке, а ретраи нужны и
    /// плейлистам (мастер «Крёстного отца» отдаёт 502), и сегментам.
    ///
    /// Один адрес качает только первый запрос, остальные ждут его результат:
    /// повторные загрузки того же сегмента бьют по CDN и забивают память.
    private func fetch(_ url: URL, trace: String) -> Payload? {
        let key = url.absoluteString as NSString
        if let hit = cache.object(forKey: key) {
            note("cache \(trace) via=\(Self.label(url))")
            return Payload(
                data: hit as Data,
                status: 200,
                contentType: Self.contentType(for: url, response: nil),
                finalURL: url
            )
        }
        return singleFlight.run(key as String) { [self] in
            download(url, trace: trace)
        }
    }

    private func download(_ url: URL, trace: String) -> Payload? {
        let via = Self.label(url)
        for attempt in 1...3 {
            let started = Date()
            var request = URLRequest(url: url, timeoutInterval: 60)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("ru,en;q=0.9", forHTTPHeaderField: "Accept-Language")

            var result: Result<Payload, Error>?
            let done = DispatchSemaphore(value: 0)
            upstream.wait()
            session.dataTask(with: request) { data, response, error in
                defer {
                    done.signal()
                    self.upstream.signal()
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if let error {
                    let failure = error as NSError
                    self.note("upstream \(trace) attempt=\(attempt) error=\(failure.domain)/\(failure.code) \(Self.took(started)) via=\(via)")
                    result = .failure(error)
                    return
                }
                guard let data, status == 200 || status == 206 else {
                    self.note("upstream \(trace) attempt=\(attempt) HTTP=\(status) \(Self.took(started)) via=\(via)")
                    result = .failure(URLError(.badServerResponse))
                    return
                }
                result = .success(
                    Payload(
                        data: data,
                        status: status,
                        contentType: Self.contentType(for: url, response: response),
                        finalURL: response?.url ?? url
                    )
                )
            }.resume()
            done.wait()

            if case .success(let payload)? = result {
                note("upstream \(trace) attempt=\(attempt) HTTP=\(payload.status) \(Self.took(started)) via=\(via)")
                if Self.isSegment(payload.contentType) {
                    cache.setObject(
                        payload.data as NSData,
                        forKey: url.absoluteString as NSString,
                        cost: payload.data.count
                    )
                }
                return payload
            }
            // Пауза перед повтором: три запроса подряд без неё только
            // усиливают давление на CDN, который уже рвёт соединение.
            if attempt < 3 { Thread.sleep(forTimeInterval: attempt == 1 ? 0.5 : 1.5) }
        }
        return nil
    }

    /// Хост и имя файла без токена: в журнале видно, что именно не отдалось —
    /// плейлист или сегмент и с какого хоста. Адреса целиком не пишем.
    private static func label(_ url: URL) -> String {
        let name = url.lastPathComponent
        return "\(url.host ?? "-")/\(name.isEmpty ? "-" : name)"
    }

    /// Сегмент, а не плейлист и не субтитр: их и держим в памяти.
    private static func isSegment(_ contentType: String) -> Bool {
        contentType == "video/mp2t" || contentType == "video/iso.segment" || contentType == "audio/mp4"
    }

    private static func contentType(for url: URL, response: URLResponse?) -> String {
        let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
        if header.contains("mpegurl") { return "application/vnd.apple.mpegurl" }
        switch url.pathExtension.lowercased() {
        case "m3u8": return "application/vnd.apple.mpegurl"
        case "ts": return "video/mp2t"
        case "m4s": return "video/iso.segment"
        case "m4a", "aac": return "audio/mp4"
        case "mp4": return "video/mp4"
        default: return header.isEmpty ? "application/octet-stream" : header
        }
    }

    // MARK: - base64url

    private static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func decode(_ text: String) -> Data? {
        var base64 = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        return Data(base64Encoded: base64)
    }
}
