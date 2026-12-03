import Foundation
import Testing

/// Субтитры приходят отдельными `.vtt`, а не дорожками мастера. Прокси
/// добавляет их в HLS, и от строк зависит, увидит ли плеер выбор вообще.
@Suite("HLS: субтитры в мастере")
struct HLSSubtitlesTests {
    private let master = """
    #EXTM3U
    #EXT-X-VERSION:3
    #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio0",NAME="rus0",DEFAULT=YES,URI="https://cdn/a1.m3u8"
    #EXT-X-STREAM-INF:BANDWIDTH=1740340,RESOLUTION=1280x720,AUDIO="audio0"
    https://cdn/v1.m3u8
    #EXT-X-STREAM-INF:BANDWIDTH=504629,RESOLUTION=640x360,AUDIO="audio0"
    https://cdn/v2.m3u8
    """

    private var tracks: [SubtitleTrack] {
        [
            SubtitleTrack(name: "Рус. полные - 1", url: URL(string: "https://cdn/rus.vtt")!),
            SubtitleTrack(name: "Eng. full - 2", url: URL(string: "https://cdn/eng.vtt")!),
        ]
    }

    @Test("Группа субтитров добавляется до вариантов, у каждого варианта — ссылка")
    func injectsGroup() {
        let result = HLSSubtitles.injecting(master, tracks: tracks) { "http://127.0.0.1/s/\($0)" }
        let lines = result.components(separatedBy: "\n")

        let media = lines.filter { $0.hasPrefix("#EXT-X-MEDIA:TYPE=SUBTITLES") }
        #expect(media.count == 2)
        #expect(media[0].contains("NAME=\"Рус. полные - 1\""))
        #expect(media[0].contains("URI=\"http://127.0.0.1/s/0\""))
        #expect(media[1].contains("URI=\"http://127.0.0.1/s/1\""))

        // Группа упомянута у каждого варианта: иначе AVPlayer её не предложит.
        let variants = lines.filter { $0.hasPrefix("#EXT-X-STREAM-INF:") }
        #expect(variants.count == 2)
        #expect(variants.allSatisfy { $0.contains("SUBTITLES=\"subs\"") })
        // Звук не пострадал.
        #expect(lines.contains { $0.contains("TYPE=AUDIO") })
    }

    @Test("Субтитров нет — мастер не меняется")
    func noTracks() {
        #expect(HLSSubtitles.injecting(master, tracks: []) { _ in "" } == master)
    }

    @Test("Плейлист дорожки: один сегмент, длительность серии или запасная")
    func playlist() {
        let episode = HLSSubtitles.playlist(duration: 2765, address: "http://127.0.0.1/v/0")
        #expect(episode.contains("#EXT-X-TARGETDURATION:2765"))
        #expect(episode.contains("#EXTINF:2765.000,"))
        #expect(episode.hasSuffix("#EXT-X-ENDLIST"))

        // У фильма длительности нет — сегмент должен покрывать весь файл.
        let film = HLSSubtitles.playlist(duration: nil, address: "http://127.0.0.1/v/1")
        #expect(film.contains("#EXT-X-TARGETDURATION:14400"))
    }

    @Test("Карта времени вставляется после WEBVTT и не дублируется")
    func timestampMap() {
        let vtt = "WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nПривет\n"
        let stamped = HLSSubtitles.timestamped(vtt)
        #expect(stamped.hasPrefix("WEBVTT\nX-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000\n"))
        #expect(stamped.contains("Привет"))

        // Уже размеченный файл не трогаем.
        #expect(HLSSubtitles.timestamped(stamped) == stamped)
        // Не WebVTT — отдаём как есть.
        #expect(HLSSubtitles.timestamped("не vtt") == "не vtt")
    }
}
