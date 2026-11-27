import Foundation

/// Проверка рецепта Kinogo на Mac: запрос → страница → плеер → играбельный HLS.
/// Линкуется с настоящими файлами апки (`KinogoExtractor`, `HTTP`, `VideoSource`),
/// поэтому проверяет именно тот код, который уедет на приставку.
///
/// Запуск — через `tools/kinogo/verify.py`, он же проверяет поток в ffprobe.
@main
struct Probe {
    static func main() async {
        let query = CommandLine.arguments.dropFirst().first ?? "матрица"
        let baseURL = URL(string: "https://kinogo.ec")!
        let extractor = KinogoExtractor()
        let started = Date()

        do {
            let movies = try await extractor.search(query, baseURL: baseURL)
            guard let movie = movies.first else {
                print("FAIL: поиск ничего не нашёл для «\(query)»")
                exit(2)
            }
            print("search: \(movies.count) результатов за \(elapsed(started))")
            print("movie:  \(movie.title) — \(movie.pageURL.absoluteString)")

            let stream = try await extractor.resolve(pageURL: movie.pageURL, baseURL: baseURL)
            print("headers: \(stream.headers)")
            print("URL=\(stream.url.absoluteString)")
            FileHandle.standardError.write(Data("RESOLVED за \(elapsed(started))\n".utf8))
            exit(0)
        } catch {
            print("FAIL: \(error)")
            exit(1)
        }
    }

    static func elapsed(_ date: Date) -> String {
        String(format: "%.0f ms", Date().timeIntervalSince(date) * 1000)
    }
}
