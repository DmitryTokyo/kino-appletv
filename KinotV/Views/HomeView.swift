import SwiftUI

struct HomeView: View {
    @State private var query = ""
    @State private var results: [Movie] = []
    @State private var details: Movie?
    @State private var status = ""
    /// Постер под фокусом: его полное название печатается над сеткой.
    @FocusState private var focusedID: String?

    /// Источники приходят из `config/sources.json` (плюс правки в настройках).
    @ObservedObject private var store = ConfigStore.shared
    /// Отметки «просмотрено» — те же, что ставит страница фильма.
    @ObservedObject private var watched = WatchedStore.shared
    private var sources: [VideoSource] { SourceRegistry.make(store) }

    /// 6 постеров 260×390 в ряд: 6·260 + 5·32 = 1720 — ровно столько ширины даёт
    /// 1080p минус поля экрана и отступ сетки. Сетка, а не List: на телевизоре
    /// постеры читаются рядами, как в Plex.
    private let columns = Array(
        repeating: GridItem(.fixed(PosterButton.width), spacing: 32, alignment: .top),
        count: 6
    )

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(spacing: 24) {
                    TextField("Фильм или прямая ссылка", text: $query)
                        .onSubmit(runSearch)
                        .frame(maxWidth: 700)

                    NavigationLink {
                        WatchedView()
                    } label: {
                        Label("Просмотрено", systemImage: "checkmark.circle")
                    }

                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Настройки", systemImage: "gearshape")
                    }
                }

                if !status.isEmpty {
                    Text(status).foregroundStyle(.secondary)
                } else if !results.isEmpty {
                    // Длинное название обрезается в ячейке — полностью видно здесь.
                    // Строка: полное название и страна производства, без сайта-источника.
                    // Строка есть всегда, чтобы сетка не прыгала при появлении фокуса.
                    Text(focused.map(caption) ?? " ")
                        .foregroundStyle(.secondary)
                }

                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 40) {
                        ForEach(results) { movie in
                            PosterButton(
                                movie: movie,
                                isFocused: focusedID == movie.id,
                                status: watched.status(of: movie)
                            ) {
                                details = movie
                            }
                            .focused($focusedID, equals: movie.id)
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 12)
                }
                .focusSection()
            }
            .navigationTitle("KinotV")
            .navigationDestination(item: $details) { movie in
                DetailView(
                    movie: movie,
                    source: sources.first { $0.name == movie.sourceName }
                )
            }
        }
    }

    private var focused: Movie? {
        results.first { $0.id == focusedID }
    }

    /// «Матрица (1999) · США, Австралия»: полное название и страна производства.
    /// Страны нет (прямая ссылка, чужой источник) — печатаем одно название.
    private func caption(for movie: Movie) -> String {
        movie.countries.isEmpty
            ? movie.title
            : "\(movie.title) · \(movie.countries.joined(separator: ", "))"
    }

    private func runSearch() {
        Task {
            status = "Ищу…"
            results = []
            for source in sources {
                // Источник может упасть (домен умер, CF) — остальные продолжают работать
                let found = try? await source.search(query)
                results += found ?? []
            }
            status = results.isEmpty ? "Ничего не нашлось" : ""
        }
    }
}

/// Постер 260×390 и название под ним: 2 строки, дальше «…».
/// Полное название показывает HomeView в строке над сеткой.
struct PosterButton: View {
    static let width: CGFloat = 260
    static let posterHeight: CGFloat = 390

    let movie: Movie
    let isFocused: Bool
    /// Значок рядом с названием: просмотрено, начато или ничего.
    var status: WatchStatus = .unstarted
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    /// Цвет подписи под постером. На тёмном фоне — светло-серый, в фокусе
    /// белый; на светлом — тёмно-серый, в фокусе чёрный. Иначе система
    /// перекрашивает текст в чёрный сама, и на тёмном фоне его не видно.
    private var titleColor: Color {
        switch (colorScheme, isFocused) {
        case (.dark, true): .white
        case (.dark, false): .white.opacity(0.62)
        case (_, true): .black
        case (_, false): .black.opacity(0.62)
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                PosterImage(url: movie.posterURL)
                    .frame(width: Self.width, height: Self.posterHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                // Значок стоит перед названием, в начале строки — так его видно,
                // не отрывая глаз от текста, и он не закрывает постер.
                HStack(alignment: .top, spacing: 10) {
                    if status != .unstarted {
                        WatchBadge(status: status)
                            .padding(.top, 4)
                    }
                    Text(movie.title)
                        .font(.system(size: 24))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(titleColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: Self.width, alignment: .leading)
            }
            .scaleEffect(isFocused ? 1.04 : 1, anchor: .center)
            .shadow(color: .black.opacity(0.7), radius: isFocused ? 18 : 8, y: isFocused ? 10 : 5)
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .zIndex(isFocused ? 1 : 0)
            // tvOS 26 рисует на фокусе Liquid Glass-подсветку: светлую плашку
            // вокруг ячейки, которая залезает на подписи соседей. Гасим её на
            // всех уровнях — свой эффект фокуса только приближение и тень.
            .hoverEffectDisabled()
        }
        .buttonStyle(.plain)
        .hoverEffectDisabled()
        .focusEffectDisabled()
        .frame(width: Self.width)
    }
}

/// Постер из выдачи: `<img data-src="…/minifull/….jpg">` — 250×374, ~20–35 КБ.
/// Грузится напрямую с домена источника, без Referer (проверено 2026-11-28).
/// Полноразмерный 360×540 есть только на странице фильма — за ним отдельный запрос.
private struct PosterImage: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                default:
                    Color.secondary.opacity(0.2)
                }
            }
        } else {
            Color.secondary.opacity(0.2)
        }
    }
}
