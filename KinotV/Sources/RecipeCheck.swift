import Foundation

/// Результат одного шага диагностики.
struct RecipeStep: Identifiable {
    enum State {
        case ok
        case failed
        case skipped
    }

    let id: String
    let name: String
    let state: State
    let detail: String
    let millis: Int
}

struct RecipeReport {
    let steps: [RecipeStep]
    /// Мастер-плейлист, если до него дошли — `verify.py` проверяет его в ffprobe.
    let masterURL: URL?

    var failedSteps: [RecipeStep] { steps.filter { $0.state == .failed } }
    var isOk: Bool { failedSteps.isEmpty }
}

/// Проходит цепочку источника по шагам и показывает, что именно сломалось.
///
/// Один и тот же код работает в апке (экран диагностики) и на Mac
/// (`tools/kinogo/probe.swift`), поэтому проверка на приставке и на Mac
/// не расходятся.
struct RecipeCheck {
    let config: SourceConfig
    let baseURL: URL

    /// Порядок шагов: индекс используется и для «не дошло» после падения.
    private static let order: [(id: String, name: String)] = [
        ("search.http", "Поиск: HTTP"),
        ("search.parse", "Поиск: разметка"),
        ("page.http", "Страница: HTTP"),
        ("page.iframe", "Страница: плеер"),
        ("info.parse", "Карточка: описание"),
        ("embed.http", "Плеер: HTTP"),
        ("embed.blob", "Плеер: плейлист"),
        ("playlist.decode", "Плейлист: декод"),
        ("api.load", "API: мастер-плейлист"),
        ("stream.master", "Поток: варианты"),
    ]

