import SwiftUI

struct HomeView: View {
    @State private var query = ""
    @State private var results: [Movie] = []
    @State private var stream: ResolvedStream?
    @State private var status = ""
    /// Постер под фокусом: его полное название печатается над сеткой.
    @FocusState private var focusedID: String?

    private let sources: [VideoSource] = [KinogoSource(), DirectSource()]

    /// 4 постера 400×600 в ряд: 4·400 + 3·40 = 1720 — влезает в 1760 доступных
    /// на 1080p. Сетка, а не List: на телевизоре постеры читаются рядами.
    private let columns = Array(
        repeating: GridItem(.fixed(PosterButton.width), spacing: 40, alignment: .top),
        count: 4
    )

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                TextField("Фильм или прямая ссылка", text: $query)
                    .onSubmit(runSearch)
                    .frame(maxWidth: 700)

                if !status.isEmpty {
                    Text(status).foregroundStyle(.secondary)
                } else if let focused {
                    // Длинное название обрезается в ячейке — полностью видно здесь.
                    Text("\(focused.title) · \(focused.sourceName)")
                        .foregroundStyle(.secondary)
                }

                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 48) {
                        ForEach(results) { movie in
                            PosterButton(movie: movie, isFocused: focusedID == movie.id) {
                                play(movie)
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
            .navigationDestination(isPresented: Binding(
                get: { stream != nil },
                set: { if !$0 { stream = nil } }
            )) {
                if let stream {
                    PlayerView(stream: stream)
                }
            }
        }
    }

    private var focused: Movie? {
        results.first { $0.id == focusedID }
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

    private func play(_ movie: Movie) {
        Task {
            status = "Готовлю поток…"
            defer { status = "" }
            guard let source = sources.first(where: { $0.name == movie.sourceName }) else { return }
            stream = try? await source.resolve(movie)
        }
    }
}

/// Постер 400×600 и название под ним: 2 строки, дальше «…».
/// Полное название показывает HomeView в строке над сеткой.
private struct PosterButton: View {
    static let width: CGFloat = 400
    static let posterHeight: CGFloat = 600

    let movie: Movie
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 16) {
                PosterImage(url: movie.posterURL)
                    .frame(width: Self.width, height: Self.posterHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(.white, lineWidth: 4)
                            .opacity(isFocused ? 1 : 0)
                    }

                Text(movie.title)
                    .font(.system(size: 30))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(isFocused ? .white : .secondary)
                    .frame(width: Self.width, alignment: .leading)
            }
            .scaleEffect(isFocused ? 1.06 : 1, anchor: .center)
            .shadow(color: .black.opacity(0.7), radius: isFocused ? 26 : 10, y: isFocused ? 16 : 6)
            .animation(.easeOut(duration: 0.15), value: isFocused)
            .zIndex(isFocused ? 1 : 0)
        }
        .buttonStyle(.plain)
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
