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

    /// Шагов до разделов каталога: поиск, страница, карточка, плеер, мастер.
    private static let commonSteps = 10

    /// Порядок шагов: индекс используется и для «не дошло» после падения.
    /// Хвост списка — по два шага на каждый раздел из конфига и ещё два на
    /// подборки, поэтому новый раздел не требует правок проверки.
    private var order: [(id: String, name: String)] {
        var steps: [(id: String, name: String)] = [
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
        for section in config.sections {
            steps.append(("\(section.id).http", "\(section.title): HTTP"))
            steps.append(("\(section.id).parse", "\(section.title): разметка"))
        }
        if config.collections != nil {
            steps.append(("collections.http", "Подборки: HTTP"))
            steps.append(("collections.parse", "Подборки: разметка"))
        }
        return steps
    }

    func run(query: String) async -> RecipeReport {
        var builder = Builder(order: order)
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
        let movies = KinogoExtractor.parseListing(searchHTML, base: baseURL, name: config.name)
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
        let players = KinogoExtractor.playerIframes(in: pageHTML, playerHosts: config.playerHosts)
        guard let playerURL = players.first else {
            return builder.failed(3, "нет data-src с известным хостом плеера", started)
        }
        builder.ok(3, "\(playerURL.host ?? "?")\(playerURL.path.prefix(40)), кандидатов \(players.count)", started)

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

        // 5. Плеер: HTTP — перебор кандидатов, живой может быть не первым.
        started = Date()
        let playlist: KinogoExtractor.Playlist
        do {
            playlist = try await extractor.playlist(in: pageHTML, pageURL: movie.pageURL)
        } catch {
            return builder.failed(5, "embed не разобрался: \(error)", started)
        }
        builder.ok(5, "ответил \(playlist.playerURL.host ?? "?")", started)

        // 6. Плеер: плейлист — у семейств плееров он в разном виде.
        started = Date()
        let tracks: [KinogoTrack]
        switch playlist {
        case let .inline(_, inline):
            tracks = []
            let series = inline.seasons.count
            let episodes = inline.seasons.reduce(0) { $0 + $1.episodes.count }
            builder.ok(
                6,
                series > 0
                    ? "\(playlist.player): сезонов \(series), серий \(episodes)"
                    : "\(playlist.player): фильм, дорожек звука \(inline.audioNames.count)",
                started
            )
        case let .legacy(_, tree):
            tracks = KinogoExtractor.flatten(tree)
            let seasons = KinogoExtractor.seasons(from: playlist, schedule: [:])
            let episodes = seasons.reduce(0) { $0 + $1.episodes.count }
            guard let track = KinogoExtractor.legacyLeaves(tree).first?.track else {
                return builder.failed(6, "плейлист пустой", started)
            }
            builder.ok(
                6,
                seasons.isEmpty
                    ? "\(playlist.player): фильм, озвучек \(KinogoExtractor.voiceTracks(tree).count), первая: \(track.title)"
                    : "\(playlist.player): сезонов \(seasons.count), серий \(episodes)",
                started
            )
        }

        // 7. Плейлист: декод
        started = Date()
        switch playlist {
        case .inline:
            builder.skip(7, "плеер \(playlist.player): плейлист лежит в открытом виде", started)
        case .legacy:
            builder.ok(7, "\(tracks.count) листьев в дереве", started)
        }

        // 8. Мастер-плейлист: у datavex он уже в embed, у cinemar — за POST.
        started = Date()
        let masterURL: URL
        do {
            let file = try await master(for: playlist, using: extractor)
            guard let url = URL(string: file) else {
                return builder.failed(8, "ссылка не URL: \(file.prefix(60))", started)
            }
            masterURL = url
        } catch {
            return builder.failed(8, "\(error)", started)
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

        // 10. Разделы каталога: страница категории живёт отдельно от поиска и
        // страницы фильма, поэтому у каждого раздела свой шаг HTTP и свой шаг
        // разметки. Индексы идут от конца общей части, по два на раздел.
        for (offset, section) in config.sections.enumerated() {
            let httpIndex = Self.commonSteps + offset * 2
            let parseIndex = httpIndex + 1

            started = Date()
            guard let sectionURL = section.url(base: baseURL, page: 1) else {
                return builder.failed(httpIndex, "путь раздела не собирается в URL", started)
            }
            let sectionHTML: String
            do {
                let (data, response) = try await http.data(sectionURL)
                guard (200..<300).contains(response.statusCode) else {
                    return builder.failed(httpIndex, "HTTP \(response.statusCode)", started)
                }
                sectionHTML = String(data: data, encoding: .utf8) ?? ""
                builder.ok(httpIndex, "HTTP \(response.statusCode), \(data.count) байт", started)
            } catch {
                return builder.failed(httpIndex, "запрос не прошёл: \(error)", started)
            }

            started = Date()
            let movies = KinogoExtractor.parseListing(sectionHTML, base: baseURL, name: config.name)
            guard let first = movies.first else {
                return builder.failed(
                    parseIndex,
                    "0 карточек: сменился класс блока или путь категории",
                    started
                )
            }
            builder.ok(parseIndex, "\(movies.count) карточек, первая: \(first.title)", started)
        }

        // Подборки: свой список одним запросом. Лента подборки листается как
        // раздел, поэтому её разметка проверяется шагами разделов, а здесь —
        // только плашки: ссылка, название и обложка.
        if config.collections != nil {
            let httpIndex = Self.commonSteps + config.sections.count * 2
            let parseIndex = httpIndex + 1

            started = Date()
            guard let collectionsURL = config.collectionsURL(base: baseURL) else {
                return builder.failed(httpIndex, "путь подборок не собирается в URL", started)
            }
            let collectionsHTML: String
            do {
                let (data, response) = try await http.data(collectionsURL)
                guard (200..<300).contains(response.statusCode) else {
                    return builder.failed(httpIndex, "HTTP \(response.statusCode)", started)
                }
                collectionsHTML = String(data: data, encoding: .utf8) ?? ""
                builder.ok(httpIndex, "HTTP \(response.statusCode), \(data.count) байт", started)
            } catch {
                return builder.failed(httpIndex, "запрос не прошёл: \(error)", started)
            }

            started = Date()
            let collections = KinogoExtractor.parseCollections(collectionsHTML, base: baseURL)
            guard let first = collections.first else {
                return builder.failed(
                    parseIndex,
                    "0 подборок: сменился класс плашки или путь списка",
                    started
                )
            }
            builder.ok(parseIndex, "\(collections.count) подборок, первая: \(first.title)", started)
        }

        return builder.report
    }

    /// Мастер-плейлист, за которым шаг 9 идёт в ffprobe: у сериала на datavex —
    /// первая серия, у cinemar — POST за первой озвучкой.
    private func master(for playlist: KinogoExtractor.Playlist, using extractor: KinogoExtractor) async throws -> String {
        switch playlist {
        case let .inline(_, inline):
            if let film = inline.film { return film }
            guard let hls = KinogoExtractor.firstEpisode(of: inline)?.hls else {
                throw KinogoError.playlistEmpty
            }
            return hls
        case let .legacy(playerURL, tree):
            guard let track = KinogoExtractor.legacyLeaves(tree).first?.track
            else { throw KinogoError.playlistEmpty }
            return try await extractor.loadStream(track, playerURL: playerURL).file
        }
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

        /// Шаг не нужен этому плееру — это не ошибка и не «не дошло».
        mutating func skip(_ index: Int, _ detail: String, _ since: Date) {
            add(index, .skipped, detail, since)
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
