import SwiftUI

/// Ряд «Новинки кино» на главной: первые постеры раздела, «Все ›» открывает
/// раздел целиком.
///
/// Пустой ряд не рисуется совсем (правило #9): каждая карточка — нажатие на
/// страницу фильма, как в поиске. Данные приходят из общей ленты `NoveltiesFeed`:
/// первый запрос уже сделан для раздела, отдельного похода на сайт нет.
struct NoveltyRow: View {
    let movies: [Movie]
    let onOpen: (Movie) -> Void
    let onAll: () -> Void

    @ObservedObject private var watched = WatchedStore.shared
    @FocusState private var focusedID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                Text("Новинки кино")
                    .font(Theme.Text.sectionTitle)

                Spacer(minLength: 0)

                AllLink(action: onAll)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Metrics.cardSpacing) {
                    ForEach(movies) { movie in
                        PosterButton(
                            movie: movie,
                            isFocused: focusedID == movie.id,
                            status: watched.status(of: movie)
                        ) {
                            onOpen(movie)
                        }
                        .focused($focusedID, equals: movie.id)
                    }
                }
                // Фокус увеличивает постер и добавляет тень: без запаса
                // внутри прокрутки их обрезает край ряда.
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
            .padding(.horizontal, -16)
            .padding(.vertical, -16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }
}

/// «Все ›» у заголовка ряда. У заглушек ничего не открывает.
struct AllLink: View {
    let action: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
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
