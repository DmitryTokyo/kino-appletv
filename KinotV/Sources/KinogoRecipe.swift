import Foundation

/// Всё, что зависит от вёрстки сайта и формата плеера, — в одном месте.
///
/// При редизайне или смене плеера правится только этот файл, а диагностика
/// (`RecipeCheck`) показывает, какой шаг сломался. Адреса и пути сюда не
/// входят: они живут в `config/sources.json`, в коде ссылок на сайт нет.
enum KinogoRecipe {
    // MARK: - Выдача поиска

    /// Блок карточки в HTML выдачи.
    static let searchBlock = #"class="shortstory""#
    /// Ссылка на фильм и заголовок в ней — заголовок единственный `<h2>`.
    static let searchLink = #"<a href="(https?://[^"]+)">\s*<h2>(.*?)</h2>"#
    static let searchTitle = #"<a href="https?://[^"]+">\s*<h2>(.*?)</h2>"#
    /// Постер в выдаче ленивый, поэтому `data-src`, а не `src`.
    static let poster = #"<img data-src="([^"]+)""#
    /// «Страна:» в карточке и ссылки внутри — список стран.
    static let countryBlock = #"(?s)<b>Страна:</b>(.*?)</span>"#
    static let countryLink = #"<a [^>]*>([^<]+)</a>"#

    // MARK: - Карточка фильма

    /// Метаданные в schema.org; устойчивее вёрстки.
    static let jsonLD = #"(?s)<script type="application/ld\+json">(.*?)</script>"#
    static let jsonTypes = ["Movie", "TVSeries"]
    /// Запасное описание, если в JSON-LD его нет.
    static let descriptionBlock = #"description__block"><div>(.*?)</div>"#
    /// Оценки КП и IMDb стоят рядом с постером, в JSON-LD их нет.
    static let kpRating = #"class="rate kp">КП:\s*([\d.,]+)"#
    static let imdbRating = #"class="rate imdb">ИМДб:\s*([\d.,]+)"#
    /// Год в названии: «Матрица (1999)».
    static let yearInTitle = #"\((\d{4})\)"#
    /// Длительность в JSON-LD: `PT1H45M`.
    static let durationPrefix = "PT"
    static let durationHours = #"(\d+)H"#
    static let durationMinutes = #"(\d+)M"#

    // MARK: - Страница фильма → плеер

    /// Плееры лежат в `data-src` (ленивая загрузка), а не в `src`.
    static let lazySource = #"data-src="(https?://[^"]+)""#
    /// Трейлер идёт первым в разметке — его пропускаем.
    static let trailerHost = "youtube"

    // MARK: - Обфускация плейлиста

    /// Вызов плеера на embed-странице: `Cinemar({… "file":"#2…"})`.
    static let playerBlob = #""file":"(#2[^"]+)""#
    /// Размер куска, после которого применяется ротация (`self._ml` в плеере).
    static let chunkLimit = 32
    /// Маркер обфусцированного плейлиста в поле `file`.
    static let blobPrefix = "#2"
}
