import XCTest

/// Порядок плееров на странице: переключение в плеере ищет не тот, что играет.
final class PlayerChoiceTests: XCTestCase {
    private let html = """
    <iframe data-src="https://cinemar.cc/embed/102340/+abc"></iframe>
    <iframe data-src="https://api.datavex.ws/embed/movie/736"></iframe>
    """

    func testDocumentOrderWithoutPreference() {
        let urls = KinogoExtractor.playerIframes(
            in: html,
            playerHosts: ["cinemar.cc", "api.datavex.ws"]
        )
        XCTAssertEqual(urls.map(\.host), ["cinemar.cc", "api.datavex.ws"])
    }

    func testPlayingPlayerGoesLast() {
        let urls = KinogoExtractor.playerIframes(
            in: html,
            playerHosts: ["cinemar.cc", "api.datavex.ws"],
            avoiding: "cinemar"
        )
        XCTAssertEqual(urls.map(\.host), ["api.datavex.ws", "cinemar.cc"])

        let back = KinogoExtractor.playerIframes(
            in: html,
            playerHosts: ["cinemar.cc", "api.datavex.ws"],
            avoiding: "datavex"
        )
        XCTAssertEqual(back.map(\.host), ["cinemar.cc", "api.datavex.ws"])
    }

    func testOnlyPlayerSurvivesAsFallback() {
        let html = #"<iframe data-src="https://cinemar.cc/embed/1/+abc"></iframe>"#
        let urls = KinogoExtractor.playerIframes(
            in: html,
            playerHosts: ["cinemar.cc"],
            avoiding: "cinemar"
        )
        XCTAssertEqual(urls.map(\.host), ["cinemar.cc"])
    }

    func testChosenPlayerGoesFirst() {
        let urls = KinogoExtractor.playerIframes(
            in: html,
            playerHosts: ["cinemar.cc", "api.datavex.ws"],
            preferring: "datavex"
        )
        XCTAssertEqual(urls.map(\.host), ["api.datavex.ws", "cinemar.cc"])
    }

    func testChoiceWinsOverPlayingPlayer() {
        let urls = KinogoExtractor.playerIframes(
            in: html,
            playerHosts: ["cinemar.cc", "api.datavex.ws"],
            preferring: "datavex",
            avoiding: "cinemar"
        )
        XCTAssertEqual(urls.map(\.host), ["api.datavex.ws", "cinemar.cc"])
    }
}
