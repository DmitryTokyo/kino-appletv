import Foundation

extension SourceConfig {
    /// Конфиг для тестов: адреса те же, что в фикстурах Kinogo. Настоящий
    /// конфиг лежит вне git, поэтому тесты собирают его сами.
    static func kinogo(
        baseURL: String = "https://kinogo.ec",
        playerHost: String = "cinemar.cc"
    ) -> SourceConfig {
        SourceConfig(
            id: "kinogo",
            kind: "kinogo",
            name: "Kinogo",
            enabled: true,
            baseURLs: [baseURL],
            playerHosts: [playerHost],
            search: "/?do=search&subaction=search&story={query}",
            playlistAPI: "/api/playlist/load"
        )
    }
}
