import SwiftUI

/// Главная — постоянный сайдбар и ряды (#35, #9).
///
/// «Продолжить просмотр» наполняется из `WatchedStore`, «Новинки кино» — из
/// источника (`ListingFeed`); «Хочу посмотреть» и «Обновления сериалов» —
/// пока заглушки. Разделы «Новинки», «Фильмы», «Сериалы» и «Подборки»
/// открываются из сайдбара; у новинок ещё и «Все ›» у ряда.
struct HomeView: View {
    /// Фильм, открытый с карточки продолжения или постера новинок.
    @State private var details: Movie?

    /// Открытый раздел. Разделы переключаются состоянием, а не push: сайдбар
    /// остаётся на месте, карточка фильма открывается поверх него (#9).
    @State private var section: HomeSection = .home

    /// Подборка, открытая из сетки. Пока она есть, «Подборки» показывают её
    /// ленту, Menu возвращает к сетке.
    @State private var collection: CatalogCollection?

    /// Фокус, который стрелки переводят руками: вправо из сайдбара — на первую
    /// карточку, вверх с неё — на поиск. Остальное решает движок фокуса.
    @FocusState private var focus: HomeFocus?

    @ObservedObject private var watched = WatchedStore.shared

    /// Лента новинок одна на ряд и раздел: первый запрос уходит при открытии
    /// главной и кормит оба входа.
    @StateObject private var novelties = ListingFeed {
        SourceRegistry.make(ConfigStore.shared)
    }

    /// Лента фильмов — на раздел из сайдбара. Ряда на главной у неё нет: первая
    /// страница `/filmy/` — те же карточки, что у новинок, и ряд повторял бы
    /// соседний. Запрос уходит при открытии раздела, а не с главной.
    @StateObject private var films = ListingFeed(sectionID: "films") {
        SourceRegistry.make(ConfigStore.shared)
    }

    /// Лента сериалов — тоже только для раздела из сайдбара: ряд на главной
    /// «Обновления сериалов» пока заглушка каркаса.
    @StateObject private var serials = ListingFeed(sectionID: "serials") {
        SourceRegistry.make(ConfigStore.shared)
    }

    /// Список подборок и лента открытой подборки. Лента одна на все подборки:
    /// при выборе плашки она переезжает на новый раздел и грузит первую
    /// страницу заново, как при смене фильтра.
    @StateObject private var collectionList = CollectionsFeed {
        SourceRegistry.make(ConfigStore.shared)
    }

    @StateObject private var collectionListing = ListingFeed {
        SourceRegistry.make(ConfigStore.shared)
    }

    /// Есть ли «Продолжить просмотр»: если ряд пуст, верхним становится
    /// «Хочу посмотреть», и вход из сайдбара ведёт уже на его карточку.
    private var hasContinue: Bool { !watched.list.inProgress.isEmpty }

    /// Menu: из ленты подборки — к сетке подборок, из раздела — на главную.
    private func exit() {
        guard section == .collections, collection != nil else {
            section = .home
            return
        }
        collection = nil
        focus = .sectionFirst
    }

