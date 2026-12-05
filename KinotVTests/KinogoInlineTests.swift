import Foundation
import Testing

/// Плеер `datavex` заменил `cinemar` в ноябре 2026: сезоны, серии и мастера
/// HLS лежат прямо в embed-странице. Фикстуры — настоящие ответы сайта,
/// снятые 29.11.2026 (Гангстерленд — сериал, Сердце зверя — фильм).
@Suite("datavex: сезоны и потоки из embed-страницы")
struct KinogoInlineTests {
    private let pageURL = URL(string: "https://kinogo.ec/118792--gangsterlend.html")!
    private let baseURL = URL(string: "https://kinogo.ec")!

    private func serialPlayer() throws -> KinogoInline {
        try #require(KinogoInline.parse(try Fixture.text("serial_embed.html")))
    }

    @Test("Сериал: два сезона по десять серий, звуковые дорожки с человеческими именами")
    func parsesSeasons() throws {
        let player = try serialPlayer()

        #expect(player.isSeries)
        #expect(player.film == nil)
        // Порядок сезонов в плейлисте произвольный — проверяем и сортировку ниже.
        #expect(player.seasons.map(\.season).sorted() == [1, 2])
        #expect(player.seasons.allSatisfy { $0.episodes.count == 10 })
        // Список сериала — объединение по всем сериям: набор у них разный,
        // в одной 11 дорожек, в другой 4.
        #expect(player.audioNames.first == "Red Head Sound")
        #expect(player.audioNames.count == 15)
        #expect(player.episode(season: 1, number: 1)?.audioNames.count == 11)
        #expect(player.episode(season: 2, number: 10)?.audioNames.count == 4)
        // У сериала субтитры лежат внутри серии: у каждой свой набор.
        #expect(player.episode(season: 1, number: 1)?.subtitles.count == 4)
        #expect(player.subtitles.isEmpty)
    }

    @Test("Фильм: мастер HLS вместо сезонов, семь озвучек")
    func parsesFilm() throws {
        let player = try #require(KinogoInline.parse(try Fixture.text("film_embed.html")))

        #expect(!player.isSeries)
        let film = try #require(player.film)
        #expect(film.contains("master.m3u8"))
        #expect(player.audioNames.count == 7)
    }

    @Test("Серия находится по номеру пары сезон-серия, а не по позиции в массиве")
    func episodeLookup() throws {
        let player = try serialPlayer()
        let episode = try #require(player.episode(season: 2, number: 10))

        #expect(episode.hls?.contains("master.m3u8") == true)
        // 2765 секунд в плеере — 46 минут на карточке.
        #expect(episode.duration == 2765)
        #expect(player.episode(season: 2, number: 11) == nil)
    }

    @Test("Расписание страницы даёт сериям названия и даты, которых в плеере нет")
    func mergeWithSchedule() throws {
        let player = try serialPlayer()
        let seasons = KinogoExtractor.seasons(
            from: player,
            schedule: KinogoExtractor.schedule(in: try Fixture.text("serial.html"))
        )

        #expect(seasons.map(\.number) == [1, 2])
        #expect(seasons[0].episodes.count == 10)

        let last = try #require(seasons[1].episodes.last)
        #expect(last.number == 10)
        #expect(last.title == "The Queen Is Dead")
        #expect(last.date == "21 ноя 2026")
        // 2765 секунд в плеере → подпись на карточке.
        #expect(last.duration == "46 мин")

        let first = try #require(seasons[0].episodes.first)
        #expect(first.title == "Stick or Twist")
        // Озвучки едут вместе с серией: у каждой свой набор.
        #expect(first.tracks.count == 11)
        #expect(first.tracks.first?.id == "Red Head Sound")
        #expect(last.tracks.count == 4)
        #expect(last.tracks.first?.id == "HDRezka Studio")
        // Субтитры едут вместе с серией: имена есть, адресов здесь нет.
        #expect(first.subtitles.map(\.title) == ["Укр. повні gen.", "Eng. SDH", "Eng. full", "Рус. полные"])
    }

    @Test("Ячейка расписания: числа разделены неразрывным пробелом")
    func episodeKeyWithNbsp() {
        #expect(KinogoExtractor.episodeKey(in: "2\u{00A0}сезон 10\u{00A0}серия") == "2:10")
        #expect(KinogoExtractor.episodeKey(in: "1 сезон 1 серия") == "1:1")
        #expect(KinogoExtractor.episodeKey(in: "ничего") == nil)
    }

