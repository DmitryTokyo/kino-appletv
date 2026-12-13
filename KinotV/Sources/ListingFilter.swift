import Foundation

/// Одно значение фильтра: id сайта и подпись для интерфейса.
struct FilterValue: Hashable, Identifiable {
    let id: Int
    let title: String
}

/// Группа фильтра — «Год», «Жанр», «Подборки», «Страна».
///
/// `key` — имя поля в cookie сайта: `y`, `g`, `p`, `c`. Наборы значений сайт
/// печатает в странице (`window.__XSORT__`), поэтому списки жанров и стран не
/// лежат в коде: сайт поменял справочник — поменялся и интерфейс.
struct FilterGroup: Hashable, Identifiable {
    let key: String
    let title: String
    let values: [FilterValue]
    /// У жанра выбранные значения можно складывать как «И» (фантастическая
    /// комедия) или «ИЛИ» (или фантастика, или комедия). У года, страны и
    /// подборок выбора нет — там всегда «ИЛИ».
    let combineSelect: Bool
    /// Как сайт считает значения по умолчанию: у жанра — «И».
    let combinedByDefault: Bool

    var id: String { key }

    func value(for id: Int) -> FilterValue? {
        values.first { $0.id == id }
    }
}

/// Фильтры страницы в том виде, в каком их отдал сайт: из чего выбирать, что
/// уже применено и к какой странице это относится.
struct FilterCatalog: Hashable {
    /// `cat__v1new` — без него сайт молча игнорирует cookie и отдаёт
    /// нефильтрованную выдачу.
    let pageID: String
    let sort: String
    let groups: [FilterGroup]
    /// Применённые значения: `y → {118}`. Читаем из ответа, а не из своего
    /// состояния: сервер — единственный, кто знает, что действительно фильтрует.
    let applied: [String: Set<Int>]

    /// Поля, которые показывает апка, по порядку. Перевода и качества нет:
    /// они не помогают выбрать фильм, а строку фильтров раздувают.
    static let supportedFields = ["y", "g", "p", "c"]

    /// Разбор `window.__XSORT__ = {…}` из страницы раздела. `nil` — страница
    /// без этого объекта (заглушка Cloudflare, другая разметка).
    static func parse(_ html: String) -> FilterCatalog? {
        guard let json = scriptJSON(html),
              let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let pageID = root["page_id"] as? String,
              let fields = root["filter"] as? [String: Any] else {
            return nil
        }

        var groups: [FilterGroup] = []
        var applied: [String: Set<Int>] = [:]

        for key in supportedFields {
            guard let field = fields[key] as? [String: Any],
                  let rawValues = field["values"] as? [[String: Any]] else { continue }
            let values = rawValues.compactMap { item -> FilterValue? in
                guard let id = item["id"] as? Int,
                      let title = item["value"] as? String else { return nil }
                return FilterValue(id: id, title: KinogoExtractor.decodeHTMLEntities(title))
            }
            guard !values.isEmpty else { continue }
            groups.append(FilterGroup(
                key: key,
                title: KinogoExtractor.decodeHTMLEntities(
                    field["title"] as? String ?? field["label"] as? String ?? key
                ),
                values: values,
                combineSelect: field["combine_select"] as? Bool ?? false,
                combinedByDefault: field["combined"] as? Bool ?? false
            ))
            let current = (field["current"] as? [Any])?.compactMap { $0 as? Int } ?? []
            if !current.isEmpty {
                applied[key] = Set(current)
            }
        }

        guard !groups.isEmpty else { return nil }
        return FilterCatalog(
            pageID: pageID,
            sort: root["sort"] as? String ?? "date",
            groups: groups,
            applied: applied
        )
    }

    /// Тело объекта `window.__XSORT__`: ищем открывающую скобку после имени и
    /// считаем вложенность, пропуская строки. Так не нужно угадывать, где
    /// кончается JSON: значений в нём сотни, и регулярка по ним ломается.
    private static func scriptJSON(_ html: String) -> String? {
        guard let marker = html.range(of: KinogoRecipe.xsortScript),
              let start = html.range(of: "{", range: marker.upperBound..<html.endIndex) else {
            return nil
        }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start.lowerBound

        while index < html.endIndex {
            let char = html[index]
            if inString {
                if escaped {
                    escaped = false
                } else if char == "\\" {
                    escaped = true
                } else if char == "\"" {
                    inString = false
                }
            } else if char == "\"" {
                inString = true
            } else if char == "{" {
                depth += 1
            } else if char == "}" {
                depth -= 1
                if depth == 0 {
                    return String(html[start.lowerBound...index])
                }
            }
            index = html.index(after: index)
        }
        return nil
    }
}

/// Выбор человека: что уйдёт в cookie `xsort`.
///
/// Живёт в ленте, а не в настройках: это текущее состояние раздела. `pageID`
/// и `sort` приходят из каталога страницы — без `pageID` сайт не применяет
/// cookie, поэтому фильтр нельзя собрать до первого ответа.
struct ListingFilter: Equatable {
    var pageID: String
    var sort: String
    /// `key → выбранные id`.
    var selections: [String: Set<Int>]
    /// Только у групп с «Сочетанием»: `true` — «И», `false` — «ИЛИ».
    var combined: [String: Bool]
    /// Порядок полей в cookie — как на странице, чтобы её можно было прочитать.
    var order: [String]

    init(catalog: FilterCatalog) {
        pageID = catalog.pageID
        sort = catalog.sort
        selections = catalog.applied
        order = catalog.groups.map(\.key)
        combined = Dictionary(uniqueKeysWithValues: catalog.groups
            .filter(\.combineSelect)
            .map { ($0.key, $0.combinedByDefault) })
    }

    /// Ничего не выбрано — cookie не нужна, страница отдаёт обычную выдачу.
    var isEmpty: Bool {
        selections.values.allSatisfy(\.isEmpty)
    }

    /// Cookie для запроса: `xsort=cat__v1new|date|y=118/g=%2B5,32`.
    /// `%2B` — это закодированный «+» («И»), `*` — «ИЛИ».
    func cookie() -> String? {
        guard !isEmpty else { return nil }
        var parts: [String] = []
        for key in order {
            guard let ids = selections[key], !ids.isEmpty else { continue }
            var value = ""
            if let and = combined[key] {
                value = and ? "%2B" : "*"
            }
            value += ids.sorted().map(String.init).joined(separator: ",")
            parts.append("\(key)=\(value)")
        }
        return "xsort=\(pageID)|\(sort)|" + parts.joined(separator: "/")
    }
}

/// Ответ страницы раздела: карточки, каталог фильтров и общее число под
/// фильтром (сайт печатает его в `#xsort__count`).
struct ListingPage {
    let movies: [Movie]
    let catalog: FilterCatalog?
    let total: Int?
}
