import Foundation

/// Проверка цепочки источника на Mac: поиск → страница → плеер → HLS.
///
/// Линкуется с настоящими файлами апки (`KinogoExtractor`, `KinogoRecipe`,
/// `SourcesConfig`, `RecipeCheck`, `HTTP`, `VideoSource`), поэтому проверяет
/// именно тот код, который уедет на приставку. Адреса берутся из
/// `config/sources.json` — в скрипте их нет.
///
/// Запуск: `tools/kinogo/probe.swift <запрос> [путь к конфигу]`; обычно через
/// `tools/kinogo/verify.py`, который ещё и проверяет поток в ffprobe.
@main
struct Probe {
    static func main() async {
        let arguments = CommandLine.arguments.dropFirst()
        let query = arguments.first ?? "матрица"
        let configPath = arguments.dropFirst().first
            ?? ProcessInfo.processInfo.environment["KINOTV_SOURCES"]
            ?? "config/sources.json"

        guard let config = SourcesConfig.file(configPath) else {
            fail("конфиг не прочитан: \(configPath)")
        }
        // Поля, которых в конфиге на диске ещё нет (новый раздел добавили в
        // апке), берём из примера — как это делает ConfigStore.
        let example = SourcesConfig.file("config/sources.example.json")
        let source = config.fillingMissingListings(from: example).first(kind: "kinogo")
        guard let source else {
            fail("в конфиге нет включённого источника kinogo: \(configPath)")
        }
        guard let baseURL = source.baseURL else {
            fail("у источника \(source.id) пустой baseURLs")
        }

        let started = Date()
        let report = await RecipeCheck(config: source, baseURL: baseURL).run(query: query)
        for step in report.steps {
            print("\(mark(step.state)) \(step.name) — \(step.detail) (\(step.millis) ms)")
        }
        if let master = report.masterURL {
            print("MASTER=\(master.absoluteString)")
        }
        print(String(format: "итого: %.0f ms", Date().timeIntervalSince(started) * 1000))

        guard report.isOk else {
            fail("упало шагов: \(report.failedSteps.map(\.id).joined(separator: ", "))", code: 3)
        }
        print("OK: цепочка проходит целиком")
    }

    private static func mark(_ state: RecipeStep.State) -> String {
        switch state {
        case .ok: return "✔"
        case .failed: return "✘"
        case .skipped: return "·"
        }
    }

    private static func fail(_ message: String, code: Int32 = 1) -> Never {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(code)
    }
}
