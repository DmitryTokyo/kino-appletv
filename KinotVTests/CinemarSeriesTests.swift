import Foundation
import Testing

/// cinemar отдаёт сериал деревом: сезон → серия → озвучки. Раньше дерево
/// разворачивалось в плоский список, и серии сериала не собирались; теперь
/// сезоны берутся из него. Фикстура — настоящий embed «Извне» (05.12.2026).
@Suite("cinemar: сериал деревом")
struct CinemarSeriesTests {
    private func tree() throws -> [KinogoTrack] {
        let embed = try Fixture.text("cinemar_series.html")
        let blob = try #require(KinogoExtractor.playlistBlob(in: embed))
        return try KinogoExtractor.decodePlaylist(blob)
    }

    @Test("Четыре сезона по десять серий")
    func seasons() throws {
        let seasons = KinogoExtractor.seasons(fromLegacy: try tree(), schedule: [:])

        #expect(seasons.map(\.number) == [1, 2, 3, 4])
        #expect(seasons.map { $0.episodes.count } == [10, 10, 10, 10])
        #expect(seasons.first?.episodes.first?.id == "1:1")
        #expect(seasons.last?.episodes.last?.id == "4:10")
    }

    @Test("Первая серия: десять озвучек, LostFilm первой")
    func firstEpisodeTracks() throws {
        let episode = KinogoExtractor.seasons(fromLegacy: try tree(), schedule: [:])
            .first?.episodes.first
        let tracks = try #require(episode?.tracks)

        #expect(tracks.count == 10)
        #expect(tracks.first?.title == "LostFilm (Проф. многоголосый)")
        #expect(tracks.last?.title == "English (Original)")
    }

    @Test("В меню сериала одна озвучка, а не сорок копий")
    func seriesTrackList() throws {
        #expect(KinogoExtractor.voiceTracks(try tree()).count == 16)
    }

    @Test("Серия и озвучка находят свой лист, а не первый попавшийся")
    func leafByEpisode() throws {
        let tree = try tree()
        let chosen = try #require(
            KinogoExtractor.legacyLeaf(
                for: "2:3",
                trackID: "HDrezka Studio (Проф. многоголосый)",
                in: tree
            )
        )
        let leaves = KinogoExtractor.legacyLeaves(tree)
        let found = try #require(leaves.first { $0.track.id == chosen.id })

        #expect(found.season == 2)
        #expect(found.episode == 3)
        #expect(chosen.data?.isEmpty == false)
        // У той же озвучки в первой серии другой лист и другие данные.
        let first = try #require(KinogoExtractor.legacyLeaf(for: "1:1", trackID: "LostFilm (Проф. многоголосый)", in: tree))
        #expect(first.id != chosen.id)
        #expect(first.data != chosen.data)
    }

    @Test("title2 находит серию, даже если папки переименованы")
    func title2Coordinates() throws {
        let json = """
        [{"id":"x","title":"Папка","folder":[{"id":"y","title":"Без номера","folder":[
          {"id":"a","title":"Дубляж","title2":"3\\u00a0сезон 7\\u00a0серия","data":"a","file":"#"},
          {"id":"b","title":"Оригинал","title2":"3\\u00a0сезон 7\\u00a0серия","data":"b","file":"#"}
        ]}]}]
        """
        let tree = try JSONDecoder().decode([KinogoTrack].self, from: Data(json.utf8))

        #expect(KinogoExtractor.legacyLeaves(tree).map(\.season) == [3, 3])
        #expect(KinogoExtractor.legacyLeaves(tree).map(\.episode) == [7, 7])
        #expect(
            KinogoExtractor.legacyLeaf(for: "3:7", trackID: "Оригинал", in: tree)?.id == "b"
        )
    }

    @Test("Фильм сохраняет id плеера: прежний выбор озвучки не съезжает")
    func filmTrackIDs() throws {
        let embed = try Fixture.text("embed.html")
        let blob = try #require(KinogoExtractor.playlistBlob(in: embed))
        let tracks = KinogoExtractor.voiceTracks(try KinogoExtractor.decodePlaylist(blob))

        #expect(tracks.count == 7)
        #expect(tracks.first?.id == "52099bbb464fbcfb47d674505c6595a2")
    }
}