    func run(query: String) async -> RecipeReport {
        var builder = Builder(order: Self.order)
        let http = HTTP()
        let extractor = KinogoExtractor(config: config)

        // 0. Поиск: HTTP
        var started = Date()
        guard let searchURL = config.searchURL(base: baseURL, query: query) else {
            return builder.failed(0, "шаблон search не собирается в URL", started)
        }
        let searchHTML: String
        do {
            let (data, response) = try await http.data(searchURL)
            guard (200..<300).contains(response.statusCode) else {
                return builder.failed(0, "HTTP \(response.statusCode)", started)
            }
            searchHTML = String(data: data, encoding: .utf8) ?? ""
            builder.ok(0, "HTTP \(response.statusCode), \(data.count) байт", started)
        } catch {
            return builder.failed(0, "запрос не прошёл: \(error)", started)
        }

        // 1. Поиск: разметка
        started = Date()
        let movies = KinogoExtractor.parseSearch(searchHTML, base: baseURL, name: config.name)
        guard let movie = movies.first else {
            return builder.failed(1, "0 карточек: сменился класс блока или ссылка", started)
        }
        builder.ok(1, "\(movies.count) карточек, первая: \(movie.title)", started)

        // 2. Страница: HTTP
        started = Date()
        let pageHTML: String
        do {
            pageHTML = try await extractor.resolvePageHTML(pageURL: movie.pageURL, baseURL: baseURL)
        } catch {
            return builder.failed(2, "\(error)", started)
        }
        builder.ok(2, "\(pageHTML.utf8.count) байт, \(movie.pageURL.path)", started)

        // 3. Страница: плеер
        started = Date()
        guard let playerURL = KinogoExtractor.playerIframe(in: pageHTML, playerHosts: config.playerHosts) else {
            return builder.failed(3, "нет data-src с известным хостом плеера", started)
        }
        builder.ok(3, "\(playerURL.host ?? "?")\(playerURL.path.prefix(40))", started)

        // 4. Карточка: описание — отдельный шаг, чтобы отличать «пропало описание»
        // от «не грузится фильм».
        started = Date()
        do {
            let info = try KinogoExtractor.parseInfo(pageHTML, base: baseURL)
            let description = info.description ?? ""
            guard !description.isEmpty else {
                return builder.failed(4, "карточка разобралась, описание пустое", started)
            }
            builder.ok(4, "жанров \(info.genres.count), актёров \(info.cast.count), описание \(description.count) симв.", started)
        } catch {
            return builder.failed(4, "JSON-LD не разобрался: \(error)", started)
        }

        // 5. Плеер: HTTP
        started = Date()
        let embedHTML: String
        do {
            let embedHTTP = HTTP(headers: ["Referer": movie.pageURL.absoluteString])
            embedHTML = try await embedHTTP.string(playerURL)
        } catch {
            return builder.failed(5, "\(error)", started)
        }
        builder.ok(5, "\(embedHTML.utf8.count) байт", started)

        // 6. Плеер: плейлист
        started = Date()
        guard let blob = HTTP.firstMatch(in: embedHTML, pattern: KinogoRecipe.playerBlob, group: 1) else {
            return builder.failed(6, "нет поля file с маркером \(KinogoRecipe.blobPrefix)", started)
        }
        builder.ok(6, "блоб \(blob.count) симв.", started)

        // 7. Плейлист: декод
        started = Date()
        let tracks: [KinogoTrack]
        do {
            tracks = try KinogoExtractor.decodePlaylist(blob)
        } catch {
            return builder.failed(7, "\(error)", started)
        }
        guard let track = tracks.first else {
            return builder.failed(7, "плейлист пустой", started)
        }
        builder.ok(7, "\(tracks.count) дорожек, первая: \(track.title)", started)

        // 8. API: мастер-плейлист
        started = Date()
        let stream: KinogoStream
        do {
            stream = try await extractor.loadStream(track, playerURL: playerURL)
        } catch {
            return builder.failed(8, "\(error)", started)
        }
        guard let masterURL = URL(string: stream.file) else {
            return builder.failed(8, "file не URL: \(stream.file.prefix(60))", started)
        }
        builder.masterURL = masterURL
        builder.ok(8, "\(masterURL.host ?? "?")\(masterURL.path.prefix(40))", started)

        // 9. Поток: варианты
        started = Date()
        do {
            let masterHTTP = HTTP(headers: ["Referer": "https://\(playerURL.host ?? "")/"])
            let playlist = try await masterHTTP.string(masterURL)
            let variants = playlist.split(separator: "\n").filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return !trimmed.isEmpty && !trimmed.hasPrefix("#")
            }
            guard !variants.isEmpty else {
                return builder.failed(9, "в мастере нет вариантов", started)
            }
            builder.ok(9, "\(variants.count) вариантов", started)
        } catch {
            return builder.failed(9, "мастер не читается: \(error)", started)
        }

        return builder.report
    }

    /// Собирает шаги по порядку и помечает оставшиеся «не дошло» после падения.
    private struct Builder {
        let order: [(id: String, name: String)]
        var steps: [RecipeStep] = []
        var masterURL: URL?

        var report: RecipeReport { RecipeReport(steps: steps, masterURL: masterURL) }

        mutating func ok(_ index: Int, _ detail: String, _ since: Date) {
            add(index, .ok, detail, since)
        }

        mutating func failed(_ index: Int, _ detail: String, _ since: Date) -> RecipeReport {
            add(index, .failed, detail, since)
            let failedName = order[index].name
            for step in order[(index + 1)...] {
                steps.append(RecipeStep(
                    id: step.id,
                    name: step.name,
                    state: .skipped,
                    detail: "не дошло: упал шаг «\(failedName)»",
                    millis: 0
                ))
            }
            return report
        }

        private mutating func add(_ index: Int, _ state: RecipeStep.State, _ detail: String, _ since: Date) {
            let step = order[index]
            steps.append(RecipeStep(
                id: step.id,
                name: step.name,
                state: state,
                detail: detail,
                millis: Int(Date().timeIntervalSince(since) * 1000)
            ))
        }
    }
}
