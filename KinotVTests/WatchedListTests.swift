import Foundation
import Testing

/// Отметки «просмотрено»: правила списка и его JSON.
///
/// Сеть и UserDefaults здесь не участвуют — проверяется только чистая логика
/// `WatchedList`, которая одинаково работает в апке и в синхронизации.
@Suite("Список просмотренного")
struct WatchedListTests {
    private let page = URL(string: "https://kinogo.ec/film/123-matrix.html")!
    private let poster = URL(string: "https://kinogo.ec/uploads/minifull/123.jpg")!

    private func movie(id: String = "123", title: String = "Матрица") -> Movie {
        Movie(id: id, sourceName: "Kinogo", title: title, pageURL: page, posterURL: poster)
    }

    private func entry(_ id: String, daysAgo: Int = 0) -> WatchedEntry {
        WatchedEntry(
            id: id,
            title: "Фильм \(id)",
            sourceName: "Kinogo",
            pageURL: page,
            watchedAt: Date(timeIntervalSince1970: 1_800_000_000 - Double(daysAgo) * 86_400)
        )
    }

    @Test("Переключатель ставит и снимает отметку")
    func toggle() {
        var list = WatchedList()
        #expect(!list.contains("123"))

        list.toggle(WatchedEntry(movie: movie()))
        #expect(list.contains("123"))
        #expect(list.count == 1)

        list.toggle(WatchedEntry(movie: movie()))
        #expect(!list.contains("123"))
        #expect(list.isEmpty)
    }

    @Test("Свежая отметка сверху")
    func newestFirst() {
        var list = WatchedList()
        list.add(entry("старый", daysAgo: 30))
        list.add(entry("новый", daysAgo: 0))
        list.add(entry("средний", daysAgo: 7))

        #expect(list.entries.map(\.id) == ["новый", "средний", "старый"])
    }

    @Test("Повторная отметка не дублируется и не двигает дату")
    func noDuplicates() {
        var list = WatchedList()
        let first = entry("123", daysAgo: 10)
        list.add(first)
        list.add(entry("123", daysAgo: 0))

        #expect(list.count == 1)
        #expect(list.entries[0].watchedAt == first.watchedAt)
    }

