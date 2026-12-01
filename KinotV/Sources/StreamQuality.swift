import Foundation

/// Лестница качества в мастер-плейлисте HLS и переписывание адресов.
///
/// AVPlayer сам выбирает вариант по сети и экрану, поэтому на просадке картинка
/// уходит в 480p и ниже, а 1080p может не включиться вовсе: на живом cinemar
/// он поднимался через 17 секунд, через 85 и иногда не за полторы минуты.
/// `highest` оставляет в мастере только верхний класс — с первого кадра играет
/// лучшее, что даёт источник.
///
/// `rewritten` — то же самое, но адрес каждого ресурса задаёт вызывающий:
/// так локальный прокси подставляет свой `http://127.0.0.1:…`.
enum StreamQuality {
    struct Variant: Equatable {
        let width: Int
        let height: Int
        let bandwidth: Int
        let uri: String
    }

    /// Минимальная ширина 720p-класса. Кадр у источника обрезан по высоте
    /// (фильм 2.4:1), поэтому 720p там — 1272×530, а не 1280×720: порог по
    /// ширине с запасом, иначе «720p» выкинуло бы из мастера 1272 и 1258.
    /// Потолок источника ниже порога — играем что есть, а не пустой плейлист.
    static let hdWidth = 1200

    /// Варианты мастера в порядке строк. Строки без `RESOLUTION` пропускаем:
    /// без ширины их не с чем сравнивать.
    static func variants(in master: String) -> [Variant] {
        var result: [Variant] = []
        let lines = master.components(separatedBy: .newlines)
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.hasPrefix("#EXT-X-STREAM-INF:"), index + 1 < lines.count {
                let uri = lines[index + 1].trimmingCharacters(in: .whitespaces)
                if !uri.isEmpty, !uri.hasPrefix("#"), let size = resolution(in: line) {
                    result.append(
                        Variant(
                            width: size.width,
                            height: size.height,
                            bandwidth: bandwidth(in: line),
                            uri: uri
                        )
                    )
                }
                index += 2
                continue
            }
            index += 1
        }
        return result
    }

    /// Мастер только с верхним классом и абсолютными адресами.
    ///
    /// Ниже `minWidth` не спускаемся: источник с потолком 480p отдаёт свои
    /// варианты целиком, лучше 480p, чем пустой плейлист.
    static func highest(_ master: String, minWidth: Int = hdWidth, base: URL) -> String {
        rewritten(master, base: base, minWidth: minWidth) { $0.absoluteString }
    }

    /// Плейлист с адресами, которые выдаёт `address`, и (для мастера) только
    /// с вариантами верхнего класса. `minWidth == nil` — оставить все.
    ///
    /// Сохраняются все `EXT-X-MEDIA` и атрибуты `AUDIO=`: у datavex звук лежит
    /// отдельными дорожками, и без них у варианта не будет ни звука, ни выбора.
    /// Дубли варианта (основной хост и failover) не схлопываются: если один хост
    /// умрёт, второй продолжит играть.
    static func rewritten(
        _ text: String,
        base: URL,
        minWidth: Int?,
        address: (URL) -> String
    ) -> String {
        let floor = minWidth ?? 0
        let widest = variants(in: text).map(\.width).max() ?? 0
        let keepAll = minWidth == nil || widest < floor
        let lines = text.components(separatedBy: .newlines)
        var output: [String] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.hasPrefix("#EXT-X-STREAM-INF:"), index + 1 < lines.count {
                if keepAll || (resolution(in: line)?.width ?? 0) == widest {
                    output.append(rewriteURIs(in: line, base: base, address: address))
                    output.append(addressString(lines[index + 1], base: base, address: address))
                }
                index += 2
                continue
            }
            if line.hasPrefix("#") {
                output.append(rewriteURIs(in: line, base: base, address: address))
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                output.append(line)
            } else {
                // Строка-адрес: сегмент варианта или что-то, что мы не знаем.
                output.append(addressString(line, base: base, address: address))
            }
            index += 1
        }
        return output.joined(separator: "\n")
    }

    /// «1080p» для подписи в плеере: класс считается по ширине, а не по высоте.
    /// Кадр обрезан по высоте, поэтому 1920×800 — это 1080p, а не 800p.
    static func label(forWidth width: Int) -> String {
        switch width {
        case 1600...: return "1080p"
        case 1100...: return "720p"
        case 800...: return "480p"
        case 600...: return "360p"
        default: return "240p"
        }
    }

    // MARK: - Переписывание

    /// Все `URI="…"` в строке — у `EXT-X-MEDIA` и `EXT-X-MAP` их по одному,
    /// правило общее. Замена идёт с конца, чтобы смещения не съезжали.
    private static func rewriteURIs(
        in line: String,
        base: URL,
        address: (URL) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"URI="([^"]+)""#) else { return line }
        let range = NSRange(line.startIndex..., in: line)
        var result = line
        for match in regex.matches(in: line, range: range).reversed() {
            guard let uriRange = Range(match.range(at: 1), in: line),
                  let wholeRange = Range(match.range, in: result) else { continue }
            let uri = addressString(String(line[uriRange]), base: base, address: address)
            result.replaceSubrange(wholeRange, with: "URI=\"\(uri)\"")
        }
        return result
    }

    private static func addressString(
        _ text: String,
        base: URL,
        address: (URL) -> String
    ) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: trimmed, relativeTo: base)?.absoluteURL else { return text }
        return address(url)
    }

    // MARK: - Разбор строк

    private static func resolution(in line: String) -> (width: Int, height: Int)? {
        let numbers = matches(in: line, pattern: #"RESOLUTION=(\d+)x(\d+)"#)
        guard let numbers, numbers.count == 2,
              let width = Int(numbers[0]), let height = Int(numbers[1]) else { return nil }
        return (width, height)
    }

    private static func bandwidth(in line: String) -> Int {
        guard let numbers = matches(in: line, pattern: #"BANDWIDTH=(\d+)"#), let first = numbers.first else { return 0 }
        return Int(first) ?? 0
    }

    private static func matches(in text: String, pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).compactMap { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }
}
