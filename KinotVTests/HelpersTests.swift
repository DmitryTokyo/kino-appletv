import Foundation
import Testing

@Suite("Мелкие разборщики")
struct HelpersTests {
    private let base = URL(string: "https://kinogo.ec")!

    @Test("Длительность ISO 8601 → подпись на русском")
    func humanDuration() {
        let cases: [(String?, String?)] = [
            ("PT1H45M", "1 ч 45 мин"),
            ("PT2H18M", "2 ч 18 мин"),
            ("PT2H", "2 ч"),
            ("PT48M", "48 мин"),
            ("PT0S", nil),
            ("P1D", nil),
            (nil, nil),
        ]
        for (iso, expected) in cases {
            #expect(KinogoExtractor.humanDuration(iso) == expected, "iso: \(iso ?? "nil")")
        }
    }

    @Test("Номер в конце имени субтитра — позиция, а не название")
    func subtitleTitle() {
        #expect(KinogoExtractor.subtitleTitle("Рус. полные - 4") == "Рус. полные")
        #expect(KinogoExtractor.subtitleTitle("Eng. full - 12") == "Eng. full")
        #expect(KinogoExtractor.subtitleTitle("Рус. полные") == "Рус. полные")
        #expect(KinogoExtractor.subtitleTitle("Рус. полные - 4K") == "Рус. полные - 4K")
    }

    @Test("Год в скобках в конце названия снимается")
    func yearSuffixRemoved() {
        #expect(strippingYear("Матрица (1999)") == "Матрица")
        #expect(strippingYear("Матрица: Перезагрузка (2003) ") == "Матрица: Перезагрузка")
        #expect(strippingYear("2001: Космическая одиссея (1968)") == "2001: Космическая одиссея")
        #expect(strippingYear("Без года") == "Без года")
        #expect(strippingYear("1999") == "1999")
    }

    @Test("HTML → плоский текст: теги, сущности, лишние пробелы")
    func plainText() {
        #expect(KinogoExtractor.plainText("<b>Привет</b>&nbsp;мир\n\nвторой") == "Привет мир второй")
        #expect(KinogoExtractor.plainText("  ") == "")
        #expect(KinogoExtractor.plainText("&laquo;Матрица&raquo;") == "«Матрица»")
    }

    @Test("Сущности, которые печатает Kinogo")
    func htmlEntities() {
        #expect(
            KinogoExtractor.decodeHTMLEntities("&quot;a&quot; &amp; &#039;b&#039; &laquo;c&raquo;")
                == "\"a\" & 'b' «c»"
        )
    }

    @Test("Плеер: берётся iframe на домене плеера, а не трейлер и не запасной")
    func playerIframePrefersHost() {
        let html = #"""
        <iframe data-src="https://www.youtube.com/embed/trailer"></iframe>
        <li data-provider="1" data-src="https://api.datavex.ws/embed/movie/475"></li>
        <iframe data-src="https://cinemar.cc/embed/45560/+token"></iframe>
        """#
        #expect(
            KinogoExtractor.playerIframe(in: html, playerHost: "cinemar.cc")?.absoluteString
                == "https://cinemar.cc/embed/45560/+token"
        )
    }

    @Test("Плеера своего домена нет — берётся первый не-youtube")
    func playerIframeFallback() {
        let html = #"""
        <iframe data-src="https://www.youtube.com/embed/trailer"></iframe>
        <li data-src="https://api.datavex.ws/embed/movie/475"></li>
        """#
        #expect(
            KinogoExtractor.playerIframe(in: html, playerHost: "cinemar.cc")?.absoluteString
                == "https://api.datavex.ws/embed/movie/475"
        )
    }

    @Test("Только трейлер — плеера нет")
    func noPlayer() {
        let html = #"<iframe data-src="https://www.youtube.com/embed/trailer"></iframe>"#
        #expect(KinogoExtractor.playerIframe(in: html, playerHost: "cinemar.cc") == nil)
        #expect(KinogoExtractor.playerIframe(in: "", playerHost: "cinemar.cc") == nil)
    }

    @Test("Настоящая страница фильма: iframe плеера находится")
    func playerIframeOnRealPage() throws {
        let url = try #require(
            KinogoExtractor.playerIframe(in: try Fixture.text("movie.html"), playerHost: "cinemar.cc")
        )
        // Токен в пути одноразовый и длинный — проверяем адрес плеера, а не его хвост.
        #expect(url.absoluteString.hasPrefix("https://cinemar.cc/embed/45560/+"))
    }

    @Test("Регэксп: группа 0 — всё совпадение, отсутствующая группа и битый паттерн — nil")
    func firstMatch() {
        #expect(HTTP.firstMatch(in: "a=1 b=22", pattern: #"b=(\d+)"#, group: 1) == "22")
        #expect(HTTP.firstMatch(in: "a=1 b=22", pattern: #"b=(\d+)"#) == "b=22")
        #expect(HTTP.firstMatch(in: "a=1", pattern: #"z=(\d+)"#) == nil)
        #expect(HTTP.firstMatch(in: "a=1", pattern: "(") == nil)
    }
}
