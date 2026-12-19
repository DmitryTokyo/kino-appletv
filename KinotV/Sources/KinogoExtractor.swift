import Foundation

/// Экстрактор Kinogo: страница фильма → iframe плеера → плейлист → m3u8.
///
/// Цепочка (проверено на живом сайте 2026-11-29). Плееров два, и страница сама
/// говорит, какой у неё, — перебираем кандидатов из разметки, пока один не ответит:
///
/// `datavex` (нынешний): `GET https://<player>/embed/movie/<id>` отдаёт вызов
/// `makePlayer({… playlist:{seasons:[…]}})` — сезоны, серии, звуковые дорожки
/// и мастер-плейлист HLS каждой серии прямо в странице. Ни токена, ни POST.
///
/// `cinemar` (прежний): `data-src` ведёт на `https://<player>/embed/<vid>/+<токен>`
/// (токен обязателен и одноразовый). Embed отдаёт `Cinemar({… "file":"#2…"})`:
/// `file` — base64, разрезанный разделителем и завёрнутый в куски с ротацией
/// и цифрой-указателем в конце. После декода — JSON-плейлист озвучек, у каждой
/// свой `data`, сам поток в нём не лежит: `POST /api/playlist/load` с телом
/// `"<data>"` возвращает мастер-плейлист, живущий около часа.
///
/// Домены сайта и плеера приходят из `config/sources.json`, разметка — из
/// `KinogoRecipe`. Точки поломки перечислены в `docs/kinogo.md`.
struct KinogoExtractor {
    let config: SourceConfig

    /// Сеть. В тестах подменяется заглушкой с записанными ответами.
    var client: any HTTPClient = HTTP()

    // MARK: - Шаг 1. Поиск и новинки

    func search(_ query: String, baseURL: URL) async throws -> [Movie] {
        guard let url = config.searchURL(base: baseURL, query: query) else {
            throw KinogoError.malformedURL
        }
        let html = try await client.string(url)
        return Self.parseListing(html, base: baseURL, name: config.name)
    }

    /// Страница новинок: та же разметка карточки, что в выдаче поиска, —
    /// поэтому разбор общий, различаются только адрес и номер страницы.
    func novelties(page: Int, baseURL: URL) async throws -> [Movie] {
        guard let section = config.noveltiesSection else {
            throw KinogoError.listingNotConfigured
        }
        return try await listing(section, page: page, filter: nil, baseURL: baseURL).movies
    }

    /// Список подборок: обложки, названия и счётчики плашек. Адреса подборок
    /// приходят ссылками с этих плашек — по ним лента и листается.
    func collections(baseURL: URL) async throws -> [CatalogCollection] {
        guard let url = config.collectionsURL(base: baseURL) else {
            throw KinogoError.listingNotConfigured
        }
        let html = try await client.string(url)
        return Self.parseCollections(html, base: baseURL)
    }

    /// Страница раздела каталога: карточки, каталог фильтров и общее число под
    /// фильтром. Фильтр уходит cookie `xsort` — сайт отдаёт уже отфильтрованную
    /// страницу, отдельного API у фильтров нет.
    func listing(
        _ section: CatalogSection,
        page: Int,
        filter: ListingFilter?,
        baseURL: URL
    ) async throws -> ListingPage {
        guard let url = section.url(base: baseURL, page: page) else {
            throw KinogoError.listingNotConfigured
        }
        let client = filter?.cookie().map { self.client.with(headers: ["Cookie": $0]) } ?? self.client
        let html = try await client.string(url)
        return ListingPage(
            movies: Self.parseListing(html, base: baseURL, name: config.name),
            catalog: FilterCatalog.parse(html),
            total: Self.parseTotal(html)
        )
    }

    /// Общее число карточек под фильтром; `nil` — страница без счётчика.
    static func parseTotal(_ html: String) -> Int? {
        HTTP.firstMatch(in: html, pattern: KinogoRecipe.listingTotal, group: 1).flatMap(Int.init)
    }

