import Combine
import Foundation

/// Один выбор на фильм или сериал: озвучка и субтитры.
///
/// Хранятся имена, а не номера дорожек: у каждой серии свой набор и свой
/// порядок, номер одной серии в другой означал бы другую озвучку. Серия, где
/// такого имени нет, играет дорожку по умолчанию.
struct PlaybackChoice: Codable, Equatable {
    /// Имя озвучки из плейлиста источника.
    var audio: String?
    /// Имя субтитров; `nil` — выключены.
    var subtitles: String?
    /// Плеер источника («cinemar», «datavex»); `nil` — авто, лучший вариант.
    var player: String?
}

/// Документ выбора: ключ — `Movie.id` (адрес страницы).
struct PlaybackChoices: Codable, Equatable {
    var byMovie: [String: PlaybackChoice] = [:]

    func choice(for id: String) -> PlaybackChoice {
        byMovie[id] ?? PlaybackChoice()
    }

    mutating func set(_ choice: PlaybackChoice, for id: String) {
        byMovie[id] = choice
    }

    static func decoded(from data: Data) -> PlaybackChoices? {
        try? JSONDecoder().decode(Self.self, from: data)
    }

    func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }
}

/// Выбор озвучки и субтитров, общий для карточки и экранов серий.
///
/// Живёт в `UserDefaults` одним JSON-документом и дублируется файлом
/// `playback.json` в Documents — как `WatchedStore`: список маленький, а
/// отдельная база дала бы больше кода, чем пользы. Файл нужен, чтобы выбор
/// можно было снять с приставки и посмотреть глазами.
@MainActor
final class PlaybackStore: ObservableObject {
    static let shared = PlaybackStore()

    @Published private(set) var choices: PlaybackChoices

    private let defaults: UserDefaults
    private let mirrorURL: URL?
    private static let key = "playback.choices.v1"

    init(defaults: UserDefaults = .standard, mirrorURL: URL? = PlaybackStore.defaultMirrorURL) {
        self.defaults = defaults
        self.mirrorURL = mirrorURL
        if let data = defaults.data(forKey: Self.key), let saved = PlaybackChoices.decoded(from: data) {
            choices = saved
        } else {
            choices = PlaybackChoices()
        }
    }

    // MARK: - Чтение

    /// Имя выбранной озвучки; `nil` — играет первая у серии.
    func audio(for movie: Movie) -> String? {
        choices.choice(for: movie.id).audio
    }

    /// Имя выбранных субтитров; `nil` — выключены.
    func subtitles(for movie: Movie) -> String? {
        choices.choice(for: movie.id).subtitles
    }

    /// Выбранный плеер источника; `nil` — авто, лучший вариант.
    func player(for movie: Movie) -> String? {
        choices.choice(for: movie.id).player
    }

    // MARK: - Запись

    func setAudio(_ name: String?, for movie: Movie) {
        update(movie.id) { $0.audio = name }
    }

    func setSubtitles(_ name: String?, for movie: Movie) {
        update(movie.id) { $0.subtitles = name }
    }

    func setPlayer(_ name: String?, for movie: Movie) {
        update(movie.id) { $0.player = name }
    }

    func removeAll() {
        apply(PlaybackChoices())
    }

    // MARK: - Где что живёт

    /// Путь к файлу-зеркалу рядом с апкой: удобно снять с приставки.
    nonisolated static var defaultMirrorURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("playback.json")
    }

    private func update(_ id: String, _ change: (inout PlaybackChoice) -> Void) {
        var next = choices
        var choice = next.choice(for: id)
        change(&choice)
        next.set(choice, for: id)
        apply(next)
    }

    private func apply(_ new: PlaybackChoices) {
        guard new != choices else { return }
        choices = new
        if let data = new.encoded() {
            defaults.set(data, forKey: Self.key)
            if let mirrorURL { try? data.write(to: mirrorURL, options: .atomic) }
        }
    }
}
