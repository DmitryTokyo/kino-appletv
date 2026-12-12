import SwiftUI

/// Раздел «Новинки» внутри главной: сетка постеров, сайдбар остаётся.
///
/// Подпись под сеткой показывает полное название постера в фокусе — как в
/// поиске. Догрузка идёт по фокусу на последнюю строку, а не по `onAppear`:
/// 10 карточек — это два ряда, они все видны сразу, и сторожевой элемент ушёл
/// бы в бесконечную предзагрузку. Ошибка не стирает уже показанное: внизу
/// строка и «Повторить».
struct NoveltiesPage: View {
    @ObservedObject var feed: NoveltiesFeed
    /// Общий фокус главной: у первого постера своя точка входа из сайдбара.
    var focus: FocusState<HomeFocus?>.Binding
    /// Постер нажали: главная открывает карточку фильма.
    let onOpen: (Movie) -> Void

    @ObservedObject private var watched = WatchedStore.shared
    @FocusState private var focusedID: String?

    /// 4 постера 260×390 в ряд: от 1920 остаются безопасные поля по 60,
    /// сайдбар 300 и поля контента 120 — 1380. 4·260 + 3·32 = 1136 влезает,
    /// пятый ряд (1428) уже залезает в правое поле.
    private static let columnCount = 4
    private let columns = Array(
        repeating: GridItem(.fixed(PosterButton.width), spacing: Theme.Metrics.cardSpacing, alignment: .top),
        count: columnCount
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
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
        .onChange(of: activeID) { _, id in prefetch(id) }
        .task { feed.loadFirstIfNeeded() }
    }

    private var header: some View {
        Text("Новинки")
            .font(Theme.Text.screenTitle)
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
            // Поиск стоит в правом верхнем углу далеко от первого ряда —
            // движок фокуса сам туда не ходит, ведём руками (как на главной).
            if direction == .up, index < Self.columnCount {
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
            Text("Пока пусто")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textSecondary)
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