    @Test("Порядок сезонов в плейлисте произвольный — на выходе по возрастанию")
    func sortsSeasons() throws {
        let player = KinogoInline(
            film: nil,
            seasons: [
                KinogoSeason(season: 5, episodes: [KinogoEpisode(episode: "2", id: 2, hls: nil, duration: nil),
                                                   KinogoEpisode(episode: "1", id: 1, hls: nil, duration: nil)]),
                KinogoSeason(season: 1, episodes: [KinogoEpisode(episode: "1", id: 3, hls: nil, duration: nil)]),
            ],
            audioNames: []
        )

        let seasons = KinogoExtractor.seasons(from: player, schedule: [:])

        #expect(seasons.map(\.number) == [1, 5])
        #expect(seasons[1].episodes.map(\.number) == [1, 2])
        // Названий в плейлисте нет — карточка покажет только номер серии.
        #expect(seasons[1].episodes.first?.title == nil)
    }

    @Test("Длительность: секунды плеера → подпись карточки")
    func durationLabels() {
        #expect(KinogoExtractor.humanDuration(seconds: 2934) == "49 мин")
        #expect(KinogoExtractor.humanDuration(seconds: 5400) == "1 ч 30 мин")
        #expect(KinogoExtractor.humanDuration(seconds: 7200) == "2 ч")
        #expect(KinogoExtractor.humanDuration(seconds: nil) == nil)
        #expect(KinogoExtractor.humanDuration(seconds: 0) == nil)
    }
}

/// Цепочка целиком на новом плеере: страница → embed, без POST и без обфускации.
@Suite("resolve(): datavex без сети")
struct InlineChainTests {
    private let pageURL = URL(string: "https://kinogo.ec/118792--gangsterlend.html")!
    private let baseURL = URL(string: "https://kinogo.ec")!

    private func stub() throws -> StubHTTP {
        try StubHTTP()
            .on("https://kinogo.ec/118792--gangsterlend.html", fixture: "serial.html")
            .on("https://api.datavex.ws/embed/movie/81816", fixture: "serial_embed.html")
    }

