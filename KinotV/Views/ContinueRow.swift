import SwiftUI

/// Ряд «Продолжить просмотр»: начатые и недосмотренные фильмы и сериалы.
///
/// Данные берутся из `WatchedStore`, а не с сайта: ряд открывается мгновенно
/// и переживает недоступный домен источника. Постер тот же 2:3, что у
/// остальных рядов: другой картинки у источника нет, а 16:9 из портретного
/// постера вырезал бы середину.
///
/// Ряд стоит первым и потому задаёт вход в контент: свайп вправо из сайдбара
/// ведёт на его первую карточку, свайп вверх с любой его карточки — на поиск
/// (issue #52).
struct ContinueRow: View {
    @ObservedObject private var watched = WatchedStore.shared
    /// Фокус главной: у ряда две точки, куда стрелки ведут мимо геометрии.
    var focus: FocusState<HomeFocus?>.Binding
    /// Карточку нажали: главная открывает страницу фильма.
    let onOpen: (Movie) -> Void

    private var entries: [WatchedEntry] { watched.list.inProgress }

    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text("Продолжить просмотр")
                    .font(Theme.Text.sectionTitle)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Metrics.cardSpacing) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            ContinueCard(
                                entry: entry,
                                tag: index == 0 ? .firstCard : nil,
                                focus: focus
                            ) {
                                onOpen(entry.movie)
                            }
                        }
                    }
                    // Фокус увеличивает карточку и добавляет тень: без запаса
                    // внутри прокрутки её границы обрезаются краем ряда.
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
                .padding(.horizontal, -16)
                .padding(.vertical, -16)
            }            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
        }
    }
}

/// Карточка продолжения: постер, полоска прогресса по низу и подпись.
///
/// У сериала подпись — следующая серия («Сезон 2 · серия 1»), а полоска —
/// доля просмотренных серий. У фильма подпись — процент, полоска — тот же
/// прогресс из плеера.
private struct ContinueCard: View {
    static let width: CGFloat = 260
    static let posterHeight: CGFloat = 390

    let entry: WatchedEntry
    /// Метка главной у первой карточки: на неё ведёт свайп вправо из сайдбара.
    let tag: HomeFocus?
    var focus: FocusState<HomeFocus?>.Binding
    let action: () -> Void

    @FocusState private var focused: Bool

    /// Доля для полоски 0…1: серии у сериала, `progress` у фильма.
    private var fraction: Double {
        if let episodes = entry.episodeProgress {
            guard episodes.total > 0 else { return 0 }
            return min(Double(episodes.watched) / Double(episodes.total), 1)
        }
        return min(max(entry.progress, 0), 1)
    }

    /// Вторая строка под названием: серия у сериала, процент у фильма.
    private var detail: String {
        if let next = entry.nextEpisode {
            return "Сезон \(next.season) · серия \(next.number)"
        }
        return "Просмотрено \(Int((fraction * 100).rounded()))%"
    }

    /// Подсветка одна на две причины: метка главной или обычный фокус движка.
    private var isFocused: Bool {
        tag.map { focus.wrappedValue == $0 } ?? focused
    }

    private var titleColor: Color {
        isFocused ? Theme.Palette.textPrimary : Theme.Palette.textSecondary
    }

    var body: some View {
        // Поиск стоит в правом верхнем углу, далеко от карточки: движок фокуса
        // сам вверх туда не ходит, поэтому верхний ряд ведёт на него руками.
        Group {
            if let tag {
                card.focused(focus, equals: tag)
            } else {
                card.focused($focused)
            }
        }
        .onMoveCommand { direction in
            if direction == .up { focus.wrappedValue = .search }
        }
    }

    private var card: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                poster
                Text(entry.title)
                    .font(Theme.Text.cardTitle)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(titleColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(detail)
                    .font(Theme.Text.caption)
                    .foregroundStyle(Theme.Palette.textTertiary)
                    .lineLimit(1)
            }
            .frame(width: Self.width, alignment: .leading)
            .scaleEffect(isFocused ? Theme.Metrics.focusScale : 1, anchor: .center)
            .shadow(color: Theme.Palette.shadow, radius: isFocused ? 18 : 8, y: isFocused ? 10 : 5)
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .zIndex(isFocused ? 1 : 0)
            .hoverEffectDisabled()
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
        .frame(width: Self.width)
        .accessibilityLabel("\(entry.title), \(detail)")
    }

    private var poster: some View {
        CardPoster(url: entry.posterURL)
            .frame(width: Self.width, height: Self.posterHeight)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard))
            .overlay(alignment: .bottom) {
                // Полоска лежит на постере, а не под названием: так её видно,
                // не читая подпись, и ряд не растёт в высоту.
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.Palette.scrim)
                    GeometryReader { geo in
                        Rectangle()
                            .fill(Theme.Status.inProgress)
                            .frame(width: geo.size.width * fraction)
                    }
                }
                .frame(height: 6)
                .clipShape(Capsule())
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                    .strokeBorder(Theme.Palette.focusRing, lineWidth: Theme.Metrics.focusRing)
                    .opacity(isFocused ? 1 : 0)
            }
    }
}
