import SwiftUI

@main
struct KinotVApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView()
                // Синхронизация списка с Gist: подписка на изменения плюс
                // первый обмен. Токена нет — остаётся локальный список.
                .task { WatchSync.shared.start() }
        }
    }
}
