import Foundation
import Testing

/// Номер дорожки звука: плеер нумерует дорожки мастера, источник — свои имена.
/// Если списки разъехались, номер применять нельзя — лучше дорожка по умолчанию,
/// чем чужая озвучка.
@Suite("Озвучки: номер дорожки для плеера")
struct AudioSelectionTests {
    private func stream(audio: Int?, count: Int?) -> ResolvedStream {
        ResolvedStream(
            url: URL(string: "https://cdn.example/master.m3u8")!,
            headers: [:],
            audio: audio,
            audioCount: count
        )
    }

    @Test("Списки совпали — номер уходит в плеер")
    func matching() {
        #expect(stream(audio: 4, count: 8).audioOption(optionsCount: 8) == 4)
    }

    @Test("Дорожек стало больше или меньше — играет дорожка по умолчанию")
    func mismatch() {
        #expect(stream(audio: 4, count: 8).audioOption(optionsCount: 9) == nil)
        #expect(stream(audio: 4, count: 8).audioOption(optionsCount: 7) == nil)
    }

    @Test("Без выбора и без счёта номера нет")
    func empty() {
        #expect(stream(audio: nil, count: 8).audioOption(optionsCount: 8) == nil)
        #expect(stream(audio: 4, count: nil).audioOption(optionsCount: 4) == nil)
    }
}

/// Тексты ошибок: на экране человек читает причину, а имя кейса — нет.
@Suite("Ошибки источника: что видит человек")
struct KinogoErrorTextTests {
    @Test("Нет потока и пропавшая серия объясняются по-разному")
    func distinct() {
        #expect(KinogoError.playlistNotFound.userMessage.contains("недоступен"))
        #expect(KinogoError.episodeNotFound.userMessage.contains("серия"))
    }

    @Test("У каждой ошибки есть текст, и это не имя кейса")
    func everyCase() {
        let all: [KinogoError] = [
            .malformedURL,
            .playerIframeNotFound,
            .playlistNotFound,
            .playlistEmpty,
            .playlistDecodeFailed,
            .episodeNotFound,
            .apiFailed(502),
            .infoNotFound,
        ]
        for error in all {
            let text = error.userMessage
            #expect(!text.isEmpty)
            #expect(!text.lowercased().contains("notfound"))
            #expect(!text.lowercased().contains("failed"))
            #expect(text.hasSuffix("."))
        }
    }
}
