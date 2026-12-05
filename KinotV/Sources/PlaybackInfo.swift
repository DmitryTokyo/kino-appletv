import Foundation

/// Что плеер рассказывает о том, что играет: название, серия и озвучка.
///
/// Собирают вызывающие (`DetailView`, `EpisodeView`): они уже знают выбранную
/// озвучку и открытую серию. Плеер за этими данными не ходит — качество и имя
/// плеера приходят к нему из `ResolvedStream` (решение 4 в issue #47).
///
/// Поля необязательные: у прямой ссылки нет ни сезона, ни озвучки, и строки о
/// них в шторке просто не появляются.
struct PlaybackInfo: Hashable {
    /// Название фильма или сериала без года.
    let title: String
    /// Номер сезона — только у сериала.
    var season: Int?
    /// Номер серии — только у сериала.
    var episode: Int?
    /// Название серии со страницы, если источник его знает.
    var episodeTitle: String?
    /// Озвучка, выбранная перед запуском. `nil` — выбора нет (прямая ссылка).
    var audio: String?

    /// Фильм: название и озвучка. Сезона и серии у него нет.
    init(title: String, audio: String? = nil) {
        self.title = title
        self.audio = Self.nonEmpty(audio)
    }

    /// Серия: номер и название серии рядом с номером сезона.
    init(title: String, episode: Episode, audio: String? = nil) {
        self.title = title
        self.season = episode.season
        self.episode = episode.number
        self.episodeTitle = Self.nonEmpty(episode.title)
        self.audio = Self.nonEmpty(audio)
    }

    /// «Сезон 2 · Серия 5» — только у сериала.
    var episodeTag: String? {
        guard let season, let episode else { return nil }
        return "Сезон \(season) · Серия \(episode)"
    }

    /// Строка серии целиком: «Сезон 2 · Серия 5 · The Queen Is Dead».
    /// Её же показывает системная вкладка «Инфо» в описании.
    var episodeLine: String? {
        guard let tag = episodeTag else { return nil }
        guard let episodeTitle else { return tag }
        return "\(tag) · \(episodeTitle)"
    }

    /// Первая строка шторки: «Матрица» у фильма, «Гангстерленд · Сезон 2 ·
    /// Серия 1» у сериала. Название серии сюда не входит — в полосе две
    /// строки, и длинное название серии её раздувает.
    var sheetTitleLine: String {
        guard let episodeTag else { return title }
        return "\(title) · \(episodeTag)"
    }

    /// Вторая строка шторки: «LostFilm · 1080p · cinemar». Пустые поля не
    /// печатаются: у прямой ссылки нет ни озвучки, ни плеера. Качество
    /// приходит из плеера позже и может быть `nil`, пока идёт первый кадр.
    func sheetDetailLine(quality: String?, player: String?) -> String? {
        let parts = [audio, Self.nonEmpty(quality), Self.nonEmpty(player)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func nonEmpty(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }
}
