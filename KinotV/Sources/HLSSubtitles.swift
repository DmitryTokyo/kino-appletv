import Foundation

/// Субтитры в мастер-плейлисте HLS.
///
/// datavex отдаёт субтитры отдельными `.vtt`, а не дорожками внутри мастера,
/// поэтому AVPlayer их не видит и в системной инфопанели их нет. Прокси
/// (`LocalStreamServer`) добавляет в мастер группу `EXT-X-MEDIA TYPE=SUBTITLES`
/// и отдаёт каждую дорожку как отдельный плейлист с одним сегментом — самим
/// `.vtt`. Дальше выбор работает штатно: `AVMediaSelectionGroup` и меню плеера.
///
/// Здесь только строки — без сокетов и сети, поэтому всё проверяется тестами.
enum HLSSubtitles {
    /// Идентификатор группы в мастере. Один на все дорожки.
    static let groupID = "subs"
    /// Длительность сегмента, когда источник не сказал длительность (фильмы).
    /// Дорожка должна покрывать весь файл, иначе поздние реплики пропадут.
    static let fallbackDuration: Double = 4 * 60 * 60

    /// Мастер с добавленной группой субтитров и ссылкой на неё у каждого варианта.
    ///
    /// `address` получает номер дорожки и возвращает адрес её плейлиста:
    /// так прокси подставляет свой `http://127.0.0.1:…`.
    static func injecting(
        _ master: String,
        tracks: [SubtitleTrack],
        address: (Int) -> String
    ) -> String {
        guard !tracks.isEmpty else { return master }

        let media = tracks.enumerated().map { index, track in
            "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"\(groupID)\","
                + "NAME=\"\(escaped(track.name))\",DEFAULT=NO,AUTOSELECT=NO,FORCED=NO,"
                + "URI=\"\(address(index))\""
        }

        var output: [String] = []
        var inserted = false
        for line in master.components(separatedBy: .newlines) {
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                if !inserted {
                    output.append(contentsOf: media)
                    inserted = true
                }
                output.append(referencingGroup(in: line))
            } else {
                output.append(line)
            }
        }
        // Мастер без вариантов не играет, но группу всё равно оставляем:
        // пусть диагностика видит, что субтитры были.
        if !inserted {
            output.append(contentsOf: media)
        }
        return output.joined(separator: "\n")
    }

    /// Плейлист дорожки: один сегмент — весь файл `.vtt`.
    static func playlist(duration: Double?, address: String) -> String {
        let seconds = max(duration ?? fallbackDuration, 1)
        let target = Int(seconds.rounded(.up))
        return [
            "#EXTM3U",
            "#EXT-X-VERSION:3",
            "#EXT-X-TARGETDURATION:\(target)",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-PLAYLIST-TYPE:VOD",
            "#EXTINF:\(String(format: "%.3f", seconds)),",
            address,
            "#EXT-X-ENDLIST",
        ].joined(separator: "\n")
    }

    /// WebVTT с картой времени: плеер сопоставляет реплики с дорожкой видео.
    /// Без неё HLS-субтитры могут начать отсчёт не с нуля.
    static func timestamped(_ text: String) -> String {
        var vtt = text
        if vtt.hasPrefix("\u{FEFF}") { vtt.removeFirst() }
        guard vtt.hasPrefix("WEBVTT") else { return vtt }
        guard !vtt.contains("X-TIMESTAMP-MAP") else { return vtt }

        if let newline = vtt.firstIndex(of: "\n") {
            let head = vtt[..<newline]
            let tail = vtt[vtt.index(after: newline)...]
            return head + "\nX-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000\n" + tail
        }
        return vtt + "\nX-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000"
    }

    /// Кавычки и переводы строк ломают атрибут `NAME`.
    private static func escaped(_ name: String) -> String {
        name
            .replacingOccurrences(of: "\"", with: "'")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    /// `SUBTITLES="subs"` в строке варианта. Если атрибут уже есть — не дублируем.
    private static func referencingGroup(in line: String) -> String {
        guard !line.contains("SUBTITLES=") else { return line }
        return line + ",SUBTITLES=\"\(groupID)\""
    }
}
