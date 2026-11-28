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
}
