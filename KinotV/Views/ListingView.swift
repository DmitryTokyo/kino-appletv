import SwiftUI

/// Раздел каталога: сетка постеров, строка фильтров и догрузка по фокусу.
///
/// Одна вьюха на любой раздел: ей передают заголовок и ленту, а пути и фильтры
/// приходят из источника. Так второй раздел (фильмы, жанры) открывается новой
/// записью в конфиге, а не копией экрана.
///
/// Подпись под фильтрами показывает полное название постера в фокусе — как в
/// поиске. Догрузка идёт по фокусу на последнюю строку, а не по `onAppear`:
/// 10 карточек — это два ряда, они все видны сразу, и сторожевой элемент ушёл
/// бы в бесконечную предзагрузку. Ошибка не стирает уже показанное.
struct ListingView: View {
    let title: String
    @ObservedObject var feed: ListingFeed
    /// Общий фокус главной: у первого постера своя точка входа из сайдбара.
    var focus: FocusState<HomeFocus?>.Binding
    /// Постер нажали: главная открывает карточку фильма.
    let onOpen: (Movie) -> Void

    @ObservedObject private var watched = WatchedStore.shared
    @FocusState private var focusedID: String?
    /// Фокус на чипах фильтров. Ключ — группа: «y», «g»…
    @FocusState private var filterFocus: String?
    /// Открытая панель значений. `nil` — панели нет.
    @State private var editing: FilterGroup?

    /// 4 постера 260×390 в ряд: от 1920 остаются безопасные поля по 60,
    /// сайдбар 300 и поля контента 120 — 1380. 4·260 + 3·32 = 1136 влезает,
    /// пятый ряд (1428) уже залезает в правое поле.
    private static let columnCount = 4
    private let columns = Array(
        repeating: GridItem(.fixed(PosterButton.width), spacing: Theme.Metrics.cardSpacing, alignment: .top),
        count: columnCount
    )

    var body: some View {
        ZStack {
            content
                .disabled(editing != nil)

            if let group = editing {
                FilterSheet(
                    group: group,
                    initial: feed.selection(for: group.key),
                    combined: feed.combined(for: group),
                    onApply: { ids, combined in
                        feed.apply(ids, for: group.key, combined: combined)
                        closeSheet()
                    },
                    onClose: { closeSheet() }
                )
            }
        }
        .onChange(of: activeID) { _, id in prefetch(id) }
        .task { feed.loadFirstIfNeeded() }
    }

    /// Закрывает панель и возвращает фокус на чип, который её открыл: пока
    /// панель висит, контент с фильтрами отключён (`disabled`), и движок
    /// фокуса при закрытии уводит его на пункт сайдбара. Ждём следующего
    /// круга отрисовки — тогда строка фильтров снова включена.
    private func closeSheet() {
        guard let key = editing?.key else { return }
        editing = nil
        filterFocus = nil
        DispatchQueue.main.async { filterFocus = key }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let catalog = feed.catalog, !catalog.groups.isEmpty {
                FilterBar(
                    groups: catalog.groups,
                    selection: feed.selection(for:),
                    hasFilter: feed.hasFilter,
                    focus: $filterFocus,
                    onEdit: { editing = $0 },
                    onReset: { feed.resetFilters() },
                    onUp: { focus.wrappedValue = .search }
                )
            }
            caption

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Metrics.rowSpacing) {
                        ForEach(Array(feed.movies.enumerated()), id: \.element.id) { index, movie in
                            cell(movie, index: index)
                        }
                    }

                    footer
                }
                .padding(.horizontal, Theme.Metrics.contentPadding)
                .padding(.vertical, 12)
            }
            .focusSection()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 24) {
            Text(title)
                .font(Theme.Text.screenTitle)

            Spacer(minLength: 0)

            if feed.hasFilter, let total = feed.total {
                Text("Найдено: \(total)")
                    .font(Theme.Text.label)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .padding(.horizontal, Theme.Metrics.contentPadding)
        .padding(.top, 4)
    }

    /// Строка есть всегда, чтобы сетка не прыгала при появлении фокуса.
    private var caption: some View {
        Text(activeID.flatMap(movie(for:)).map(label(for:)) ?? " ")
            .font(Theme.Text.label)
            .foregroundStyle(Theme.Palette.textSecondary)
            .padding(.horizontal, Theme.Metrics.contentPadding)
    }

    @ViewBuilder
    private func cell(_ movie: Movie, index: Int) -> some View {
        let poster = PosterButton(
            movie: movie,
            isFocused: isFocused(movie, index: index),
            status: watched.status(of: movie)
        ) {
            onOpen(movie)
        }
        .onMoveCommand { direction in
            // Фильтры стоят над сеткой: вверх с первого ряда ведём на них,
            // а с чипов вверх — на поиск (см. FilterBar).
            guard direction == .up, index < Self.columnCount else { return }
            if let first = feed.catalog?.groups.first {
                filterFocus = first.key
            } else {
                focus.wrappedValue = .search
            }
        }

        // Первый постер — точка входа из сайдбара, остальные — обычный фокус.
        if index == 0 {
            poster.focused(focus, equals: .noveltiesFirst)
        } else {
            poster.focused($focusedID, equals: movie.id)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let error = feed.error {
            HStack(spacing: 24) {
                Text(error)
                    .font(Theme.Text.label)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Button("Повторить") {
                    feed.loadNext()
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle)
                .controlSize(.large)
            }
        } else if feed.isLoading {
            Text("Загружаю…")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textSecondary)
        } else if feed.movies.isEmpty {
            HStack(spacing: 24) {
                Text(feed.hasFilter ? "По выбранным фильтрам ничего не нашлось." : "Пока пусто")
                    .font(Theme.Text.label)
                    .foregroundStyle(Theme.Palette.textSecondary)
                if feed.hasFilter {
                    Button("Сбросить фильтры") {
                        feed.resetFilters()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle)
                    .controlSize(.large)
                }
            }
        }
    }

    private func isFocused(_ movie: Movie, index: Int) -> Bool {
        index == 0 ? focus.wrappedValue == .noveltiesFirst : focusedID == movie.id
    }

    /// Постер в фокусе: первый живёт на общем фокусе главной, остальные — на
    /// локальном.
    private var activeID: String? {
        focus.wrappedValue == .noveltiesFirst ? feed.movies.first?.id : focusedID
    }

    private func movie(for id: String) -> Movie? {
        feed.movies.first { $0.id == id }
    }

    /// «Матрица (1999) · США, Австралия» — как у поиска.
    private func label(for movie: Movie) -> String {
        movie.countries.isEmpty
            ? movie.title
            : "\(movie.title) · \(movie.countries.joined(separator: ", "))"
    }

    /// Фокус на последнюю строку — пора качать следующую страницу. Пока
    /// человек листает ряд, ответ успевает прийти.
    private func prefetch(_ id: String?) {
        guard let id, let index = feed.movies.firstIndex(where: { $0.id == id }) else { return }
        guard index >= feed.movies.count - Self.columnCount else { return }
        feed.loadNext()
    }
}