    @Test("JSON переживает запись и чтение, включая кириллицу и дату")
    func jsonRoundTrip() throws {
        var list = WatchedList()
        // Дата — целыми секундами: ISO 8601 в JSON доли секунды не хранит,
        // и сравнивать список с самим собой иначе нельзя.
        list.add(WatchedEntry(
            movie: movie(title: "Матрица: Перезагрузка"),
            watchedAt: Date(timeIntervalSince1970: 1_800_000_000)
        ))
        list.add(entry("456", daysAgo: 3))

        let data = try #require(list.encoded())
        let restored = try #require(WatchedList.decoded(from: data))

        #expect(restored == list)
        // Дата в ISO 8601, а не в таймстампе: файл читается глазами.
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("watchedAt"))
        #expect(text.contains("Матрица: Перезагрузка"))
    }

    @Test("Битый JSON не роняет список — читаем как пустой")
    func brokenJSON() {
        let data = Data("не json".utf8)
        #expect(WatchedList.decoded(from: data) == nil)
    }

    @Test("Слияние сохраняет отметки с обеих сторон")
    func merge() {
        var local = WatchedList()
        local.add(entry("наш"))
        var remote = WatchedList()
        remote.add(entry("чужой"))

        let merged = WatchedList.merged(local, remote)
        #expect(merged.count == 2)
        #expect(merged.contains("наш"))
        #expect(merged.contains("чужой"))
    }

    @Test("Слияние одинакового id оставляет более раннюю дату")
    func mergeKeepsEarlierDate() {
        var local = WatchedList()
        local.add(entry("123", daysAgo: 1))
        var remote = WatchedList()
        remote.add(entry("123", daysAgo: 5))

        let merged = WatchedList.merged(local, remote)
        #expect(merged.count == 1)
        #expect(merged.entries[0].watchedAt == entry("123", daysAgo: 5).watchedAt)
    }

    @Test("Запись превращается обратно в карточку без потерь")
    func entryToMovie() {
        let original = movie()
        let restored = WatchedEntry(movie: original).movie

        #expect(restored.id == original.id)
        #expect(restored.title == original.title)
        #expect(restored.pageURL == original.pageURL)
        #expect(restored.posterURL == original.posterURL)
        #expect(restored.sourceName == original.sourceName)
    }

    // MARK: - Прогресс и значок

    @Test("Новая запись — просмотрено целиком")
    func newEntryIsWatched() {
        let entry = WatchedEntry(movie: movie())
        #expect(entry.progress == 1)
        #expect(entry.status == .watched)
    }

    @Test("Начали смотреть — жёлтое кольцо с долей")
    func inProgress() {
        var list = WatchedList()
        list.setProgress(0.45, for: WatchedEntry(movie: movie()))

        #expect(list.status(of: "123") == .inProgress(0.45))
    }

    @Test("90% — уже досмотрено, кольцо становится галочкой")
    func finishedAtThreshold() {
        var list = WatchedList()
        list.setProgress(0.92, for: WatchedEntry(movie: movie()))

        #expect(list.status(of: "123") == .watched)
        #expect(list.entries[0].progress == 1)
    }

    @Test("Прогресс не откатывается назад")
    func progressNeverGoesBack() {
        var list = WatchedList()
        let entry = WatchedEntry(movie: movie(), progress: 0.7)
        list.add(entry)

        list.setProgress(0.2, for: WatchedEntry(movie: movie()))
        #expect(list.entries[0].progress == 0.7)
    }

    @Test("Мельче процента прогресс не двигаем — иначе каждый тик плеера в Gist")
    func skipTinySteps() {
        var list = WatchedList()
        list.add(WatchedEntry(movie: movie(), progress: 0.3))

        list.setProgress(0.305, for: WatchedEntry(movie: movie()))
        #expect(list.entries[0].progress == 0.3)

        list.setProgress(0.32, for: WatchedEntry(movie: movie()))
        #expect(list.entries[0].progress == 0.32)
    }

    @Test("Незнакомый фильм попадает в список с прогрессом")
    func progressCreatesEntry() {
        var list = WatchedList()
        list.setProgress(0.15, for: WatchedEntry(movie: movie()))

        #expect(list.contains("123"))
        #expect(list.status(of: "123") == .inProgress(0.15))
    }

    @Test("Старый JSON без progress читается как просмотренный")
    func oldEntryWithoutProgress() throws {
        let json = """
        {"entries": [{"id": "1", "title": "Матрица", "sourceName": "Kinogo",
          "pageURL": "https://kinogo.ec/film/1.html", "watchedAt": "2026-11-28T07:56:20Z"}]}
        """
        let list = try #require(WatchedList.decoded(from: Data(json.utf8)))

        #expect(list.status(of: "1") == .watched)
    }

    @Test("Слияние берёт больший прогресс")
    func mergeKeepsMaxProgress() {
        var local = WatchedList()
        local.add(WatchedEntry(movie: movie(), progress: 0.4))
        var remote = WatchedList()
        remote.add(WatchedEntry(movie: movie(), progress: 0.8))

        let merged = WatchedList.merged(local, remote)
        #expect(merged.entries[0].progress == 0.8)
    }

    // MARK: - Сериалы

    /// Два сезона: 2 и 3 серии — всего пять.
    private func seasons() -> [Season] {
        [
            Season(number: 1, episodes: [
                episode(1, 1), episode(1, 2),
            ]),
            Season(number: 2, episodes: [
                episode(2, 1), episode(2, 2), episode(2, 3),
            ]),
        ]
    }

    private func episode(_ season: Int, _ number: Int) -> Episode {
        Episode(
            id: "\(season):\(number)",
            season: season,
            number: number,
            title: nil,
            date: nil,
            duration: nil
        )
    }

    private func series(_ id: String = "serial") -> WatchedEntry {
        WatchedEntry(
            id: id,
            title: "Сериал",
            sourceName: "Kinogo",
            pageURL: page,
            // Секунды целые: ISO 8601 доли не хранит, иначе round-trip не сойтись.
            watchedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }

    @Test("Отметка серии не трогает соседние")
    func episodeOnly() {
        let all = seasons()
        var list = WatchedList()

        list.toggle(all[0].episodes[0], of: series(), seasons: all)

        #expect(list.isWatched(all[0].episodes[0], of: "serial"))
        #expect(!list.isWatched(all[0].episodes[1], of: "serial"))
        // Одна серия из пяти — доля 0.2, а не «просмотрено».
        #expect(list.status(of: "serial") == .inProgress(0.2))
        #expect(list.entries[0].seasonCounts == ["1": 2, "2": 3])
    }

    @Test("Сезон просмотрен, когда отмечены все его серии")
    func seasonWatched() {
        let all = seasons()
        var list = WatchedList()

        list.setSeason(all[0], watched: true, of: series(), seasons: all)

        #expect(list.isWatched(all[0], of: "serial"))
        #expect(!list.isWatched(all[1], of: "serial"))
        #expect(list.status(of: "serial") == .inProgress(0.4))

        // Снял одну — сезон снова частичный.
        list.toggle(all[0].episodes[1], of: series(), seasons: all)
        #expect(!list.isWatched(all[0], of: "serial"))
        #expect(list.status(of: "serial") == .inProgress(0.2))
    }

    @Test("Все серии всех сезонов — сериал просмотрен")
    func seriesWatched() {
        let all = seasons()
        var list = WatchedList()

        for season in all {
            list.setSeason(season, watched: true, of: series(), seasons: all)
        }

        #expect(list.status(of: "serial") == .watched)
    }

    @Test("Карточка открывается на первом недосмотренном сезоне")
    func firstUnwatchedSeason() {
        let all = seasons()
        var list = WatchedList()

        #expect(list.firstUnwatchedSeason(in: all, of: "serial")?.number == 1)

        // Половина первого сезона — сезон всё ещё недосмотрен, открывается он.
        list.toggle(all[0].episodes[0], of: series(), seasons: all)
        #expect(list.firstUnwatchedSeason(in: all, of: "serial")?.number == 1)

        // Первый сезон целиком — открывается второй.
        list.setSeason(all[0], watched: true, of: series(), seasons: all)
        #expect(list.firstUnwatchedSeason(in: all, of: "serial")?.number == 2)

        // Все сезоны просмотрены — первый.
        list.setSeason(all[1], watched: true, of: series(), seasons: all)
        #expect(list.firstUnwatchedSeason(in: all, of: "serial")?.number == 1)
    }

    @Test("Следующая серия — первая непросмотренная по порядку сезонов")
    func nextEpisode() {
        let all = seasons()
        var list = WatchedList()

        // Одна серия первого сезона — следующая вторая.
        list.toggle(all[0].episodes[0], of: series(), seasons: all)
        #expect(list.entries[0].nextEpisode?.season == 1)
        #expect(list.entries[0].nextEpisode?.number == 2)

        // Первый сезон целиком — следующий второй, с первой серии.
        list.setSeason(all[0], watched: true, of: series(), seasons: all)
        #expect(list.entries[0].nextEpisode?.season == 2)
        #expect(list.entries[0].nextEpisode?.number == 1)

        // Все серии отмечены — следующей нет.
        list.setSeason(all[1], watched: true, of: series(), seasons: all)
        #expect(list.entries[0].nextEpisode == nil)
    }

    @Test("У фильма нет номера следующей серии")
    func nextEpisodeOnlyForSeries() {
        var list = WatchedList()
        list.add(WatchedEntry(movie: movie(), progress: 0.4))

        #expect(list.entries[0].nextEpisode == nil)
        #expect(list.entries[0].episodeProgress == nil)
    }

    @Test("В «Продолжить просмотр» только начатое, но не досмотренное")
    func inProgressOnly() {
        let all = seasons()
        var list = WatchedList()
        list.add(WatchedEntry(movie: movie(), progress: 0.4))
        list.add(WatchedEntry(movie: movie(id: "done"), progress: 1))

        list.toggle(all[0].episodes[0], of: series(), seasons: all)

        #expect(list.inProgress.count == 2)
        #expect(Set(list.inProgress.map(\.id)) == ["123", "serial"])
    }

    @Test("Снятие сезона снимает все его серии")
    func seasonUnwatched() {
        let all = seasons()
        var list = WatchedList()

        list.setSeason(all[1], watched: true, of: series(), seasons: all)
        list.setSeason(all[1], watched: false, of: series(), seasons: all)

        #expect(!list.isWatched(all[1], of: "serial"))
        #expect(!list.contains("serial"))
    }

    @Test("90% в плеере отмечает серию, меньше — ничего")
    func episodeProgress() {
        let all = seasons()
        var list = WatchedList()

        list.setProgress(0.5, episode: all[0].episodes[0], of: series(), seasons: all)
        #expect(!list.contains("serial"))

        list.setProgress(0.95, episode: all[0].episodes[0], of: series(), seasons: all)
        #expect(list.isWatched(all[0].episodes[0], of: "serial"))
        #expect(list.status(of: "serial") == .inProgress(0.2))
    }

    @Test("Старая запись сериала целиком просмотрена до первой правки")
    func legacySeriesEntry() throws {
        let json = """
        {"entries": [{"id": "77", "title": "Сериал", "sourceName": "Kinogo",
          "pageURL": "https://kinogo.ec/serial/77.html", "watchedAt": "2026-11-28T07:56:20Z"}]}
        """
        let all = seasons()
        var list = try #require(WatchedList.decoded(from: Data(json.utf8)))

        #expect(list.status(of: "77") == .watched)
        #expect(list.isWatched(all[0].episodes[0], of: "77"))
        #expect(list.isWatched(all[1], of: "77"))

        // Первая правка разворачивает запись в явный список: снимаем одну серию.
        list.toggle(all[0].episodes[0], of: series("77"), seasons: all)

        #expect(!list.isWatched(all[0].episodes[0], of: "77"))
        #expect(list.isWatched(all[1].episodes[2], of: "77"))
        #expect(list.status(of: "77") == .inProgress(0.8))
    }

    @Test("Слияние объединяет серии с обеих сторон")
    func mergeEpisodes() {
        let all = seasons()
        var local = WatchedList()
        local.toggle(all[0].episodes[0], of: series(), seasons: all)

        var remote = WatchedList()
        remote.toggle(all[1].episodes[0], of: series(), seasons: all)

        let merged = WatchedList.merged(local, remote)

        #expect(merged.entries.count == 1)
        #expect(merged.isWatched(all[0].episodes[0], of: "serial"))
        #expect(merged.isWatched(all[1].episodes[0], of: "serial"))
        #expect(merged.entries[0].seasonCounts == ["1": 2, "2": 3])
        #expect(merged.status(of: "serial") == .inProgress(0.4))
    }

    @Test("Слияние старой записи «целиком» со списком серий")
    func mergeLegacyWithEpisodes() {
        let all = seasons()
        var local = WatchedList()
        local.add(WatchedEntry(id: "serial", title: "Сериал", sourceName: "Kinogo", pageURL: page))

        var remote = WatchedList()
        remote.toggle(all[0].episodes[0], of: series(), seasons: all)

        let merged = WatchedList.merged(local, remote)

        // Старая запись означает «все серии», значит просмотрены оба сезона.
        #expect(merged.isWatched(all[0], of: "serial"))
        #expect(merged.isWatched(all[1], of: "serial"))
        #expect(merged.status(of: "serial") == .watched)
    }

    @Test("JSON переживает серии и знаменатель")
    func seriesJSONRoundTrip() throws {
        let all = seasons()
        var list = WatchedList()
        list.toggle(all[1].episodes[1], of: series(), seasons: all)

        let data = try #require(list.encoded())
        let restored = try #require(WatchedList.decoded(from: data))

        #expect(restored == list)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("seasonCounts"))
        #expect(text.contains("2:2"))
    }
}
