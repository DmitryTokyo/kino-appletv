import Foundation

/// Фикстуры — настоящие страницы Kinogo и ответы плеера, снятые 27.11.2026
/// (рецепт — `docs/kinogo.md`). Лежат рядом с тестами и читаются по пути из
/// `#filePath`, поэтому тест-бандл не зависит от ресурсов таргета.
///
/// Обновлять фикстуры — вручную, когда сайт поменяет разметку: сохранить
/// страницу и положить рядом. Живая проверка сети — `tools/kinogo/verify.py`,
/// здесь сети нет намеренно.
enum Fixture {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    static func text(_ name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(name))
    }
}
