import Foundation
import Testing

/// Выбор озвучки и субтитров переживает перезапуск и один на весь сериал.
@Suite("Выбор озвучки и субтитров")
@MainActor
struct PlaybackStoreTests {
    private func movie(_ id: String = "https://kinogo.ec/38335--vo-vse-tyazhkie-serial.html") -> Movie {
        Movie(
            id: id,
            sourceName: "Kinogo",
            title: "Во все тяжкие",
            pageURL: URL(string: id)!,
            posterURL: nil
        )
    }

    private func defaults() -> (UserDefaults, String) {
        let name = "KinotVTests.playback.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test("Выбор хранится по имени и читается после перезапуска")
    func survivesRestart() {
        let (defaults, name) = defaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let store = PlaybackStore(defaults: defaults, mirrorURL: nil)
        store.setAudio("LostFilm", for: movie())
        store.setSubtitles("Рус. полные - 1", for: movie())

        let reloaded = PlaybackStore(defaults: defaults, mirrorURL: nil)
        #expect(reloaded.audio(for: movie()) == "LostFilm")
        #expect(reloaded.subtitles(for: movie()) == "Рус. полные - 1")
    }

    @Test("Плеер хранится рядом с озвучкой и сбрасывается в «Авто»")
    func playerChoice() {
        let (defaults, name) = defaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let store = PlaybackStore(defaults: defaults, mirrorURL: nil)
        store.setPlayer("datavex", for: movie())
        #expect(PlaybackStore(defaults: defaults, mirrorURL: nil).player(for: movie()) == "datavex")

        store.setPlayer(nil, for: movie())
        #expect(PlaybackStore(defaults: defaults, mirrorURL: nil).player(for: movie()) == nil)
    }

    @Test("Выбор одного фильма не протекает в другой")    func perMovie() {
        let (defaults, name) = defaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let store = PlaybackStore(defaults: defaults, mirrorURL: nil)
        store.setAudio("Кубик в кубе", for: movie("https://kinogo.ec/1--a.html"))
        store.setAudio("LostFilm", for: movie("https://kinogo.ec/2--b.html"))

        #expect(store.audio(for: movie("https://kinogo.ec/1--a.html")) == "Кубик в кубе")
        #expect(store.audio(for: movie("https://kinogo.ec/2--b.html")) == "LostFilm")
    }

    @Test("Субтитры можно выключить: выбор сбрасывается в nil")
    func subtitlesOff() {
        let (defaults, name) = defaults()
        defer { defaults.removePersistentDomain(forName: name) }

        let store = PlaybackStore(defaults: defaults, mirrorURL: nil)
        store.setSubtitles("Eng. full - 2", for: movie())
        store.setSubtitles(nil, for: movie())

        #expect(store.subtitles(for: movie()) == nil)
    }

    @Test("JSON-документ читается обратно без потерь")
    func jsonRoundTrip() throws {
        var choices = PlaybackChoices()
        choices.set(PlaybackChoice(audio: "HDrezka Studio", subtitles: "Укр. повні gen. - 1"), for: "a")

        let data = try #require(choices.encoded())
        #expect(PlaybackChoices.decoded(from: data) == choices)
    }
}
