import Foundation

/// Лестница качества в мастер-плейлисте HLS.
///
/// AVPlayer сам выбирает вариант по сети и экрану, поэтому на просадке картинка
/// уходит в 480p и ниже. `floored` оставляет в мастере варианты не ниже 720p:
/// адаптация продолжается, но не проваливается в мусор. У источника, который
/// выше 720p не умеет, мастер возвращается как есть — 720p лучше пустоты.
enum StreamQuality {
    struct Variant: Equatable {
        let width: Int
        let height: Int
        let bandwidth: Int
        let uri: String
    }

    /// Минимальная ширина 720p-класса. Кадр у источника обрезан по высоте
    /// (фильм 2.4:1), поэтому 720p там — 1272×530, а не 1280×720: порог по
    /// ширине с запасом, иначе «720p» выкинуло бы из мастера.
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

    /// Мастер с вариантами не ниже `minWidth` и абсолютными адресами.
    ///
    /// Относительный адрес (`./1080.mp4:hls:manifest.m3u8`) после подмены схемы
    /// поехал бы в схему перехватчика, и AVPlayer просил бы каждый вариант у нас.
    /// С абсолютными он ходит прямо на CDN, а перехват нужен только для мастера.
    ///
    /// Нет ни одного варианта под порог или разбор не сошёлся — возвращаем
    /// исходный текст: играет то, что дал источник.
    static func floored(_ master: String, minWidth: Int = hdWidth, base: URL) -> String {
        let expected = variants(in: master).filter { $0.width >= minWidth }.count
        guard expected > 0 else { return master }

        let lines = master.components(separatedBy: .newlines)
        var output: [String] = []
        var index = 0
        var kept = 0
        while index < lines.count {
            let line = lines[index]
            if line.hasPrefix("#EXT-X-MEDIA:") {
                output.append(absoluteURIs(in: line, base: base))
                index += 1
                continue
            }
            if line.hasPrefix("#EXT-X-STREAM-INF:"), index + 1 < lines.count {
                if let size = resolution(in: line), size.width >= minWidth {
                    output.append(line)
                    output.append(absolute(lines[index + 1].trimmingCharacters(in: .whitespaces), base: base))
                    kept += 1
                }
                index += 2
                continue
            }
            output.append(line)
            index += 1
        }
        // Разошлось с разбором (например, вариант без URI) — не рискуем плеером.
        guard kept == expected else { return master }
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

    /// Все `URI="…"` в строке — у `EXT-X-MEDIA` их по одному, но правило общее.
    private static func absoluteURIs(in line: String, base: URL) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"URI="([^"]+)""#) else { return line }
        let range = NSRange(line.startIndex..., in: line)
        var result = line
        // С конца, чтобы смещения не съезжали после замены.
        for match in regex.matches(in: line, range: range).reversed() {
            guard let uriRange = Range(match.range(at: 1), in: line),
                  let wholeRange = Range(match.range, in: result) else { continue }
            result.replaceSubrange(wholeRange, with: "URI=\"\(absolute(String(line[uriRange]), base: base))\"")
        }
        return result
    }

    private static func absolute(_ address: String, base: URL) -> String {
        URL(string: address, relativeTo: base)?.absoluteURL.absoluteString ?? address
    }

    private static func matches(in text: String, pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).compactMap { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }
}
