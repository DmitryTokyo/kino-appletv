import Foundation

/// HDRezka: страница → расшифровка обфусцированных данных плеера → mp4/HLS (voidboost),
/// с выбором качества и озвучки. Декодер НЕ портирован — это заглушка.
///
/// Алгоритм брать здесь:
/// - Swift-клиент для macOS: https://github.com/voidboost/hdrezka-swiftui — переносится почти напрямую
/// - Python API как образец: https://github.com/SuperZombi/HdRezkaApi
///
/// Главный риск — Cloudflare (TLS-отпечаток URLSession):
/// 1. браузерные заголовки (уже есть в HTTP),
/// 2. cookie от челленджа,
/// 3. в крайнем случае — локальный прокси на Mac с curl-impersonate.
final class RezkaSource: VideoSource {
    let name = "Rezka"
    var baseURL = URL(string: "https://rezka.ag")!

    func search(_ query: String) async throws -> [Movie] {
        // TODO(агент): порт поиска + декодера, см. ссылки выше
        throw SourceError.notImplemented
    }

    func resolve(_ movie: Movie) async throws -> ResolvedStream {
        // TODO(агент): здесь decode() из hdrezka-swiftui
        throw SourceError.notImplemented
    }
}

extension SourceError {
    static let notImplemented = SourceError.playerIframeNotFound
}
