import Foundation
import Testing

struct PlaybackDiagnosticsTests {
    @Test("Отчёт сохраняется при зависании и обновляется при возобновлении")
    func updatesExistingReport() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let diagnostics = PlaybackDiagnostics(context: "Извне · Сезон 2 · Серия 5", directory: directory)

        for event in 0...80 { diagnostics.record("request[\(event)]") }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        diagnostics.report("waiting position=2400s")
        for event in 81...161 { diagnostics.record("request[\(event)]") }
        await withCheckedContinuation { continuation in
            diagnostics.report("waiting ended position=2400s") { continuation.resume() }
        }

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files.count == 1)
        let name = try #require(files.first)
        let report = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
        #expect(report.contains("Сезон 2 · Серия 5"))
        #expect(report.contains("waiting ended position=2400s"))
        #expect(report.contains("waiting position=2400s"))
        #expect(report.contains("request[80]"))
        #expect(report.contains("request[161]"))
        #expect(!report.contains("request[0]"))
    }

    @Test("Старые отчёты вытесняются новыми")
    func retainsLatestIncidents() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let diagnostics = PlaybackDiagnostics(context: "Извне", directory: directory)

        for incident in 0...8 {
            await withCheckedContinuation { continuation in
                diagnostics.report("waiting[\(incident)]", now: Date(timeIntervalSince1970: Double(incident))) {
                    continuation.resume()
                }
            }
            diagnostics.endIncident()
        }

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(files.count == 8)
        let oldest = try #require(files.first)
        let report = try String(contentsOf: directory.appendingPathComponent(oldest), encoding: .utf8)
        #expect(report.contains("waiting[1]"))
    }
}
