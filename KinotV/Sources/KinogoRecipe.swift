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
    /// Состояние фильтров страницы раздела: `window.__XSORT__ = {…}`.
    static let xsortScript = "window.__XSORT__"
    /// Сколько карточек осталось под фильтром: `<b id="xsort__count">2530</b>`.
    static let listingTotal = #"id="xsort__count">\s*(\d+)"#

    // MARK: - Подборки

    /// Плашка подборки в списке: `<li class="js-collection">`. Делим по тегу
    /// целиком, чтобы имя класса из скрипта не давало пустой блок.
    static let collectionBlock = #"<li class="js-collection""#
    /// Ссылка плашки на страницу подборки: `<a href="…" class="collect-block">`.
    static let collectionLink = #"<a href="([^"]+)" class="collect-block""#
    /// Обложка плашки лежит фоном в стиле: `url('/uploads/mini/podborki/…jpg')`.
    static let collectionCover = #"url\('([^']+)'\)"#
    /// Счётчик карточек на обложке: `<span class="collect-numm">2099</span>`.
    static let collectionCount = #"class="collect-numm">(\d+)"#
    /// Название подборки: `<span class="hyphenate">Netflix</span>`.
    static let collectionTitle = #"class="hyphenate">([^<]+)"#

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

    // MARK: - Расписание сериала на странице

    /// Блок сезона в расписании: `<div class="js-series-season …>`.
    static let seasonBlock = #"class="js-series-season""#
    /// Строка расписания: серия, название, дата.
    static let seasonRow = #"<tr[^>]*><td>([^<]+)</td><td>([^<]*)</td><td>([^<]*)</td>"#
    /// Номер сезона и серии в ячейке: «2 сезон 10 серия» (разделитель — `&nbsp;`).
    static let seasonNumbers = #"(\d+)[^0-9]+сезон[^0-9]+(\d+)[^0-9]+серия"#

    // MARK: - Плеер datavex (пришёл на смену cinemar в ноябре 2026)

    /// Вызов плеера на embed-странице: `<script data-name="mk">makePlayer({…})`.
    ///
    /// Это JS-объект, а не JSON: ключи без кавычек, внутри бывают функции.
    /// Поэтому целиком его не разбираем — берём по кускам (`seasons`, `hls`).
    static let inlinePlayer = #"(?s)<script data-name="mk">(.*?)</script>"#
    static let inlineScript = "data-name=\"mk\""
    /// Сезоны сериала: `<пробелы>seasons: [` — дальше валидный JSON-массив.
    static let inlineSeasons = "seasons: "
    /// Ссылка фильма на мастер-плейлист: `hls: "https://…/master.m3u8?…"`.
    static let inlineStream = #"hls:\s*"(https?://[^"]+)""#
    /// Имена звуковых дорожек: `"audio":{"names":[…]}` у серии и у фильма.
    static let inlineAudio = #""names":\s*(\[[^\]]*\])"#
    /// Субтитры: `"cc":[{"url":"…vtt","name":"…"}]` у серии и у фильма.
    static let inlineSubtitles = #""cc":"#

    // MARK: - Обфускация плейлиста

    /// Вызов плеера на embed-странице: `Cinemar({… "file":"#2…"})`.
    static let playerBlob = #""file":"(#2[^"]+)""#
    /// Размер куска, после которого применяется ротация (`self._ml` в плеере).
    static let chunkLimit = 32
    /// Маркер обфусцированного плейлиста в поле `file`.
    static let blobPrefix = "#2"
}
