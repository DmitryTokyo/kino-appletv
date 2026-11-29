import XCTest

/// Лестница качества мастера HLS: разбор вариантов, обрезка до 720p и подпись.
/// Фикстуры — настоящие мастера: `cinemar` (фильм, 5 вариантов до 1080p) и
/// `datavex` (сериал, потолок 1272×530 с отдельными дорожками звука).
final class StreamQualityTests: XCTestCase {
    private let base = URL(string: "https://cfnd.example/movies/a/b:1/hls.m3u8")!

    func testVariantsFromCinemaMaster() throws {
        let master = try Fixture.text("master-cinemar.m3u8")
        let variants = StreamQuality.variants(in: master)

        XCTAssertEqual(variants.map(\.width), [426, 640, 854, 1280, 1920])
        XCTAssertEqual(variants.map(\.height), [240, 360, 480, 720, 1080])
        XCTAssertEqual(variants.map(\.bandwidth), [406000, 696000, 1328000, 2892000, 5592000])
    }

    func testFloorKeepsFullHDAndHD() throws {
        let master = try Fixture.text("master-cinemar.m3u8")
        let floored = StreamQuality.floored(master, base: base)

        XCTAssertTrue(floored.contains("RESOLUTION=1920x1080"))
        XCTAssertTrue(floored.contains("RESOLUTION=1280x720"))
        XCTAssertFalse(floored.contains("RESOLUTION=854x480"))
        XCTAssertFalse(floored.contains("RESOLUTION=640x360"))
        XCTAssertFalse(floored.contains("RESOLUTION=426x240"))
    }

    /// Относительный адрес без пересчёта поехал бы в схему перехватчика.
    func testFloorMakesVariantAddressesAbsolute() throws {
        let master = try Fixture.text("master-cinemar.m3u8")
        let floored = StreamQuality.floored(master, base: base)

        XCTAssertTrue(floored.contains("https://cfnd.example/movies/a/b:1/1080.mp4:hls:manifest.m3u8"))
        XCTAssertTrue(floored.contains("https://cfnd.example/movies/a/b:1/720.mp4:hls:manifest.m3u8"))
        XCTAssertFalse(floored.contains("./1080.mp4:hls:manifest.m3u8"))
    }

    /// У datavex потолок 1272×530 — это 720p-класс с обрезанным кадром:
    /// порог по ширине должен оставить его, а 648×270 выкинуть. Дорожки звука
    /// лежат отдельными `EXT-X-MEDIA` и обязаны пережить обрезку абсолютными.
    func testFloorKeepsDatavexCeilingAndAudio() throws {
        let master = try Fixture.text("master-datavex.m3u8")
        let floored = StreamQuality.floored(master, base: base)

        XCTAssertTrue(floored.contains("RESOLUTION=1272x530"))
        XCTAssertFalse(floored.contains("RESOLUTION=648x270"))
        XCTAssertEqual(floored.components(separatedBy: "#EXT-X-MEDIA:").count - 1, 22)
        // Оба хоста верхнего варианта — основной и failover — остаются на месте.
        XCTAssertEqual(floored.components(separatedBy: "#EXT-X-STREAM-INF:").count - 1, 2)
        XCTAssertTrue(floored.contains(#"AUDIO="audio0""#))
        XCTAssertTrue(floored.contains(#"AUDIO="failover-audio-0""#))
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
        let floored = StreamQuality.floored(master, base: base)

        XCTAssertTrue(floored.contains(#"URI="https://cfnd.example/movies/a/b:1/index-a1.m3u8""#))
    }

    /// Источник ниже порога (только 480p и меньше) — мастер не трогаем:
    /// играет что есть, а не пустой плейлист.
    func testMasterBelowFloorIsReturnedUnchanged() {
        let master = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=1328000,RESOLUTION=854x480
        ./480.mp4:hls:manifest.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=406000,RESOLUTION=426x240
        ./240.mp4:hls:manifest.m3u8
        """
        XCTAssertEqual(StreamQuality.floored(master, base: base), master)
    }

    func testLabelUsesWidthNotCroppedHeight() {
        XCTAssertEqual(StreamQuality.label(forWidth: 1920), "1080p")
        XCTAssertEqual(StreamQuality.label(forWidth: 1272), "720p")
        XCTAssertEqual(StreamQuality.label(forWidth: 854), "480p")
        XCTAssertEqual(StreamQuality.label(forWidth: 640), "360p")
        XCTAssertEqual(StreamQuality.label(forWidth: 426), "240p")
    }
}
