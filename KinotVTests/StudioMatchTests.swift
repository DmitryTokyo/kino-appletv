import Foundation
import Testing

/// Одна и та же студия подписана у плееров по-разному: datavex — «TVShows»,
/// cinemar — «TVShows (Проф. многоголосый)». Чтобы явный выбор студии честно
/// отдавал cinemar (у datavex список имён бывает перепутан), выбор сравнивается
/// по «ключу студии», а не по точному имени.
@Suite("Озвучки: одна студия на разных плеерах")
struct StudioMatchTests {
    @Test("Ключ студии: без скобок, регистра и пунктуации")
    func key() {
        #expect(KinogoExtractor.studioKey("TVShows") == KinogoExtractor.studioKey("TVShows (Проф. многоголосый)"))
        #expect(KinogoExtractor.studioKey("HDRezka Studio") == KinogoExtractor.studioKey("HDrezka Studio (многоголосый)"))
        #expect(KinogoExtractor.studioKey("LostFilm") == "lostfilm")
        // Разный порядок слов — разные студии: пусть остаются на своём плеере,
        // лучше так, чем склеить две разные озвучки.
        #expect(KinogoExtractor.studioKey("Ю. Сербин") != KinogoExtractor.studioKey("Сербин Юрий (одноголосый)"))
    }

    @Test("Номер дорожки datavex находится по имени cinemar")
    func audioIndexAcrossPlayers() {
        let names = ["NewStudio", "TVShows", "LostFilm", "HDRezka Studio", "Eng.Original"]
        #expect(KinogoExtractor.audioIndex("TVShows", names: names) == 1)
        // Имя с пометкой плеера cinemar находит ту же дорожку.
        #expect(KinogoExtractor.audioIndex("TVShows (Проф. многоголосый)", names: names) == 1)
        #expect(KinogoExtractor.audioIndex("LostFilm (Проф. многоголосый)", names: names) == 2)
        // Студии, которой в списке нет, номер не придумываем.
        #expect(KinogoExtractor.audioIndex("RuDub (многоголосый)", names: names) == nil)
    }

    @Test("Лист cinemar находится по короткому имени datavex")
    func legacyLeafAcrossPlayers() throws {
        let embed = try Fixture.text("cinemar_series.html")
        let blob = try #require(KinogoExtractor.playlistBlob(in: embed))
        let tree = try KinogoExtractor.decodePlaylist(blob)
        // На сайте лист подписан «LostFilm (Проф. многоголосый)», а выбор
        // сохранён с datavex как «LostFilm» — всё равно находим его.
        let byShort = try #require(KinogoExtractor.legacyLeaf(for: "1:1", trackID: "LostFilm", in: tree))
        let byFull = try #require(KinogoExtractor.legacyLeaf(for: "1:1", trackID: "LostFilm (Проф. многоголосый)", in: tree))
        #expect(byShort.id == byFull.id)
    }
}
