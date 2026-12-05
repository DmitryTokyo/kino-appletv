import SwiftUI

/// Главная — постоянный сайдбар и ряды (#35).
///
/// «Продолжить просмотр» наполняется из `WatchedStore`; остальные три ряда —
/// заглушки. Карточка продолжения открывает страницу фильма, поиск в правом
/// верхнем углу тоже живой и открывается поверх главной.
struct HomeView: View {
    /// Фильм, открытый с карточки продолжения.
    @State private var details: Movie?

    /// Фокус, который стрелки переводят руками: вправо из сайдбара — на первую
    /// карточку, вверх с неё — на поиск. Остальное решает движок фокуса.
    @FocusState private var focus: HomeFocus?

    @ObservedObject private var watched = WatchedStore.shared

    /// Есть ли «Продолжить просмотр»: если ряд пуст, верхним становится
    /// «Хочу посмотреть», и вход из сайдбара ведёт уже на его карточку.
    private var hasContinue: Bool { !watched.list.inProgress.isEmpty }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                Sidebar(focus: $focus)

                VStack(alignment: .leading, spacing: 0) {
                    topBar
                    rows
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .background(Theme.Palette.background.ignoresSafeArea())
            .navigationDestination(item: $details) { movie in
                DetailView(
                    movie: movie,
                    source: SourceRegistry.make(ConfigStore.shared)
                        .first { $0.name == movie.sourceName }
                )
            }
        }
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
            // Вниз с поиска — обратно на первую карточку, а не на «Все»
            // первого ряда: туда фокус попадёт по пути «вверх — вниз».
            .onMoveCommand { direction in
                if direction == .down { focus = .firstCard }
            }
        }
        .padding(.horizontal, Theme.Metrics.contentPadding)
        .padding(.top, 40)
    }

    /// Ряды главной. «Продолжить просмотр» — из списка просмотренного,
    /// остальные три пока заглушки: «Хочу посмотреть» постерами 2:3.
    private var rows: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Metrics.rowSpacing) {
                ContinueRow(focus: $focus) { details = $0 }
                SkeletonRow(
                    title: "Хочу посмотреть", poster: true, count: 5,
                    isTopRow: !hasContinue, focus: $focus
                )
                SkeletonRow(
                    title: "Обновления сериалов", poster: true, count: 5,
                    isTopRow: false, focus: $focus
                )
                SkeletonRow(
                    title: "Новинки кино", poster: true, count: 5,
                    isTopRow: false, focus: $focus
                )
            }
            .padding(.horizontal, Theme.Metrics.contentPadding)
            .padding(.top, 24)
            .padding(.bottom, 60)
        }
    }
}

/// Постоянный сайдбар: логотип, разделы и «Моя коллекция» (#9).
///
/// Пункты — кнопки с пустым действием, а не подписи: фокус обязан ходить по
/// меню стрелками уже в каркасе, а какая кнопка сработает — решат задачи
/// разделов. Подсвечена всегда «Главная»: разделы не переключаются.
///
/// Свайп вправо любого пункта ведёт в контент, а не на поиск: поиск стоит на
/// одной высоте с меню, и геометрически движок выбирает его (issue #52).
private struct Sidebar: View {
    var focus: FocusState<HomeFocus?>.Binding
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

            ForEach(Array(sections.enumerated()), id: \.offset) { section in
                if section.offset > 0 { divider }

                ForEach(section.element, id: \.self) { title in
                    SidebarItem(title: title, isCurrent: title == "Главная", focus: focus)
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

    private var divider: some View {
        Rectangle()
            .fill(Theme.Palette.hairline)
            .frame(height: 1)
            .padding(.horizontal, 6)
            .padding(.vertical, 16)
    }
}

/// Пункт меню: мёртвая кнопка с фокусом и подсветкой текущего раздела.
private struct SidebarItem: View {
    let title: String
    let isCurrent: Bool
    var focus: FocusState<HomeFocus?>.Binding

    @FocusState private var focused: Bool

    var body: some View {
        Button {
            // Каркас: нажатие ничего не открывает.
        } label: {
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
            if direction == .right { focus.wrappedValue = .firstCard }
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

                Spacer(minLength: 0)

                AllLink()
            }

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
}

/// «Все ›» у заголовка ряда. В каркасе ничего не открывает.
private struct AllLink: View {
    @FocusState private var focused: Bool

    var body: some View {
        Button {
            // Каркас: «Все» пока некуда вести.
        } label: {
            HStack(spacing: 8) {
                Text("Все")
                Image(systemName: "chevron.right")
                    .font(Theme.Text.caption.weight(.semibold))
            }
            .font(Theme.Text.label)
            .foregroundStyle(focused ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(focused ? Theme.Palette.surfaceFocused : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
        .focused($focused)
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
