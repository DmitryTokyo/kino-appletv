import Foundation

/// Подборка источника: плашка из списка подборок и лента её карточек.
///
/// Плашка на сайте — тег, а не набор фильтров: ссылка ведёт на отдельную
/// страницу `/xfsearch/podborki/<название>/`, страницы листаются как у раздела,
/// а фильтры поверх подборки работают той же cookie `xsort` (`pageID` приходит
/// из ответа — `xfsearch__podborki`). Поэтому подборка — обычный `CatalogSection`
/// с путём из ссылки: лента, фильтры и догрузка у неё те же, что у новинок.
///
/// Путь хранится раскодированным (`URL.path`): `URLComponents` кодирует
/// кириллицу и пробелы сам, а закодированный `%` превратил бы в `%25`.
struct CatalogCollection: Identifiable, Hashable {
    /// Путь страницы подборки на сайте: `/xfsearch/podborki/Marvel/`.
    let path: String
    let title: String
    /// Сколько карточек в подборке: сайт печатает счётчик на плашке.
    let count: Int?
    let coverURL: URL?

    /// Стабильный id в рамках источника — путь: у подборок с одинаковым
    /// названием разметки нет, а путь уникален.
    var id: String { path }

    /// Раздел для ленты подборки: страницы дальше первой — тот же путь с
    /// `page/N/` на конце, как у разделов каталога. Путь всегда со слэшем.
    var section: CatalogSection {
        CatalogSection(
            id: "collection:\(path)",
            title: title,
            firstPage: path,
            pageTemplate: path + "page/{page}/"
        )
    }
}
