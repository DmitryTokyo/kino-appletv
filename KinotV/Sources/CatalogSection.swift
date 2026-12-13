import Foundation

/// Раздел каталога источника: «Новинки», «Фильмы», «Боевики».
///
/// Апка не знает, сколько разделов и по каким путям они живут, — это приходит
/// из конфига (`SourceConfig.noveltiesSection`). Лента и фильтры одинаково
/// работают для любого раздела, поэтому раздел — отдельная запись, а не набор
/// параметров у вьюхи: второй раздел добавляется конфигом, без правок ленты.
struct CatalogSection: Hashable, Identifiable {
    /// Идентификатор в апке: «novelties», «films».
    let id: String
    /// Подпись в интерфейсе и в шагах диагностики: «Новинки», «Фильмы».
    let title: String
    /// Первая страница: `/v1new/`.
    let firstPage: String
    /// Следующие страницы с подстановкой: `/v1new/page/{page}/`.
    let pageTemplate: String

    /// Адрес страницы раздела: `page <= 1` — первая.
    func url(base: URL, page: Int) -> URL? {
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.path = page <= 1
            ? firstPage
            : pageTemplate.replacingOccurrences(of: "{page}", with: String(page))
        return components.url
    }
}