    /// Открыть ленту подборки: новый раздел для ленты и фокус на первый постер.
    private func open(_ item: CatalogCollection) {
        collection = item
        collectionListing.open(item.section)
        focus = .sectionFirst
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                Sidebar(current: section, focus: $focus) {
                    section = $0
                    // Вход в «Подборки» всегда с сетки: пункт меню — начало
                    // раздела, а не возврат к прошлой подборке.
                    collection = nil
                }

                content
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            // Menu в разделе возвращает на главную, из ленты подборки — к
            // сетке подборок; на самой главной обработчика нет, и Menu
            // по-прежнему закрывает апку.
            .modifier(ExitToHome(enabled: section != .home, action: exit))
            .task { novelties.loadFirstIfNeeded() }
            .navigationDestination(item: $details) { movie in
                DetailView(
                    movie: movie,
                    source: SourceRegistry.make(ConfigStore.shared)
                        .first { $0.name == movie.sourceName }
                )
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar

            switch section {
            case .home:
                rows
            case .novelties:
                ListingView(title: "Новинки", feed: novelties, focus: $focus) { details = $0 }
            case .films:
                ListingView(title: "Фильмы", feed: films, focus: $focus) { details = $0 }
            case .serials:
                ListingView(title: "Сериалы", feed: serials, focus: $focus) { details = $0 }
            case .collections:
                if let collection {
                    ListingView(title: collection.title, feed: collectionListing, focus: $focus) {
                        details = $0
                    }
                } else {
                    CollectionsView(feed: collectionList, focus: $focus, onOpen: open)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Верхняя строка контента: единственный живой элемент — поиск.
    private var topBar: some View {
        HStack(spacing: 16) {
            Spacer(minLength: 0)

            NavigationLink {
                SearchView()
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(Theme.Text.title)
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.roundedRectangle)
            .controlSize(.large)
            .accessibilityLabel("Поиск")
            .focused($focus, equals: .search)
            // Вниз с поиска — на первую карточку открытого раздела, а не на
            // «Все» первого ряда: туда фокус попадёт по пути «вверх — вниз».
            .onMoveCommand { direction in
                if direction == .down {
                    focus = section == .home ? .firstCard : .sectionFirst
                }
            }
        }
        .padding(.horizontal, Theme.Metrics.contentPadding)
        .padding(.top, 40)
    }

    /// Ряды главной. «Продолжить просмотр» — из списка просмотренного,
    /// «Новинки кино» — из источника, два ряда пока заглушки.
    private var rows: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metrics.rowSpacing) {
                ContinueRow(focus: $focus) { details = $0 }
                SkeletonRow(
                    title: "Хочу посмотреть", poster: true, count: 4,
                    isTopRow: !hasContinue, focus: $focus
                )
                SkeletonRow(
                    title: "Обновления сериалов", poster: true, count: 4,
                    isTopRow: false, focus: $focus
                )

                if !novelties.movies.isEmpty {
                    NoveltyRow(
                        movies: Array(novelties.movies.prefix(4)),
                        onOpen: { details = $0 },
                        onAll: {
                            section = .novelties
                            // Фокус ушёл вместе с нажатой ссылкой: ставим его
                            // на первый постер открытого раздела, иначе он
                            // падает на пункт сайдбара. Ждём следующего круга
                            // отрисовки: в момент смены раздела постера ещё нет.
                            Task { @MainActor in focus = .sectionFirst }
                        }
                    )
                }
            }
            .padding(.horizontal, Theme.Metrics.contentPadding)
            .padding(.top, 24)
            .padding(.bottom, 60)
        }
    }
}

/// Раздел главной. Пункты сайдбара, которым раздела ещё нет, остаются
/// мёртвыми кнопками — как в каркасе #35.
private enum HomeSection: Hashable {
    case home
    case novelties
    case films
    case serials
    case collections
}

/// Menu в разделе главной: возврат на «Главную» вместо выхода из апки.
/// Обработчик висит только у открытого раздела — на главной Menu штатный.
private struct ExitToHome: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.onExitCommand(perform: action)
        } else {
            content
        }
    }
}

/// Постоянный сайдбар: логотип, разделы и «Моя коллекция» (#9).
///
/// Пункты — кнопки: фокус обязан ходить по меню стрелками. Открываются только
/// «Главная», «Фильмы», «Сериалы», «Подборки» и «Новинки», остальные ждут
/// своих задач; подсвечен текущий раздел.
///
/// Свайп вправо любого пункта ведёт в контент, а не на поиск: поиск стоит на
/// одной высоте с меню, и геометрически движок выбирает его (issue #52).
private struct Sidebar: View {
    let current: HomeSection
    var focus: FocusState<HomeFocus?>.Binding
    let onSelect: (HomeSection) -> Void