    /// Карточки выдачи: блоки `<div id="…" class="shortstory">`. Так выглядят
    /// и результаты поиска, и страницы категорий (новинки).
    static func parseListing(_ html: String, base: URL, name: String = "Kinogo") -> [Movie] {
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

    /// Плашки подборок: `<li class="js-collection">` с обложкой, счётчиком и
    /// названием. Описание подборки здесь не нужно — оно на странице самой
    /// подборки, а плашке хватает пути, подписи, картинки и числа.
    static func parseCollections(_ html: String, base: URL) -> [CatalogCollection] {
        var seen = Set<String>()
        var collections: [CatalogCollection] = []

        for block in html.components(separatedBy: KinogoRecipe.collectionBlock) {
            guard let href = HTTP.firstMatch(in: block, pattern: KinogoRecipe.collectionLink, group: 1),
                  let rawTitle = HTTP.firstMatch(in: block, pattern: KinogoRecipe.collectionTitle, group: 1),
                  let url = URL(string: href, relativeTo: base)?.absoluteURL,
                  url.host == base.host,
                  !url.path.isEmpty,
                  seen.insert(url.path).inserted else { continue }

            let title = Self.decodeHTMLEntities(rawTitle).trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { continue }

            let cover = HTTP.firstMatch(in: block, pattern: KinogoRecipe.collectionCover, group: 1)
            // `URL.path` теряет последний слэш: `…/Marvel` вместо `…/Marvel/`.
            // Сайт живёт по адресу со слэшем, и страницы подборки к нему
            // приписываются, поэтому возвращаем его.
            let path = url.path.hasSuffix("/") ? url.path : url.path + "/"
            collections.append(CatalogCollection(
                path: path,
                title: title,
                count: HTTP.firstMatch(in: block, pattern: KinogoRecipe.collectionCount, group: 1)
                    .flatMap(Int.init),
                coverURL: cover.flatMap { URL(string: $0, relativeTo: base)?.absoluteURL }
            ))
        }
        return collections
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
    /// `<li data-provider="N" data-src="…">`.
    ///
    /// Возвращаем все кандидаты по порядку, известные хосты первыми: семейство
    /// плеера у страниц разное (`cinemar.cc`, `api.datavex.ws`), и живой
    /// оказывается не всегда первый. Относительные пути — постеры, их отсекаем.
    static func playerIframes(
        in html: String,
        playerHosts: [String],
        preferring preferred: String? = nil,
        avoiding player: String? = nil
    ) -> [URL] {
        let urls = matches(in: html, pattern: KinogoRecipe.lazySource)
            .compactMap(URL.init(string:))
            .filter { url in
                guard let scheme = url.scheme, let host = url.host else { return false }
                return scheme.hasPrefix("http") && !host.contains(KinogoRecipe.trailerHost)
            }
        let known = urls.filter { url in
            guard let host = url.host else { return false }
            return playerHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
        }
        var seen = Set<String>()
        let ordered = (known + urls).filter { seen.insert($0.absoluteString).inserted }
        guard preferred != nil || player != nil else { return ordered }
        // Выбранный человеком плеер идёт первым, играющий сейчас — последним:
        // переключение в плеере ищет именно другой.
        let first = preferred.map { name in ordered.filter { playerName(for: $0) == name } } ?? []
        let last = player.map { name in ordered.filter { playerName(for: $0) == name } } ?? []
        let middle = ordered.filter { url in
            let name = playerName(for: url)
            return name != preferred && name != player
        }
        return first + middle + last
    }

    /// Первый кандидат. Одна страница — один плеер хватает диагностике.
    static func playerIframe(in html: String, playerHosts: [String]) -> URL? {
        playerIframes(in: html, playerHosts: playerHosts).first
    }

    /// Один хост: короткая форма для тестов и для вызова без конфига.
    static func playerIframe(in html: String, playerHost: String) -> URL? {
        playerIframe(in: html, playerHosts: [playerHost])
    }

    // MARK: - Шаг 3. Плейлист из embed-страницы

    /// Что даёт embed-страница и какого она семейства.
    ///
    /// Плееров сейчас два, и они несовместимы: `cinemar` прячет озвучки в
    /// обфусцированном поле `file` и отдаёт ссылку отдельным POST, `datavex`
    /// кладёт сезоны и потоки прямо в страницу. Страница сама говорит, какой
    /// из них у неё, — разбираем по очереди, пока один не ответит.
    enum Playlist {
        /// Старый плеер: плоский список озвучек (у сериала — сезон → серия → озвучки).
        case legacy(playerURL: URL, tracks: [KinogoTrack])
        /// Новый плеер: сезоны, серии и их мастера HLS уже здесь.
        case inline(playerURL: URL, player: KinogoInline)

        var playerURL: URL {
            switch self {
            case let .legacy(url, _): url
            case let .inline(url, _): url
            }
        }

        /// Имя плеера для шторки и диагностики — по хосту ответившего кандидата,
        /// а не по семейству разбора: см. `playerName(for:)`.
        var player: String { KinogoExtractor.playerName(for: playerURL) }
    }

    /// `cinemar.cc` → «cinemar», `api.datavex.ws` → «datavex»: хост ответившего
    /// кандидата без служебных поддоменов. Одна точка правды: имя показывают и
    /// шторка плеера (`ResolvedStream.player`), и диагностика.
    static func playerName(for url: URL) -> String {
        playerName(forHost: url.host ?? "")
    }

    /// `cinemar.cc` → «cinemar», `api.datavex.ws` → «datavex».
    static func playerName(forHost host: String) -> String {
        let labels = host.split(separator: ".")
        let name = labels.first { !["www", "api"].contains($0) }
        return name.map(String.init) ?? "плеер"
    }

    func playlist(
        pageURL: URL,
        baseURL: URL,
        preferring preferred: String? = nil,
        avoiding player: String? = nil
    ) async throws -> Playlist {
        let pageHTML = try await resolvePageHTML(pageURL: pageURL, baseURL: baseURL)
        return try await playlist(in: pageHTML, pageURL: pageURL, preferring: preferred, avoiding: player)
    }

    /// Разбор embed-страниц по уже скачанной страницы фильма: `seasons()` не
    /// ходит за ней дважды.
    func playlist(
        in pageHTML: String,
        pageURL: URL,
        preferring preferred: String? = nil,
        avoiding player: String? = nil
    ) async throws -> Playlist {
        let candidates = Self.playerIframes(
            in: pageHTML,
            playerHosts: config.playerHosts,
            preferring: preferred,
            avoiding: player
        )
        guard !candidates.isEmpty else { throw KinogoError.playerIframeNotFound }

        let embedHTTP = client.with(headers: ["Referer": pageURL.absoluteString])
        for playerURL in candidates {
            // Мёртвый провайдер отвечает 404 — это повод взять следующий, а не упасть.
            guard let embedHTML = try? await embedHTTP.string(playerURL) else { continue }
            if let player = KinogoInline.parse(embedHTML) {
                return .inline(playerURL: playerURL, player: player)
            }
            if let blob = Self.playlistBlob(in: embedHTML),
               let tracks = try? Self.decodePlaylist(blob) {
                return .legacy(playerURL: playerURL, tracks: tracks)
            }
        }
        throw KinogoError.playlistNotFound
    }

    /// Озвучки фильма: то, из чего выбирает человек на странице.
    /// Заголовки чистим от разметки — у части озвучек в `title` лежит флаг
    /// страны (`<img src="/flags/us.png" alt=""> English (Original)`).
    func tracks(pageURL: URL, baseURL: URL) async throws -> [Track] {
        Self.tracks(from: try await playlist(pageURL: pageURL, baseURL: baseURL))
    }

    static func tracks(from playlist: Playlist) -> [Track] {
        switch playlist {
        case let .legacy(_, tree):
            return voiceTracks(tree)
        case let .inline(_, player):
            return audioTracks(player.audioNames)
        }
    }

    /// Озвучки cinemar: одно имя на весь сериал, а не по одному на каждую
    /// серию. В дереве один и тот же «LostFilm» лежит сорок раз — по листу
    /// на серию, — а человеку нужен один пункт меню. У фильма id остаётся
    /// id плеера: выбор на карточке не меняет уже сохранённые записи.
    static func voiceTracks(_ tree: [KinogoTrack]) -> [Track] {
        let leaves = legacyLeaves(tree)
        let isSeries = leaves.contains { $0.season != nil || $0.episode != nil }
        var seen = Set<String>()
        return leaves.compactMap { leaf in
            let name = plainText(leaf.track.title)
            guard !name.isEmpty else { return nil }
            let id = isSeries ? name : (leaf.track.id ?? name)
            guard seen.insert(id).inserted else { return nil }
            return Track(id: id, title: name)
        }
    }

    /// Дорожки звука нового плеера. id — само название: у каждой серии свой
    /// набор и свой порядок, поэтому номером выбирать нельзя. Плеер получает
    /// номер уже внутри конкретной серии, см. `audioIndex`.
    static func audioTracks(_ names: [String]) -> [Track] {
        names.map { Track(id: $0, title: Self.plainText($0)) }
    }

    /// Субтитры для меню: имена без адресов. У сериала — объединение по
    /// сериям, у фильма — его собственный список.
    func subtitles(pageURL: URL, baseURL: URL) async throws -> [Track] {
        Self.subtitles(from: try await playlist(pageURL: pageURL, baseURL: baseURL))
    }

    static func subtitles(from playlist: Playlist) -> [Track] {
        switch playlist {
        case .legacy:
            // У старого плеера список субтитров приходит вместе с потоком:
            // до `resolve()` имён взять неоткуда.
            return []
        case let .inline(_, player):
            let items = player.isSeries
                ? KinogoInline.subtitles(from: player.seasons)
                : player.subtitles
            return subtitleTracks(items).map { Track(id: $0.name, title: $0.name) }
        }
    }

    /// Субтитры из плейлиста: имя для меню и свежий адрес WebVTT.
    static func subtitleTracks(_ items: [KinogoSubtitle]) -> [SubtitleTrack] {
        var seen = Set<String>()
        return items.compactMap { item in
            guard let url = URL(string: item.url) else { return nil }
            let name = subtitleTitle(item.name)
            guard seen.insert(name).inserted else { return nil }
            return SubtitleTrack(name: name, url: url)
        }
    }

    /// Имя субтитра без номера позиции: у источника одна и та же дорожка в
    /// разных сериях подписана по-разному — «Рус. полные - 1», «Рус. полные - 4».
    /// Номер — место в списке этой серии, а не часть названия: без него выбор
    /// на весь сериал не совпал бы ни с одной другой серией.
    static func subtitleTitle(_ raw: String) -> String {
        plainText(raw)
            .replacingOccurrences(
                of: #"\s*-\s*\d+$"#,
                with: "",
                options: .regularExpression
            )
    }

    /// Субтитры из ответа старого плеера: `[Русский]/static/subtitle/…/rus.vtt`
    /// через запятую. Путь относительный — собираем от хоста плеера.
    static func subtitleTracks(_ field: String?, base: URL) -> [SubtitleTrack] {
        guard let field, !field.isEmpty else { return [] }
        return field.split(separator: ",").compactMap { entry in
            guard entry.hasPrefix("["), let close = entry.firstIndex(of: "]") else { return nil }
            let name = String(entry[entry.index(after: entry.startIndex)..<close])
            let path = String(entry[entry.index(after: close)...])
            guard !name.isEmpty, !path.isEmpty,
                  let url = URL(string: path, relativeTo: base)?.absoluteURL else { return nil }
            return SubtitleTrack(name: subtitleTitle(name), url: url)
        }
    }

    /// Сезоны сериала. Пусто — фильм.
    func seasons(pageURL: URL, baseURL: URL) async throws -> [Season] {
        let pageHTML = try await resolvePageHTML(pageURL: pageURL, baseURL: baseURL)
        return Self.seasons(
            from: try await playlist(in: pageHTML, pageURL: pageURL),
            schedule: Self.schedule(in: pageHTML)
        )
    }

    static func seasons(from playlist: Playlist, schedule: [String: EpisodeMeta]) -> [Season] {
        switch playlist {
        case let .inline(_, player):
            guard player.isSeries else { return [] }
            return seasons(from: player, schedule: schedule)
        case let .legacy(_, tree):
            return seasons(fromLegacy: tree, schedule: schedule)
        }
    }

    /// Сезоны старого плеера: дерево «Сезон → Серия → озвучки». Координаты
    /// листа берём из его `title2` («1 сезон 2 серия»), а если поля нет — из
    /// названий папок, по которым шли.
    static func seasons(fromLegacy tree: [KinogoTrack], schedule: [String: EpisodeMeta]) -> [Season] {
        var grouped: [Int: [Int: [KinogoTrack]]] = [:]
        for leaf in legacyLeaves(tree) {
            guard let season = leaf.season, let episode = leaf.episode else { continue }
            grouped[season, default: [:]][episode, default: []].append(leaf.track)
        }
        return grouped.keys.sorted().map { seasonNumber in
            let episodes = grouped[seasonNumber]!.keys.sorted().map { episodeNumber -> Episode in
                let meta = schedule["\(seasonNumber):\(episodeNumber)"]
                return Episode(
                    id: "\(seasonNumber):\(episodeNumber)",
                    season: seasonNumber,
                    number: episodeNumber,
                    title: meta?.title,
                    date: meta?.date,
                    duration: nil,
                    tracks: voiceTracks(grouped[seasonNumber]![episodeNumber]!)
                )
            }
            return Season(number: seasonNumber, episodes: episodes)
        }
    }

    /// Лист дерева вместе с номером серии. У фильма номеров нет — `nil`.
    struct LegacyLeaf {
        let season: Int?
        let episode: Int?
        let track: KinogoTrack
    }

    static func legacyLeaves(_ tree: [KinogoTrack]) -> [LegacyLeaf] {
        var result: [LegacyLeaf] = []
        // «Сезон 1» в названии папки и «1 сезон» в `title2` — один и тот же
        // номер, поэтому число ищем и до слова, и после.
        func number(_ text: String, _ word: String) -> Int? {
            let lower = text.lowercased()
            let before = Self.matches(in: lower, pattern: "(\\d+)\\s*\(word)").first
            let after = Self.matches(in: lower, pattern: "\(word)\\s*(\\d+)").first
            return Int(before ?? "") ?? Int(after ?? "")
        }
        func walk(_ nodes: [KinogoTrack], season: Int?, episode: Int?) {
            for node in nodes {
                if let folder = node.folder, !folder.isEmpty {
                    let title = replacingNbsp(plainText(node.title))
                    walk(
                        folder,
                        season: season ?? number(title, "сезон"),
                        episode: episode ?? number(title, "серия")
                    )
                } else if node.data != nil {
                    let label = replacingNbsp(plainText(node.title2 ?? ""))
                    result.append(
                        LegacyLeaf(
                            season: number(label, "сезон") ?? season,
                            episode: number(label, "серия") ?? episode,
                            track: node
                        )
                    )
                }
            }
        }
        walk(tree, season: nil, episode: nil)
        return result
    }

    /// Лист, который играет выбранная серия: пара «сезон:серия» и название
    /// озвучки. Нет названия в этой серии — первый лист серии, как и у
    /// datavex: чужая озвучка хуже дорожки по умолчанию.
    static func legacyLeaf(for episodeID: String?, trackID: String?, in tree: [KinogoTrack]) -> KinogoTrack? {
        let wanted = legacyLeaves(for: episodeID, in: tree)
        return (wanted.first { trackMatches($0.track.id, $0.track.title, trackID) }
            ?? wanted.first)?.track
    }

    /// Листья одной серии (или все — у фильма). Отдельно от выбора дорожки:
    /// по ним `resolve` и ищет озвучку, и понимает, нашлась ли она вообще.
    static func legacyLeaves(for episodeID: String?, in tree: [KinogoTrack]) -> [LegacyLeaf] {
        legacyLeaves(tree).filter { leaf in
            guard let episodeID else { return true }
            let parts = episodeID.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 && leaf.season == parts[0] && leaf.episode == parts[1]
        }
    }

    /// Совпадает ли дорожка с выбором человека: сперва точно (id или имя), а
    /// потом по «ключу студии». Ключ нужен, потому что одну и ту же студию
    /// плееры подписывают по-разному: datavex — «TVShows», cinemar — «TVShows
    /// (Проф. многоголосый)». Без него выбор, сохранённый с одного плеера, не
    /// нашёлся бы на другом, и играла бы дорожка по умолчанию.
    static func trackMatches(_ id: String?, _ title: String, _ trackID: String?) -> Bool {
        guard let trackID else { return false }
        if id == trackID { return true }
        let name = plainText(title)
        if name == trackID { return true }
        let key = studioKey(trackID)
        return !key.isEmpty && studioKey(name) == key
    }

    /// «Ключ студии» для сравнения озвучек между плеерами: без скобочных
    /// пометок («(Проф. многоголосый)», «(укр)»), в нижнем регистре и только
    /// буквы и цифры. «HDRezka Studio» и «HDrezka Studio (многоголосый)» дают
    /// один ключ, «Сербин Юрий» и «Ю. Сербин» — разные (порядок слов), такие
    /// остаются на своём плеере.
    static func studioKey(_ name: String) -> String {
        let withoutQualifiers = name.replacingOccurrences(
            of: #"\([^)]*\)"#,
            with: " ",
            options: .regularExpression
        )
        return String(
            plainText(withoutQualifiers)
                .lowercased()
                .unicodeScalars
                .filter { CharacterSet.alphanumerics.contains($0) }
        )
    }

    /// Карточка целиком одним заходом на сайт: страница и embed качаются по
    /// разу и раздаются разборщикам. По отдельности каждая часть ходила за ними
    /// сама — четыре страницы и четыре embed за одно открытие.
    ///
    /// Ошибка любой части не отменяет остальные: карточка без сезонов лучше
    /// пустого экрана, а имя и постер пришли ещё из выдачи.
    func card(pageURL: URL, baseURL: URL) async -> MovieCard {
        var card = MovieCard()
        guard let pageHTML = try? await resolvePageHTML(pageURL: pageURL, baseURL: baseURL) else {
            return card
        }
        // Расписание разбираем один раз: оно и признак сериала, и подписи серий.
        // JSON-LD для признака не годится — у сериала Kinogo там `@type: Movie`.
        let schedule = Self.schedule(in: pageHTML)
        card.isSeries = !schedule.isEmpty
        card.info = try? Self.parseInfo(pageHTML, base: baseURL)
        guard let playlist = try? await playlist(in: pageHTML, pageURL: pageURL) else {
            return card
        }
        card.tracks = Self.tracks(from: playlist)
        card.subtitles = Self.subtitles(from: playlist)
        card.seasons = Self.seasons(from: playlist, schedule: schedule)
        return card
    }

    /// `trackID` — id озвучки из `tracks()`: название дорожки, а не номер.
    /// `nil` или название, которого у этой серии нет, — играет дорожка по
    /// умолчанию: у каждой серии свой набор, и номер одной серии в другой
    /// означал бы другую озвучку.
    /// `episodeID` — id серии из `seasons()` в виде «сезон:серия».
    /// `requireTrack` — если у ответившего плеера нужной озвучки нет, перейти
    /// на другой, а не играть дорожку по умолчанию. Так явный выбор студии
    /// честно отдаёт cinemar, даже когда список имён datavex перепутан; если
    /// и там её нет, второй заход уже без требования играет что есть.
    func resolve(
        pageURL: URL,
        baseURL: URL,
        trackID: String? = nil,
        episodeID: String? = nil,
        preferring preferred: String? = nil,
        avoiding avoidingPlayer: String? = nil,
        requireTrack: Bool = false
    ) async throws -> ResolvedStream {
        let playlist = try await playlist(
            pageURL: pageURL,
            baseURL: baseURL,
            preferring: preferred,
            avoiding: avoidingPlayer
        )

        // Нужной озвучки у этого плеера нет, а просили честно её — уходим на
        // другой плеер (его же и запрашивали избегать нельзя: иначе цикл).
        func fallback() async throws -> ResolvedStream {
            try await resolve(
                pageURL: pageURL,
                baseURL: baseURL,
                trackID: trackID,
                episodeID: episodeID,
                preferring: nil,
                avoiding: playlist.player,
                requireTrack: false
            )
        }
        let canFallback = requireTrack && trackID != nil && avoidingPlayer != playlist.player

        switch playlist {
        case let .legacy(playerURL, tree):
            let wanted = Self.legacyLeaves(for: episodeID, in: tree)
            let strict = wanted.first { Self.trackMatches($0.track.id, $0.track.title, trackID) }
            if canFallback, strict == nil { return try await fallback() }
            guard let picked = (strict ?? wanted.first)?.track
            else { throw KinogoError.playlistEmpty }
            let stream = try await loadStream(picked, playerURL: playerURL)
            guard let streamURL = URL(string: stream.file) else { throw KinogoError.malformedURL }
            let origin = URL(string: "https://\(playerURL.host ?? config.playerHosts.first ?? "")")
            return ResolvedStream(
                url: streamURL,
                headers: Self.headers(for: playerURL, config: config),
                subtitles: Self.subtitleTracks(stream.subtitle, base: origin ?? playerURL),
                duration: stream.duration,
                player: playlist.player
            )

        case let .inline(playerURL, player):
            let file: String
            // Дорожки берём той серии, которую играем: у фильма — его мастера.
            let names: [String]
            let subtitles: [KinogoSubtitle]
            var duration: Double?
            if let episodeID {
                guard let episode = Self.episode(for: episodeID, in: player),
                      let hls = episode.hls else { throw KinogoError.episodeNotFound }
                file = hls
                names = episode.audioNames
                subtitles = episode.subtitles
                duration = episode.duration
            } else if let film = player.film {
                file = film
                names = player.audioNames
                subtitles = player.subtitles
            } else if let first = Self.firstEpisode(of: player), let hls = first.hls {
                file = hls
                names = first.audioNames
                subtitles = first.subtitles
                duration = first.duration
            } else {
                throw KinogoError.playlistEmpty
            }
            let index = Self.audioIndex(trackID, names: names)
            if canFallback, index == nil { return try await fallback() }
            guard let streamURL = URL(string: file) else { throw KinogoError.malformedURL }
            return ResolvedStream(
                url: streamURL,
                headers: Self.headers(for: playerURL, config: config),
                audio: index,
                audioCount: names.count,
                subtitles: Self.subtitleTracks(subtitles),
                duration: duration,
                player: playlist.player
            )
        }
    }

    /// CDN отдаёт поток и без Referer, но с ним ведёт себя стабильнее.
    static func headers(for playerURL: URL, config: SourceConfig) -> [String: String] {
        let host = playerURL.host ?? config.playerHosts.first ?? ""
        return ["Referer": "https://\(host)/", "User-Agent": HTTP.defaultUserAgent]
    }

    /// Номер дорожки в мастере HLS серии. `trackID` — название озвучки: набор
    /// у серий разный, поэтому ищем имя, а не разбираем число. Названия нет
    /// (серия его не предлагает, список устарел) — `nil`: играет дорожка по
    /// умолчанию, а не чужая озвучка. Если точного имени нет, пробуем по ключу
    /// студии: выбор мог быть сохранён с другого плеера, где подпись иная.
    static func audioIndex(_ trackID: String?, names: [String]) -> Int? {
        guard let trackID else { return nil }
        if let index = names.firstIndex(of: trackID) { return index }
        let key = studioKey(trackID)
        guard !key.isEmpty else { return nil }
        return names.firstIndex { studioKey($0) == key }
    }

    static func episode(for id: String, in player: KinogoInline) -> KinogoEpisode? {
        let parts = id.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return player.episode(season: parts[0], number: parts[1])
    }

    static func firstEpisode(of player: KinogoInline) -> KinogoEpisode? {
        player.seasons.sorted { $0.season < $1.season }.first?.episodes.first
    }

    // MARK: - Сезоны

    /// Что страница говорит о серии: в плеере названия серии нет.
    struct EpisodeMeta {
        let title: String?
        let date: String?
    }

    /// Плейлист — источник правды о том, что вообще играется. У «Во все
    /// тяжкие» в 5 сезоне плеер отдаёт 17 серий, а расписание 16 (финал
    /// склеен), поэтому список серий берём из плеера, а подписи — со страницы.
    static func seasons(
        from player: KinogoInline,
        schedule: [String: EpisodeMeta]
    ) -> [Season] {
        player.seasons
            .sorted { $0.season < $1.season }
            .map { season in
                let episodes = season.episodes
                    .sorted { (Int($0.episode) ?? 0) < (Int($1.episode) ?? 0) }
                    .map { episode -> Episode in
                        let number = Int(episode.episode) ?? 0
                        let meta = schedule["\(season.season):\(number)"]
                        return Episode(
                            id: "\(season.season):\(number)",
                            season: season.season,
                            number: number,
                            title: meta?.title,
                            date: meta?.date,
                            duration: humanDuration(seconds: episode.duration),
                            tracks: audioTracks(episode.audioNames),
                            subtitles: subtitleTracks(episode.subtitles)
                                .map { Track(id: $0.name, title: $0.name) }
                        )
                    }
                return Season(number: season.season, episodes: episodes)
            }
    }

    /// Расписание со страницы сериала: `div.js-series-season` → строки таблицы
    /// «2 сезон 10 серия | The Queen Is Dead | 21 ноя 2026». Порядок строк —
    /// от новых к старым, поэтому ключом служит пара чисел, а не позиция.
    static func schedule(in html: String) -> [String: EpisodeMeta] {
        var result: [String: EpisodeMeta] = [:]
        for block in html.components(separatedBy: KinogoRecipe.seasonBlock) {
            let cells = rows(in: block)
            for row in cells where row.count >= 3 {
                guard let key = episodeKey(in: row[0]) else { continue }
                result[key] = EpisodeMeta(
                    title: nonEmpty(decodeHTMLEntities(row[1])),
                    date: nonEmpty(replacingNbsp(row[2]))
                )
            }
        }
        return result
    }

    /// «2 сезон 10 серия» → «2:10». Между числом и словом стоит `&nbsp;`.
    static func episodeKey(in cell: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: KinogoRecipe.seasonNumbers) else { return nil }
        let text = replacingNbsp(cell)
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges >= 3 else { return nil }
        return "\(ns.substring(with: match.range(at: 1))):\(ns.substring(with: match.range(at: 2)))"
    }

    /// Ячейки строк таблицы расписания: серия, название, дата.
    static func rows(in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: KinogoRecipe.seasonRow) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            (1..<match.numberOfRanges).map { ns.substring(with: match.range(at: $0)) }
        }
    }

    static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func replacingNbsp(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// 2934 секунды → «48 мин», 5400 → «1 ч 30 мин».
    static func humanDuration(seconds: Double?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let total = Int((seconds / 60).rounded())
        let hours = total / 60
        let minutes = total % 60
        switch (hours, minutes) {
        case let (h, m) where h > 0 && m > 0: return "\(h) ч \(m) мин"
        case let (h, _) where h > 0: return "\(h) ч"
        case let (_, m) where m > 0: return "\(m) мин"
        default: return nil
        }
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
            // Дерево отдаём как есть: у сериала по нему собираются сезоны и
            // серии, у фильма это плоский список озвучек.
            return try JSONDecoder().decode([KinogoTrack].self, from: json)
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

/// Узел плейлиста. У сериалов вложенность: сезон → серия → озвучки.
struct KinogoTrack: Decodable {
    let id: String?
    let title: String
    /// У листа cinemar: «1 сезон 2 серия». По нему лист находит свою серию,
    /// даже если папки переименуют. `var` — иначе синтезированный декодер
    /// пропускает поле с начальным значением.
    var title2: String? = nil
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
    case episodeNotFound
    case apiFailed(Int)
    case infoNotFound
    /// В конфиге нет адреса новинок — раздел не может сходить на сайт.
    case listingNotConfigured
}

extension KinogoError {
    /// Что сказать человеку вместо имени ошибки: `playlistNotFound` ничего не
    /// объясняет тому, кто просто хочет посмотреть кино. Подробности остаются
    /// в `description` — их читает диагностика, а не экран.
    var userMessage: String {
        switch self {
        case .episodeNotFound:
            return "Эта серия пропала из плейлиста — выбери другую."
        case .playerIframeNotFound, .playlistNotFound, .playlistEmpty:
            return "Фильм сейчас недоступен: сайт не отдаёт поток. Попробуй позже."
        case .malformedURL, .playlistDecodeFailed, .apiFailed, .infoNotFound:
            return "Сайт ответил не так, как мы ждём. Попробуй ещё раз."
        case .listingNotConfigured:
            return "В настройках источника нет адреса раздела."
        }
    }
}
