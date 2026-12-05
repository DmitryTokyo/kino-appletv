import Foundation
import Testing

/// Шторка в плеере: что о текущем воспроизведении знают вызывающие.
/// Строки собираются здесь, а показывают их вкладка системной инфопанели и
/// системная вкладка «Инфо» — фокус и вёрстку проверяют глазами в симуляторе.
@Suite("PlaybackInfo: метаданные для шторки")
struct PlaybackInfoTests {
    @Test("Фильм: название и озвучка, сезона и серии нет")
    func film() {
        let info = PlaybackInfo(title: "Матрица", audio: "LostFilm")

        #expect(info.title == "Матрица")
        #expect(info.audio == "LostFilm")
        #expect(info.episodeTag == nil)
        #expect(info.episodeLine == nil)
    }

    @Test("Серия: номер сезона, номер и название серии")
    func episodeWithTitle() {
        let episode = Episode(id: "2:10", season: 2, number: 10, title: "The Queen Is Dead", date: nil, duration: nil)

        let info = PlaybackInfo(title: "Гангстерленд", episode: episode, audio: "LostFilm")

        #expect(info.episodeTag == "Сезон 2 · Серия 10")
        #expect(info.episodeLine == "Сезон 2 · Серия 10 · The Queen Is Dead")
        #expect(info.audio == "LostFilm")
    }

    @Test("Серия без названия: строка — только сезон и номер")
    func episodeWithoutTitle() {
        let episode = Episode(id: "1:3", season: 1, number: 3, title: nil, date: nil, duration: nil)

        let info = PlaybackInfo(title: "Гангстерленд", episode: episode)

        #expect(info.episodeLine == "Сезон 1 · Серия 3")
        #expect(info.audio == nil)
    }

    @Test("Прямая ссылка: пустое поле не превращается в строку шторки")
    func directLink() {
        let info = PlaybackInfo(title: "film.mp4", audio: "  ")

        #expect(info.audio == nil)
        #expect(info.episodeTag == nil)
        #expect(info.episodeLine == nil)
    }

    @Test("Имя плеера — хост ответившего кандидата без служебных поддоменов")
    func playerName() {
        #expect(
            KinogoExtractor.playerName(for: URL(string: "https://cinemar.cc/embed/45560/")!) == "cinemar"
        )
        #expect(
            KinogoExtractor.playerName(for: URL(string: "https://api.datavex.ws/embed/movie/81816")!) == "datavex"
        )
        // Реального хоста нет — не пустая строка, которую нечего показать.
        #expect(KinogoExtractor.playerName(for: URL(string: "file:///film.mp4")!) == "плеер")
    }
}
