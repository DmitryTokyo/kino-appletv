import Combine
import Foundation

/// Список просмотренного на приставке.
///
/// Живёт в `UserDefaults` одним JSON-документом: список маленький (сотни
/// записей), а отдельный файл или база дали бы больше кода, чем пользы.
/// Сеть здесь не участвует — стор работает и без интернета, синхронизация
/// (если появится) надстраивается над ним отдельным слоем.
@MainActor
final class WatchedStore: ObservableObject {
    static let shared = WatchedStore()

    @Published private(set) var list: WatchedList

    private let defaults: UserDefaults
    private static let key = "watched.list.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let saved = WatchedList.decoded(from: data) {
            list = saved
        } else {
            list = WatchedList()
        }
    }

    // MARK: - Чтение

    func status(of movie: Movie) -> WatchStatus {
        list.status(of: movie.id)
    }

    func isWatched(_ movie: Movie) -> Bool {
        status(of: movie) == .watched
    }

    func isWatched(_ episode: Episode, of movie: Movie) -> Bool {
        list.isWatched(episode, of: movie.id)
    }

    func isWatched(_ season: Season, of movie: Movie) -> Bool {
        list.isWatched(season, of: movie.id)
    }

    /// С какого сезона открывать карточку: первый недосмотренный.
    func firstUnwatchedSeason(in seasons: [Season], of movie: Movie) -> Season? {
        list.firstUnwatchedSeason(in: seasons, of: movie.id)
    }

    // MARK: - Отметки

    func toggle(_ movie: Movie) {
        var next = list
        next.toggle(WatchedEntry(movie: movie))
        apply(next)
    }

    func markWatched(_ movie: Movie) {
        setProgress(1, for: movie)
    }

    /// Прогресс из плеера: 0…1. Досмотрели — запись становится «просмотрено».
    func setProgress(_ value: Double, for movie: Movie) {
        var next = list
        next.setProgress(value, for: WatchedEntry(movie: movie))
        guard next != list else { return }
        apply(next)
    }

    func unmark(_ movie: Movie) {
        var next = list
        next.remove(movie.id)
        apply(next)
    }

    // MARK: - Сериалы

    /// Переключает одну серию, не открывая её экран.
    func toggle(_ episode: Episode, of movie: Movie, seasons: [Season]) {
        var next = list
        next.toggle(episode, of: WatchedEntry(movie: movie), seasons: seasons)
        guard next != list else { return }
        apply(next)
    }

    /// Ставит или снимает отметки всех серий сезона.
    func setSeason(_ season: Season, watched: Bool, of movie: Movie, seasons: [Season]) {
        var next = list
        next.setSeason(season, watched: watched, of: WatchedEntry(movie: movie), seasons: seasons)
        guard next != list else { return }
        apply(next)
    }

    /// Прогресс серии из плеера: 90% — серия просмотрена, сериал — нет.
    func setProgress(_ value: Double, episode: Episode, of movie: Movie, seasons: [Season]) {
        var next = list
        next.setProgress(value, episode: episode, of: WatchedEntry(movie: movie), seasons: seasons)
        guard next != list else { return }
        apply(next)
    }

    func removeAll() {
        apply(WatchedList())
    }

    /// Замена целиком — для синхронизации и восстановления.
    func replace(with new: WatchedList) {
        apply(new)
    }

    /// Слияние с внешним списком без потери локальных отметок.
    func merge(with other: WatchedList) {
        let merged = WatchedList.merged(list, other)
        guard merged != list else { return }
        apply(merged)
    }

    // MARK: - Где что живёт

    /// Путь к файлу-зеркалу рядом с апкой: удобно снять с приставки для отладки.
    static var mirrorURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("watched.json")
    }

    private func apply(_ new: WatchedList) {
        list = new
        if let data = new.encoded() {
            defaults.set(data, forKey: Self.key)
            if let url = Self.mirrorURL { try? data.write(to: url, options: .atomic) }
        }
    }
}
