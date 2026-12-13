import Foundation
import Testing

/// Разделы каталога из конфига: «Новинки», «Фильмы» и «Сериалы» листает одна
/// лента и одна вьюха, различаются они только путями и `pageID` фильтров.
/// Тесты держат стык конфиг → `CatalogSection`, чтобы новый раздел не
/// появлялся копией кода.
@Suite("Разделы: новинки, фильмы и сериалы из конфига")
struct SectionsTests {
    private let base = URL(string: "https://kinogo.ec")!

    @Test("Фильмы: первая страница и следующие собираются из шаблонов")
    func filmsURLs() {
        let config = SourceConfig.kinogo()

        #expect(config.filmsURL(base: base, page: 1)?.absoluteString == "https://kinogo.ec/filmy/")
        #expect(
            config.filmsURL(base: base, page: 2)?.absoluteString
                == "https://kinogo.ec/filmy/page/2/"
        )
    }

    @Test("Сериалы: первая страница и следующие собираются из шаблонов")
    func serialsURLs() {
        let config = SourceConfig.kinogo()

        #expect(
            config.serialsURL(base: base, page: 1)?.absoluteString
                == "https://kinogo.ec/serialy/"
        )
        #expect(
            config.serialsURL(base: base, page: 2)?.absoluteString
                == "https://kinogo.ec/serialy/page/2/"
        )
    }

    @Test("Разделы фильмов и сериалов: свой id и подпись")
    func sectionsHaveIdentity() throws {
        let films = try #require(SourceConfig.kinogo().filmsSection)
        let serials = try #require(SourceConfig.kinogo().serialsSection)

        #expect(films.id == "films")
        #expect(films.title == "Фильмы")
        #expect(serials.id == "serials")
        #expect(serials.title == "Сериалы")
    }

    @Test("Нет путей раздела — нет и раздела, остальные остаются")
    func missingPaths() {
        let withoutFilms = SourceConfig.kinogo(films: nil, filmsPage: nil)
        #expect(withoutFilms.filmsSection == nil)
        #expect(SourceConfig.kinogo(films: nil).filmsSection == nil)
        #expect(withoutFilms.sections.map(\.id) == ["novelties", "serials"])

        let withoutSerials = SourceConfig.kinogo(serials: nil, serialsPage: nil)
        #expect(withoutSerials.serialsSection == nil)
        #expect(SourceConfig.kinogo(serials: nil).serialsSection == nil)
        #expect(withoutSerials.sections.map(\.id) == ["novelties", "films"])
    }

    @Test("Все разделы попадают в список в порядке конфига")
    func sections() {
        #expect(SourceConfig.kinogo().sections.map(\.id) == ["novelties", "films", "serials"])
        #expect(SourceConfig.kinogo().sections.map(\.title) == ["Новинки", "Фильмы", "Сериалы"])
    }

    @Test("Старый конфиг из «Настроек» получает адреса разделов из бандла")
    func overrideGetsSections() {
        let saved = SourcesConfig(
            version: 1,
            sources: [.kinogo(films: nil, filmsPage: nil, serials: nil, serialsPage: nil)]
        )
        let bundle = SourcesConfig(version: 1, sources: [.kinogo()])

        let merged = saved.fillingMissingListings(from: bundle)

        #expect(merged.sources[0].films == "/filmy/")
        #expect(merged.sources[0].filmsPage == "/filmy/page/{page}/")
        #expect(merged.sources[0].serials == "/serialy/")
        #expect(merged.sources[0].serialsPage == "/serialy/page/{page}/")
    }

    @Test("Свой адрес раздела в «Настройках» не перезаписывается")
    func overrideKeepsOwnSections() {
        let saved = SourcesConfig(
            version: 1,
            sources: [.kinogo(
                films: "/custom/",
                filmsPage: "/custom/{page}/",
                serials: "/my/",
                serialsPage: "/my/{page}/"
            )]
        )
        let merged = saved.fillingMissingListings(from: SourcesConfig(version: 1, sources: [.kinogo()]))

        #expect(merged.sources[0].films == "/custom/")
        #expect(merged.sources[0].filmsPage == "/custom/{page}/")
        #expect(merged.sources[0].serials == "/my/")
        #expect(merged.sources[0].serialsPage == "/my/{page}/")
    }
}
