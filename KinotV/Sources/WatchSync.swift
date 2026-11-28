import Combine
import Foundation

/// Синхронизация списка просмотренного с приватным Gist.
///
/// Порядок: на старте читаем гист и сливаем его с локальным списком, дальше
/// каждое изменение уходит в гист с задержкой — пачка отметок подряд
/// превращается в один PATCH. Нет сети или гиста — список продолжает жить
/// локально, экран «Просмотрено» показывает причину.
@MainActor
final class WatchSync: ObservableObject {
    static let shared = WatchSync()

    enum State: Equatable {
        /// Токена нет — синхронизация выключена, всё работает локально.
        case off
        case syncing
        case synced(Date)
        case failed(String)
    }

    @Published private(set) var state: State = .off

    private var gistID: String?
    private var client: GistClient?
    private var store: WatchedStore?
    private var watcher: AnyCancellable?

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private init() {}

    /// Вызывается один раз при запуске апки: подписка и первый обмен.
    func start(store: WatchedStore = .shared) {
        guard self.store == nil else { return }
        self.store = store
        guard let config = SyncConfig.bundled() else {
            state = .off
            return
        }
        client = GistClient(config: config)
        // Текущее значение цикла не нужно — на старте идёт отдельный refresh().
        watcher = store.$list
            .dropFirst()
            .removeDuplicates()
            .debounce(for: .seconds(1.5), scheduler: RunLoop.main)
            .sink { [weak self] list in
                Task { await self?.push(list) }
            }
        Task { await refresh() }
    }

    /// Прочитать гист и слить с локальным списком.
    func refresh() async {
        guard let client, let store else { return }
        state = .syncing
        do {
            if gistID == nil {
                gistID = try await client.findGist()
            }
            if let id = gistID {
                let remote = try await client.read(gistID: id)
                store.merge(with: remote)
            } else {
                gistID = try await client.create(store.list)
            }
            state = .synced(Date())
        } catch {
            state = .failed("\(error)")
        }
    }

    /// Подпись для UI: коротко, по-русски, с причиной при ошибке.
    var statusText: String {
        switch state {
        case .off: "Gist не настроен — список только на приставке"
        case .syncing: "Синхронизирую…"
        case let .synced(date): "Сохранено в Gist в \(Self.time.string(from: date))"
        case let .failed(reason): "Gist: \(reason)"
        }
    }

    private func push(_ list: WatchedList) async {
        guard let client else { return }
        do {
            if let gistID {
                try await client.update(gistID: gistID, list: list)
            } else {
                gistID = try await client.create(list)
            }
            state = .synced(Date())
        } catch {
            state = .failed("\(error)")
        }
    }
}
