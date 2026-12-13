import SwiftUI

/// Раздел «Подборки»: сетка плашек со страницы подборок источника.
///
/// Плашка — не фильтр, а тег: нажатие открывает ленту подборки той же вьюхой,
/// что разделы каталога (`ListingView`), а адрес ленты приходит ссылкой с
/// плашки. Список приходит одной страницей, поэтому здесь нет догрузки.
struct CollectionsView: View {
    @ObservedObject var feed: CollectionsFeed
    /// Общий фокус главной: у первой плашки своя точка входа из сайдбара.
    var focus: FocusState<HomeFocus?>.Binding
    /// Плашку нажали: главная открывает ленту подборки.
    let onOpen: (CatalogCollection) -> Void

    @FocusState private var focusedID: String?

    /// 4 плашки в ряд: 4·300 + 3·32 = 1296 влезает в 1380 между полями 60 и
    /// сайдбаром 300. Обложка на сайте 200×100, здесь та же пропорция.
    private static let columnCount = 4
    private let columns = Array(
        repeating: GridItem(.fixed(CollectionTile.width), spacing: Theme.Metrics.cardSpacing, alignment: .top),
        count: CollectionsView.columnCount
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Подборки")
                .font(Theme.Text.screenTitle)
                .padding(.horizontal, Theme.Metrics.contentPadding)
                .padding(.top, 4)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Metrics.rowSpacing) {
                        ForEach(Array(feed.collections.enumerated()), id: \.element.id) { index, collection in
                            cell(collection, index: index)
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
        .task { feed.loadFirstIfNeeded() }
    }

    @ViewBuilder
    private func cell(_ collection: CatalogCollection, index: Int) -> some View {
        let tile = CollectionTile(
            collection: collection,
            isFocused: isFocused(collection, index: index)
        ) {
            onOpen(collection)
        }
        .onMoveCommand { direction in
            // Первая плашка стоит под поиском: вверх ведём туда же, куда из
            // первого постера раздела.
            guard direction == .up, index < Self.columnCount else { return }
            focus.wrappedValue = .search
        }

        // Первая плашка — точка входа из сайдбара, остальные — обычный фокус.
        if index == 0 {
            tile.focused(focus, equals: .sectionFirst)
        } else {
            tile.focused($focusedID, equals: collection.id)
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
                    feed.reload()
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle)
                .controlSize(.large)
            }
        } else if feed.isLoading, feed.collections.isEmpty {
            Text("Загружаю…")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textSecondary)
        } else if feed.collections.isEmpty {
            Text("Подборок пока нет")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private func isFocused(_ collection: CatalogCollection, index: Int) -> Bool {
        index == 0 ? focus.wrappedValue == .sectionFirst : focusedID == collection.id
    }
}

/// Плашка подборки: обложка, счётчик карточек и название под ней.
///
/// Счётчик лежит на обложке, как на сайте: он относится к обложке, а название
/// остаётся отдельной строкой и не сдвигается числом разной длины.
private struct CollectionTile: View {
    static let width: CGFloat = 300
    static let coverHeight: CGFloat = 150

    let collection: CatalogCollection
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                CollectionCover(url: collection.coverURL)
                    .frame(width: Self.width, height: Self.coverHeight)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard))
                    .overlay(alignment: .bottomTrailing) { count }
                    // Кольцо фокуса по палитре: белое, 3 pt, без свечения.
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                            .strokeBorder(Theme.Palette.focusRing, lineWidth: Theme.Metrics.focusRing)
                            .opacity(isFocused ? 1 : 0)
                    }

                Text(collection.title)
                    .font(Theme.Text.cardTitle)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(isFocused ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
                    .frame(width: Self.width, alignment: .leading)
            }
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
    }

    @ViewBuilder
    private var count: some View {
        if let count = collection.count {
            Text("\(count)")
                .font(Theme.Text.caption)
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Theme.Palette.background.opacity(0.72), in: Capsule())
                .padding(10)
        }
    }
}

/// Обложка плашки: картинка или плашка поверхности, пока она идёт.
private struct CollectionCover: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                default:
                    Theme.Palette.surface
                }
            }
        } else {
            Theme.Palette.surface
        }
    }
}