    @Test("Сезоны: два запроса — страница и embed, никакого POST")
    func seasonsChain() async throws {
        let stub = try stub()
        let seasons = try await KinogoExtractor(config: .kinogo(), client: stub)
            .seasons(pageURL: pageURL, baseURL: baseURL)

        #expect(seasons.map(\.number) == [1, 2])
        #expect(seasons[1].episodes.count == 10)
        #expect(seasons[1].episodes.last?.title == "The Queen Is Dead")
        #expect(stub.requests.count == 2)
        #expect(stub.requests.allSatisfy { $0.httpMethod == "GET" })
        // Страницу просим с Referer сайта, embed — с Referer страницы.
        #expect(stub.requests[0].value(forHTTPHeaderField: "Referer") == "https://kinogo.ec")
        #expect(
            stub.requests[1].value(forHTTPHeaderField: "Referer")
                == "https://kinogo.ec/118792--gangsterlend.html"
        )
    }

    @Test("Субтитры сериала — объединение по сериям, по одному имени каждого")
    func subtitleUnion() async throws {
        let subtitles = try await KinogoExtractor(config: .kinogo(), client: try stub())
            .subtitles(pageURL: pageURL, baseURL: baseURL)

        #expect(subtitles.count == 7)
        #expect(subtitles.first?.id == "Укр. повні gen.")
        #expect(Set(subtitles.map(\.id)).count == subtitles.count)
    }

    @Test("Серия запускается своей ссылкой, озвучка — по названию внутри серии")
    func episodeStream() async throws {
        let stub = try stub()
        let extractor = KinogoExtractor(config: .kinogo(), client: stub)
        let player = try #require(KinogoInline.parse(try Fixture.text("serial_embed.html")))
        let expected = try #require(player.episode(season: 1, number: 3)?.hls)

        let stream = try await extractor.resolve(
            pageURL: pageURL,
            baseURL: baseURL,
            trackID: "LostFilm",
            episodeID: "1:3"
        )

        #expect(stream.url.absoluteString == expected)
        // В списке 1 сезона LostFilm четвёртый, а в 2 сезоне — третий: номер
        // считается по именам той серии, что играет.
        #expect(stream.audio == 4)
        #expect(stream.audioCount == 11)
        #expect(stream.audioOption(optionsCount: 11) == 4)
        #expect(stream.headers["Referer"] == "https://api.datavex.ws/")
        // Субтитры этой серии — со свежими адресами `.vtt`, а не только имена.
        #expect(stream.subtitles.count == 4)
        #expect(stream.subtitles.first?.name == "Укр. повні gen.")
        #expect(stream.subtitles.allSatisfy { $0.url.pathExtension == "vtt" })
        #expect(stream.duration == 2833)
        // Шторка показывает cinemar или datavex — по хосту ответившего плеера.
        #expect(stream.player == "datavex")
    }

    @Test("Одна озвучка, разные серии — разные номера в мастере")
    func audioIndexFollowsEpisode() async throws {
        let extractor = KinogoExtractor(config: .kinogo(), client: try stub())

        // «LostFilm» — четвёртый в 1 сезоне и третий во 2-м.
        let first = try await extractor.resolve(
            pageURL: pageURL, baseURL: baseURL, trackID: "LostFilm", episodeID: "1:3"
        )
        let second = try await extractor.resolve(
            pageURL: pageURL, baseURL: baseURL, trackID: "LostFilm", episodeID: "2:1"
        )

        #expect(first.audio == 4)
        #expect(second.audio == 3)
        #expect(first.audioCount == 11)
        #expect(second.audioCount == 8)
    }

    @Test("Озвучки нет в этой серии — дорожка по умолчанию, а не чужая")
    func missingAudioFallsBack() async throws {
        let extractor = KinogoExtractor(config: .kinogo(), client: try stub())

        // «Кубик в кубе» есть только во 2 сезоне, «Кубик в кубе (18+)» — только в 1-м.
        let stream = try await extractor.resolve(
            pageURL: pageURL, baseURL: baseURL, trackID: "ViruseProject", episodeID: "1:3"
        )

        #expect(stream.audio == nil)
        // Счёт дорожек всё равно уходит: плеер сверит его со своим списком.
        #expect(stream.audioCount == 11)
    }

    @Test("Без выбора озвучки номер не выдумывается: играет дорожка по умолчанию")
    func defaultAudio() async throws {
        let stream = try await KinogoExtractor(config: .kinogo(), client: try stub())
            .resolve(pageURL: pageURL, baseURL: baseURL, episodeID: "2:1")

        #expect(stream.audio == nil)
        // Без серии сериал играет с первой серии первого сезона, а не падает.
        let first = try await KinogoExtractor(config: .kinogo(), client: try stub())
            .resolve(pageURL: pageURL, baseURL: baseURL)
        #expect(first.url.absoluteString.contains("master.m3u8"))
    }

    @Test("Фильм на новом плеере: ссылка берётся из source, сезонов нет")
    func filmChain() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/127609-serdce-zverja.html", fixture: "film_page.html")
            .on("https://api.datavex.ws/embed/movie/91271", fixture: "film_embed.html")
        let extractor = KinogoExtractor(config: .kinogo(), client: stub)
        let filmPage = URL(string: "https://kinogo.ec/127609-serdce-zverja.html")!

        #expect(try await extractor.seasons(pageURL: filmPage, baseURL: baseURL).isEmpty)
        let stream = try await extractor.resolve(pageURL: filmPage, baseURL: baseURL)
        #expect(stream.url.absoluteString.contains("master.m3u8"))
        // У этого фильма субтитров нет: меню не должно появляться пустым.
        #expect(stream.subtitles.isEmpty)
    }

    @Test("Фильм: id озвучки — её название, номер считается по его списку")
    func filmTrackByName() async throws {
        let stub = try StubHTTP()
            .on("https://kinogo.ec/127609-serdce-zverja.html", fixture: "film_page.html")
            .on("https://api.datavex.ws/embed/movie/91271", fixture: "film_embed.html")
        let extractor = KinogoExtractor(config: .kinogo(), client: stub)
        let filmPage = URL(string: "https://kinogo.ec/127609-serdce-zverja.html")!

        let tracks = try await extractor.tracks(pageURL: filmPage, baseURL: baseURL)
        #expect(tracks.count == 7)
        #expect(tracks[2].id == "HDRezka Studio")
        #expect(tracks[2].title == "HDRezka Studio")

        let stream = try await extractor.resolve(
            pageURL: filmPage, baseURL: baseURL, trackID: "WinMedia"
        )
        #expect(stream.audio == 4)
        #expect(stream.audioCount == 7)
    }

    @Test("Неизвестная серия — episodeNotFound, а не первая попавшаяся")
    func unknownEpisode() async throws {
        await #expect(throws: KinogoError.self) {
            try await KinogoExtractor(config: .kinogo(), client: try stub())
                .resolve(pageURL: pageURL, baseURL: baseURL, episodeID: "9:9")
        }
    }
}