    /// Две группы: разделы каталога и «Моя коллекция».
    private let sections = [
        ["Главная", "Фильмы", "Сериалы", "Подборки", "Топ", "Новинки"],
        ["Смотрю сейчас", "Хочу посмотреть", "Просмотрено"],
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("CINEMA")
                .font(Theme.Text.logo)
                .foregroundStyle(Theme.Palette.accent)
                .padding(.horizontal, 18)
                .padding(.bottom, 26)

            ForEach(Array(sections.enumerated()), id: \.offset) { group in
                if group.offset > 0 { divider }

                ForEach(group.element, id: \.self) { title in
                    let target = homeSection(for: title)
                    SidebarItem(
                        title: title,
                        isCurrent: target == current,
                        // Вправо из любого пункта — на первую карточку
                        // открытого раздела, а не на несуществующий экран
                        // пункта, у которого раздела ещё нет.
                        focusTarget: current == .home ? .firstCard : .sectionFirst,
                        focus: focus
                    ) {
                        if let target { onSelect(target) }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 48)
        .padding(.bottom, 40)
        .frame(width: Theme.Metrics.sidebarWidth, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        // Колонка красится до краёв экрана: иначе над ней остаётся полоса фона.
        .background { Theme.Palette.sidebar.ignoresSafeArea() }
        // Одна секция на всё меню: стрелки ходят по пунктам, а не прыгают
        // через разделитель в соседний ряд контента.
        .focusSection()
    }

    /// Пункты, у которых уже есть экран. Остальные — мёртвые кнопки каркаса.
    private func homeSection(for title: String) -> HomeSection? {
        switch title {
        case "Главная": .home
        case "Фильмы": .films
        case "Сериалы": .serials
        case "Подборки": .collections
        case "Новинки": .novelties
        default: nil
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.Palette.hairline)
            .frame(height: 1)
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
    }
}

/// Пункт меню: фокус, подсветка текущего раздела и действие.
private struct SidebarItem: View {
    let title: String
    let isCurrent: Bool
    /// Куда ведёт стрелка вправо: первая карточка открытого раздела.
    let focusTarget: HomeFocus
    var focus: FocusState<HomeFocus?>.Binding
    let action: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Text.menuItem)
                .lineLimit(1)
                .foregroundStyle(isCurrent ? Theme.Palette.textOnActive : Theme.Palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(plate, in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                        .strokeBorder(Theme.Palette.focusRing, lineWidth: Theme.Metrics.focusRing)
                        .opacity(focused ? 1 : 0)
                }
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
        .focused($focused)
        .onMoveCommand { direction in
            if direction == .right { focus.wrappedValue = focusTarget }
        }
    }

    /// Текущий раздел стоит на акцентной плашке, фокус — на серой.
    private var plate: Color {
        if isCurrent { return Theme.Palette.accent }
        return focused ? Theme.Palette.surfaceFocused : .clear
    }
}

/// Ряд каркаса: заголовок, «Все ›» и серые плашки вместо фильмов.
private struct SkeletonRow: View {
    let title: String
    /// Карточки 16:9 у «Продолжить просмотр», постеры 2:3 у остальных рядов.
    let poster: Bool
    let count: Int
    /// Верхний ряд без «Продолжить просмотр»: его карточки — вход в контент.
    let isTopRow: Bool
    var focus: FocusState<HomeFocus?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                Text(title)
                    .font(Theme.Text.sectionTitle)
                    .lineLimit(1)

                Spacer(minLength: 0)

                AllLink(action: {})
            }
            // Как у настоящего ряда: «Все» — над последней плашкой.
            .frame(width: cardsWidth, alignment: .leading)

            HStack(spacing: Theme.Metrics.cardSpacing) {
                ForEach(0..<count, id: \.self) { index in
                    SkeletonCard(
                        poster: poster,
                        tag: isTopRow && index == 0 ? .firstCard : nil,
                        redirectsUp: isTopRow,
                        focus: focus
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    /// Ширина ряда плашек: по ней выравнивается «Все» в заголовке.
    private var cardsWidth: CGFloat {
        CGFloat(count) * SkeletonCard.posterWidth
            + CGFloat(max(count - 1, 0)) * Theme.Metrics.cardSpacing
    }
}

/// Серая плашка вместо постера или карточки. Фокус и нажатие есть, действия нет.
private struct SkeletonCard: View {
    /// 16:9 по ширине карточки «Продолжить просмотр» (потолок из #9).
    static let cardWidth: CGFloat = 420
    static let cardHeight: CGFloat = 236
    /// Постер 2:3 — как у настоящей карточки, чтобы ряд читался рядами.
    static let posterWidth: CGFloat = 260
    static let posterHeight: CGFloat = 390

    let poster: Bool
    /// Метка главной у первой карточки верхнего ряда.
    let tag: HomeFocus?
    /// Верхний ряд: стрелка вверх с карточки ведёт на поиск.
    let redirectsUp: Bool
    var focus: FocusState<HomeFocus?>.Binding

    @FocusState private var focused: Bool

    private var isFocused: Bool {
        tag.map { focus.wrappedValue == $0 } ?? focused
    }

    private var width: CGFloat { poster ? Self.posterWidth : Self.cardWidth }
    private var height: CGFloat { poster ? Self.posterHeight : Self.cardHeight }

    var body: some View {
        Group {
            if let tag {
                plate.focused(focus, equals: tag)
            } else {
                plate.focused($focused)
            }
        }
        .onMoveCommand(perform: upToSearch)
    }

    /// С верхнего ряда поиск вверху справа не сосед по геометрии — ведём руками.
    private func upToSearch(_ direction: MoveCommandDirection) {
        if redirectsUp, direction == .up { focus.wrappedValue = .search }
    }

    private var plate: some View {
        Button {
            // Каркас: карточки без данных, открывать нечего.
        } label: {
            RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                .fill(Theme.Palette.surface)
                .frame(width: width, height: height)
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                        .strokeBorder(Theme.Palette.focusRing, lineWidth: Theme.Metrics.focusRing)
                        .opacity(isFocused ? 1 : 0)
                }
                .scaleEffect(isFocused ? Theme.Metrics.focusScale : 1)
                .shadow(color: Theme.Palette.shadow, radius: isFocused ? 18 : 8, y: isFocused ? 10 : 5)
                .animation(.easeOut(duration: 0.15), value: isFocused)
                .zIndex(isFocused ? 1 : 0)
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
        .frame(width: width)
    }
}
