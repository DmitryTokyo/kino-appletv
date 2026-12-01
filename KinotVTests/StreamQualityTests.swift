import XCTest

/// Лестница качества мастера HLS: разбор вариантов, обрезка до верхнего класса
/// и подпись. Фикстуры — настоящие мастера: `cinemar` (фильм, 5 вариантов до
/// 1080p) и `datavex` (сериал, потолок 1272×530 с отдельными дорожками звука).
final class StreamQualityTests: XCTestCase {
    private let base = URL(string: "https://cfnd.example/movies/a/b:1/hls.m3u8")!

    func testVariantsFromCinemaMaster() throws {
        let master = try Fixture.text("master-cinemar.m3u8")
        let variants = StreamQuality.variants(in: master)

        XCTAssertEqual(variants.map(\.width), [426, 640, 854, 1280, 1920])
        XCTAssertEqual(variants.map(\.height), [240, 360, 480, 720, 1080])
        XCTAssertEqual(variants.map(\.bandwidth), [406000, 696000, 1328000, 2892000, 5592000])
    }

    /// Адаптации в мастере нет: остаётся только 1080p, иначе AVPlayer мог
    /// просидеть на 720p полторы минуты и больше.
    func testHighestKeepsOnlyFullHD() throws {
        let master = try Fixture.text("master-cinemar.m3u8")
        let highest = StreamQuality.highest(master, base: base)

        XCTAssertTrue(highest.contains("RESOLUTION=1920x1080"))
        XCTAssertFalse(highest.contains("RESOLUTION=1280x720"))
        XCTAssertFalse(highest.contains("RESOLUTION=854x480"))
        XCTAssertFalse(highest.contains("RESOLUTION=640x360"))
        XCTAssertFalse(highest.contains("RESOLUTION=426x240"))
    }

    /// Относительный адрес без пересчёта поехал бы в схему перехватчика.
    func testHighestMakesVariantAddressesAbsolute() throws {
        let master = try Fixture.text("master-cinemar.m3u8")
        let highest = StreamQuality.highest(master, base: base)

        XCTAssertTrue(highest.contains("https://cfnd.example/movies/a/b:1/1080.mp4:hls:manifest.m3u8"))
        XCTAssertFalse(highest.contains("./1080.mp4:hls:manifest.m3u8"))
    }

    /// У datavex потолок 1272×530 — это 720p-класс с обрезанным кадром:
    /// обрезка оставляет его, а 648×270 выкидывает. Дорожки звука лежат
    /// отдельными `EXT-X-MEDIA` и обязаны пережить обрезку абсолютными.
    func testHighestKeepsDatavexCeilingAndAudio() throws {
        let master = try Fixture.text("master-datavex.m3u8")
        let highest = StreamQuality.highest(master, base: base)

        XCTAssertTrue(highest.contains("RESOLUTION=1272x530"))
        XCTAssertFalse(highest.contains("RESOLUTION=648x270"))
        XCTAssertEqual(highest.components(separatedBy: "#EXT-X-MEDIA:").count - 1, 22)
        // Оба хоста верхнего варианта — основной и failover — остаются на месте.
        XCTAssertEqual(highest.components(separatedBy: "#EXT-X-STREAM-INF:").count - 1, 2)
        XCTAssertTrue(highest.contains(#"AUDIO="audio0""#))
        XCTAssertTrue(highest.contains(#"AUDIO="failover-audio-0""#))
    }

    /// У cinemar звук лежит внутри варианта, а у datavex — отдельной дорожкой;
    /// её относительный адрес тоже должен стать абсолютным.
    func testRelativeAudioAddressBecomesAbsolute() {
        let master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="rus0",DEFAULT=YES,URI="index-a1.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=5592000,RESOLUTION=1920x1080,AUDIO="a"
        ./1080.mp4:hls:manifest.m3u8
        """
        let highest = StreamQuality.highest(master, base: base)

        XCTAssertTrue(highest.contains(#"URI="https://cfnd.example/movies/a/b:1/index-a1.m3u8""#))
    }

    /// Источник ниже порога (только 480p и меньше) — варианты не выбрасываем:
    /// играет что есть, но адреса всё равно становятся абсолютными, иначе после
    /// подмены схемы они поехали бы в схему прокси.
    func testMasterBelowFloorKeepsAllVariants() {
        let master = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=1328000,RESOLUTION=854x480
        ./480.mp4:hls:manifest.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=406000,RESOLUTION=426x240
        ./240.mp4:hls:manifest.m3u8
        """
        let highest = StreamQuality.highest(master, base: base)

        XCTAssertTrue(highest.contains("RESOLUTION=854x480"))
        XCTAssertTrue(highest.contains("RESOLUTION=426x240"))
        XCTAssertFalse(highest.contains("./480.mp4"))
    }

    /// В схеме прокси должны оказаться все адреса: мастер, вариант, звук.
    /// Иначе сегменты уйдут на CDN напрямую и вернут 410.
    func testProxiedMasterRoutesEveryAddressThroughProxy() throws {
        let master = try Fixture.text("master-datavex.m3u8")
        let proxied = StreamQuality.rewritten(master, base: base, minWidth: 1200) { url in
            "http://127.0.0.1:9000/r/\(url.absoluteString)"
        }

        let addresses = proxied.components(separatedBy: .newlines)
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        XCTAssertEqual(addresses.count, 2)
        XCTAssertTrue(addresses.allSatisfy { $0.hasPrefix("http://127.0.0.1:9000/r/") })

        let audio = proxied.components(separatedBy: "#EXT-X-MEDIA:").dropFirst()
        XCTAssertEqual(audio.count, 22)
        XCTAssertTrue(audio.allSatisfy { $0.contains(#"URI="http://127.0.0.1:9000/r/"#) })
        XCTAssertFalse(proxied.contains(#"URI="https://"#))
        XCTAssertFalse(proxied.contains("RESOLUTION=648x270"))
    }

    /// Плейлист варианта: сегменты тоже через прокси, теги не трогаем.
    func testProxiedVariantRoutesSegmentsThroughProxy() {
        let variant = """
        #EXTM3U
        #EXT-X-TARGETDURATION:10
        #EXTINF:10.344,
        seg-1-v1.ts?a=1&b=2
        #EXTINF:17.184,
        seg-2-v1.ts?a=1&b=2
        #EXT-X-ENDLIST
        """
        let proxied = StreamQuality.rewritten(variant, base: base, minWidth: nil) { url in
            "http://127.0.0.1:9000/r/\(url.absoluteString)"
        }

        XCTAssertTrue(proxied.contains(
            "http://127.0.0.1:9000/r/https://cfnd.example/movies/a/b:1/seg-1-v1.ts?a=1&b=2"
        ))
        XCTAssertTrue(proxied.contains(
            "http://127.0.0.1:9000/r/https://cfnd.example/movies/a/b:1/seg-2-v1.ts?a=1&b=2"
        ))
        XCTAssertTrue(proxied.contains("#EXT-X-ENDLIST"))
        XCTAssertTrue(proxied.contains("#EXTINF:10.344,"))
    }

    func testLabelUsesWidthNotCroppedHeight() {
        XCTAssertEqual(StreamQuality.label(forWidth: 1920), "1080p")
        XCTAssertEqual(StreamQuality.label(forWidth: 1272), "720p")
        XCTAssertEqual(StreamQuality.label(forWidth: 854), "480p")
        XCTAssertEqual(StreamQuality.label(forWidth: 640), "360p")
        XCTAssertEqual(StreamQuality.label(forWidth: 426), "240p")
    }
}
