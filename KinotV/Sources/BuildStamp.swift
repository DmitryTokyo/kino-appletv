import Foundation

/// Номер сборки из `Info.plist`.
///
/// Штамп вида `202612061259-24ba969` ставит `tools/deploy.sh` при сборке:
/// дата, время и коммит. Так видно, что стоит на приставке, и не приходится
/// вспоминать, какой из влитых пул-реквестов туда попал.
enum BuildStamp {
    /// Строка для «Настроек» и для `xcrun devicectl device info apps`:
    /// `1.0 (202612061259-24ba969)`.
    static func text(_ info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// Сборка из Xcode без штампа: номер — `1`.
    static func isStamped(_ info: [String: Any]) -> Bool {
        guard let build = info["CFBundleVersion"] as? String else { return false }
        return build.contains("-")
    }
}
