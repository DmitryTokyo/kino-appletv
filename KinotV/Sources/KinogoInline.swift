import Foundation

/// Плеер `datavex`: всё, что нужно для запуска, лежит в самой embed-странице.
///
/// Сменил `cinemar` в ноябре 2026. Прошлый плеер прятал плейлист в
/// обфусцированном поле `file` и отдавал ссылку отдельным POST; этот отдаёт
/// вызов `makePlayer({…})`, где сразу лежат сезоны, серии и их мастера HLS.
/// Плата — размер: у «Во все тяжкие» (5 сезонов, 63 серии) страница 143 КБ.
///
/// `makePlayer` — JS, а не JSON (ключи без кавычек, внутри функции), поэтому
/// объект не декодируется целиком: берём из него три куска — `seasons` (там
/// валидный JSON), `hls` и имена звуковых дорожек.
struct KinogoInline {
    /// Мастер-плейлист фильма. У сериала его нет — потоки лежат в сериях.
    let film: String?
    let seasons: [KinogoSeason]
    /// У фильма — дорожки его мастера, у сериала — объединение по всем сериям.
    /// Выбирать озвучку сериала по этому списку нельзя: у каждой серии свой
    /// набор и свой порядок, см. `KinogoEpisode.audioNames`.
    let audioNames: [String]
    /// Субтитры фильма. У сериала они лежат в сериях: там свой набор у каждой.
    var subtitles: [KinogoSubtitle] = []

    var isSeries: Bool { !seasons.isEmpty }

    func episode(season: Int, number: Int) -> KinogoEpisode? {
        seasons.first { $0.season == season }?
            .episodes.first { Int($0.episode) == number }
    }

    /// `nil` — страница не от этого плеера: у неё нет вызова `makePlayer`.
    static func parse(_ html: String) -> KinogoInline? {
        guard let options = HTTP.firstMatch(in: html, pattern: KinogoRecipe.inlinePlayer, group: 1) else {
            return nil
        }
        let seasons = Self.seasons(in: options)
        let film = seasons.isEmpty
            ? HTTP.firstMatch(in: options, pattern: KinogoRecipe.inlineStream, group: 1)
            : nil
        return KinogoInline(
            film: film,
            seasons: seasons,
            audioNames: seasons.isEmpty
                ? Self.audioNames(in: options)
                : Self.audioNames(from: seasons),
            subtitles: seasons.isEmpty ? Self.subtitles(in: options) : []
        )
    }

    /// Сезоны — единственный кусок `makePlayer`, который оформлен как JSON.
    static func seasons(in options: String) -> [KinogoSeason] {
        guard let json = jsonArray(after: KinogoRecipe.inlineSeasons, in: options) else { return [] }
        return (try? JSONDecoder().decode([KinogoSeason].self, from: Data(json.utf8))) ?? []
    }

    /// Звуковые дорожки мастера идут строками без подписей (`rus0`, `eng7`),
    /// человеческие названия — только здесь, в том же порядке.
    static func audioNames(in options: String) -> [String] {
        guard let json = HTTP.firstMatch(in: options, pattern: KinogoRecipe.inlineAudio, group: 1) else {
            return []
        }
        return (try? JSONDecoder().decode([String].self, from: Data(json.utf8))) ?? []
    }

