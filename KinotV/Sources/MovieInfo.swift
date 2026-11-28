import Foundation

/// Карточка фильма: метаданные и описание со страницы источника.
///
/// Все поля, кроме названия, необязательные: страницы у клонов Kinogo
/// отличаются, и карточка не должна ломаться из-за одного пропавшего поля.
struct MovieInfo: Hashable {
    var title: String
    /// Оригинальное название — на Kinogo лежит рядом с русским.
    var originalTitle: String?
    var year: Int?
    var countries: [String] = []
    var genres: [String] = []
    /// Готовая подпись вида «1 ч 45 мин».
    var duration: String?
    /// Оценки сайтов-агрегаторов, как их печатает страница: «7.3».
    var kpRating: String?
    var imdbRating: String?
    /// Оценка самого Kinogo: 4.2 из 5 и число голосов.
    var siteRating: Double?
    var votes: Int?
    var description: String?
    /// Полноразмерный постер со страницы фильма (360×540), не миниатюра из выдачи.
    var posterURL: URL?
    var director: String?
    var cast: [String] = []
}

/// «Сердце зверя (2026)» → «Сердце зверя». Год показываем отдельно, в строке метаданных.
func strippingYear(_ title: String) -> String {
    title.replacingOccurrences(of: #"\s*\(\d{4}\)\s*$"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
}
