import Foundation
import Testing

/// Разделы каталога из конфига: «Новинки» и «Фильмы» листает одна лента и одна
/// вьюха, различаются они только путями и `pageID` фильтров. Тесты держат стык
/// конфиг → `CatalogSection`, чтобы второй раздел не зависел от копии кода.
@Suite("Разделы: новинки и фильмы из конфига")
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

    @Test("Раздел фильмов: свой id и подпись")
    func filmsSection() throws {
        let section = try #require(SourceConfig.kinogo().filmsSection)

        #expect(section.id == "films")
        #expect(section.title == "Фильмы")
    }

    @Test("Нет путей фильмов — нет и раздела, новинки остаются")
    func missingFilms() {
        #expect(SourceConfig.kinogo(films: nil, filmsPage: nil).filmsSection == nil)
        #expect(SourceConfig.kinogo(films: nil).filmsSection == nil)
        #expect(SourceConfig.kinogo(films: nil, filmsPage: nil).sections.map(\.id) == ["novelties"])
    }

    @Test("Оба раздела попадают в список в порядке меню")
    func sections() {
        #expect(SourceConfig.kinogo().sections.map(\.id) == ["novelties", "films"])
        #expect(SourceConfig.kinogo().sections.map(\.title) == ["Новинки", "Фильмы"])
    }

    @Test("Старый конфиг из «Настроек» получает адреса фильмов из бандла")
    func overrideGetsFilms() {
        let saved = SourcesConfig(
            version: 1,
            sources: [.kinogo(films: nil, filmsPage: nil)]
        )
        let bundle = SourcesConfig(version: 1, sources: [.kinogo()])

        let merged = saved.fillingMissingListings(from: bundle)

        #expect(merged.sources[0].films == "/filmy/")
        #expect(merged.sources[0].filmsPage == "/filmy/page/{page}/")
    }

    @Test("Свой адрес фильмов в «Настройках» не перезаписывается")
    func overrideKeepsFilms() {
        let saved = SourcesConfig(
            version: 1,
            sources: [.kinogo(films: "/custom/", filmsPage: "/custom/{page}/")]
        )
        let merged = saved.fillingMissingListings(from: SourcesConfig(version: 1, sources: [.kinogo()]))

        #expect(merged.sources[0].films == "/custom/")
        #expect(merged.sources[0].filmsPage == "/custom/{page}/")
    }
}