    /// Объединение озвучек всех серий в порядке сезонов и серий: нужно только
    /// для подписи «сколько дорожек у источника» и старых экранов. Порядок здесь
    /// не совпадает с порядком ни одной серии.
    static func audioNames(from seasons: [KinogoSeason]) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for season in seasons.sorted(by: { $0.season < $1.season }) {
            for episode in season.episodes {
                for name in episode.audioNames where seen.insert(name).inserted {
                    names.append(name)
                }
            }
        }
        return names
    }

    /// Субтитры фильма из вызова `makePlayer`.
    ///
    /// У сериала этот ключ лежит внутри каждой серии, поэтому для фильма
    /// разбираем только когда сезонов нет — иначе поймали бы субтитры
    /// первой серии и выдали их за общий список.
    static func subtitles(in options: String) -> [KinogoSubtitle] {
        guard let json = jsonArray(after: KinogoRecipe.inlineSubtitles, in: options) else {
            return []
        }
        return (try? JSONDecoder().decode([KinogoSubtitle].self, from: Data(json.utf8))) ?? []
    }

    /// Объединение имён субтитров всех серий в порядке сезонов и серий:
    /// у каждой серии свой набор, на карточке показываем общий выбор.
    ///
    /// Имена сравниваются без номера позиции (`- 1`, `- 4`): у источника это
    /// место дорожки в списке серии, а не название. Иначе одна и та же русская
    /// дорожка в каждой серии называлась бы по-своему, и выбор на весь сериал
    /// не совпал бы ни с чем.
    static func subtitles(from seasons: [KinogoSeason]) -> [KinogoSubtitle] {
        var seen = Set<String>()
        var result: [KinogoSubtitle] = []
        for season in seasons.sorted(by: { $0.season < $1.season }) {
            let episodes = season.episodes.sorted {
                (Int($0.episode) ?? 0) < (Int($1.episode) ?? 0)
            }
            for episode in episodes {
                for subtitle in episode.subtitles {
                    let title = KinogoExtractor.subtitleTitle(subtitle.name)
                    guard seen.insert(title).inserted else { continue }
                    result.append(KinogoSubtitle(url: subtitle.url, name: title))
                }
            }
        }
        return result
    }

    // MARK: - Кусок JS-объекта

    /// Срез от `[` после ключа до парной `]`: скобки внутри строк не считаются.
    ///
    /// Нужен потому, что регуляркой массив объектов не вырезать, а разбирать
    /// весь JS-объект — свой парсер ради трёх полей.
    static func jsonArray(after key: String, in text: String) -> String? {
        guard let keyRange = text.range(of: key) else { return nil }
        let rest = text[keyRange.upperBound...]
        guard let start = rest.firstIndex(of: "[") else { return nil }

        var depth = 0
        var isString = false
        var isEscaped = false
        var index = start
        while index < rest.endIndex {
            let char = rest[index]
            if isString {
                if isEscaped {
                    isEscaped = false
                } else if char == #"\"# {
                    isEscaped = true
                } else if char == #"""# {
                    isString = false
                }
            } else if char == #"""# {
                isString = true
            } else if char == "[" {
                depth += 1
            } else if char == "]" {
                depth -= 1
                if depth == 0 { return String(rest[start...index]) }
            }
            index = rest.index(after: index)
        }
        return nil
    }
}

/// Сезон в плейлисте плеера. Порядок сезонов там произвольный (у «Во все
/// тяжкие» приходит `[1, 4, 3, 5, 2]`) — сортирует экстрактор.
struct KinogoSeason: Decodable {
    let season: Int
    let episodes: [KinogoEpisode]
}

/// Серия в плейлисте плеера. `episode` — строка («1»), `id` — номер в базе
/// плеера, `duration` — секунды. Названия серии здесь нет.
struct KinogoEpisode: Decodable {
    let episode: String
    let id: Int?
    let hls: String?
    let duration: Double?
    /// Озвучки именно этой серии: набор и порядок у серий разные, поэтому
    /// выбирать дорожку «номером в общем списке» нельзя.
    var audio: KinogoAudio? = nil
    /// Субтитры именно этой серии: имена и адреса WebVTT. Токен в адресе
    /// живёт около часа, поэтому ссылку берём заново в `resolve()`.
    var cc: [KinogoSubtitle]? = nil

    var audioNames: [String] { audio?.names ?? [] }
    var subtitles: [KinogoSubtitle] { cc ?? [] }
}

/// Субтитр из плейлиста datavex: `{"url":"…vtt","name":"Рус. полные - 1"}`.
struct KinogoSubtitle: Decodable, Hashable {
    let url: String
    let name: String
}

/// Дорожки звука серии. `names` — человеческие названия в порядке мастер-плейлиста;
/// `order` — карта в номера дорожек мастера, сейчас всегда `[0, 1, 2, …]`.
struct KinogoAudio: Decodable {
    let names: [String]
    let order: [Int]?
}
