import Foundation

extension SourceConfig {
    /// Конфиг для тестов: адреса те же, что в фикстурах Kinogo. Настоящий
    /// конфиг лежит вне git, поэтому тесты собирают его сами.
    static func kinogo(
        baseURL: String = "https://kinogo.ec",
        playerHosts: [String] = ["cinemar.cc", "api.datavex.ws"],
        novelties: String? = "/v1new/",
        noveltiesPage: String? = "/v1new/page/{page}/",
        films: String? = "/filmy/",
        filmsPage: String? = "/filmy/page/{page}/",
        serials: String? = "/serialy/",
        serialsPage: String? = "/serialy/page/{page}/",
        collections: String? = "/podborki.html"
    ) -> SourceConfig {
        SourceConfig(
            id: "kinogo",
            kind: "kinogo",
            name: "Kinogo",
            enabled: true,
            baseURLs: [baseURL],
            playerHosts: playerHosts,
            search: "/?do=search&subaction=search&story={query}",
            playlistAPI: "/api/playlist/load",
            novelties: novelties,
            noveltiesPage: noveltiesPage,
            films: films,
            filmsPage: filmsPage,
            serials: serials,
            serialsPage: serialsPage,
            collections: collections
        )
    }
}
