import Foundation
import Testing

@Suite("Плейлист: обфускация плеера")
struct PlaylistTests {
    /// Ожидаемый результат — JSON, который сняли с живого плеера вместе с блобом.
    private struct ExpectedTrack: Decodable {
        let id: String
        let title: String
        let data: String
    }

    @Test("Настоящий блоб из embed.html даёт семь озвучек из плейлиста")
    func realBlob() throws {
        let embed = try Fixture.text("embed.html")
        let blob = try #require(KinogoExtractor.playlistBlob(in: embed))
        let tracks = try KinogoExtractor.decodePlaylist(blob)
        let expected = try JSONDecoder().decode(
            [ExpectedTrack].self,
            from: try Fixture.data("playlist.json")
        )

        #expect(tracks.count == expected.count)
        #expect(tracks.map(\.id) == expected.map { .some($0.id) })
        #expect(tracks.map(\.title) == expected.map(\.title))
        // data — то, что уходит в API за ссылкой на поток: ошибка в декоде ловится здесь.
        #expect(tracks.compactMap(\.data) == expected.map(\.data))
    }

    @Test("Разворот сериала: сезон → серия → озвучки, только листья с data")
    func flattenFolderTree() {
        let tree = [
            KinogoTrack(
                id: "s1",
                title: "Сезон 1",
                data: nil,
                folder: [
                    KinogoTrack(
                        id: "e1",
                        title: "1 серия",
                        data: nil,
                        folder: [
                            KinogoTrack(id: "v1", title: "Дубляж", data: "a", folder: nil),
                            KinogoTrack(id: "v2", title: "Субтитры", data: "b", folder: nil),
                        ]
                    ),
                    KinogoTrack(id: "e2", title: "2 серия", data: "c", folder: nil),
                ]
            ),
            KinogoTrack(id: "empty", title: "Пустой сезон", data: nil, folder: []),
            KinogoTrack(id: "broken", title: "Без data", data: nil, folder: nil),
        ]

        #expect(KinogoExtractor.flatten(tree).map(\.title) == ["Дубляж", "Субтитры", "2 серия"])
    }

    @Test("Кусок: хвост цифры — указатель, середина вперёд, начало в конец")
    func detokenizeLongChunk() {
        // e = 5: A="ABCDE", мусор, B="01234567890123456789", мусор, указатель "5".
        let piece = "ABCDE" + "11111" + "01234567890123456789" + "22222" + "5"
        #expect(KinogoExtractor.detokenize(piece, separator: "#") == "01234567890123456789ABCDE")
    }

    @Test("Короткий кусок переносится как есть")
    func detokenizeShortChunk() {
        #expect(KinogoExtractor.detokenize("ABCD", separator: "#") == "ABCD")
        // Цифра в конце есть, но кусок короче 32 — цифра остаётся частью строки.
        #expect(KinogoExtractor.detokenize("abc12", separator: "#") == "abc12")
    }

    @Test("Куски склеиваются в исходном порядке")
    func detokenizeKeepsOrder() {
        let payload = "AA#BB#CC"
        #expect(KinogoExtractor.detokenize(payload, separator: "#") == "AABBCC")
    }

    @Test("escape() → decodeURIComponent(): %XX и %uXXXX")
    func jsUnescape() {
        #expect(String(decoding: KinogoExtractor.jsUnescape(Data("%2F%u0416abc".utf8)), as: UTF8.self) == "/Жabc")
        #expect(String(decoding: KinogoExtractor.jsUnescape(Data("100%".utf8)), as: UTF8.self) == "100%")
        #expect(String(decoding: KinogoExtractor.jsUnescape(Data("%ZZ".utf8)), as: UTF8.self) == "%ZZ")
    }

    @Test("Не блоб — playlistNotFound")
    func missingPrefix() {
        #expect(throws: KinogoError.self) { try KinogoExtractor.decodePlaylist("AAAA") }
        #expect(throws: KinogoError.self) { try KinogoExtractor.decodePlaylist("") }
    }

    @Test("Разделитель не число — playlistNotFound")
    func badSeparator() {
        #expect(throws: KinogoError.self) { try KinogoExtractor.decodePlaylist("#2zzAAAA") }
    }

    @Test("Base64 сходится, а JSON внутри — нет: playlistDecodeFailed")
    func brokenJSON() {
        #expect(throws: KinogoError.self) { try KinogoExtractor.decodePlaylist("#235AAAA") }
    }

    @Test("Ответ /api/playlist/load: плоский объект с file и duration")
    func streamResponse() throws {
        let stream = try JSONDecoder().decode(KinogoStream.self, from: try Fixture.data("stream.json"))

        #expect(stream.file.hasSuffix("/hls.m3u8"))
        #expect(stream.file.contains(":2026112707/"))
        #expect(stream.duration == 8220)
        #expect(stream.subtitle?.hasPrefix("[Русский]") == true)
    }
}
