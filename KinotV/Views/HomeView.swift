import SwiftUI

struct HomeView: View {
    @State private var query = ""
    @State private var results: [Movie] = []
    @State private var stream: ResolvedStream?
    @State private var status = ""

    private let sources: [VideoSource] = [KinogoSource(), DirectSource()]

    var body: some View {
        NavigationStack {
            VStack(spacing: 30) {
                TextField("Фильм или прямая ссылка", text: $query)
                    .onSubmit(runSearch)
                    .frame(maxWidth: 700)

                if !status.isEmpty {
                    Text(status).foregroundStyle(.secondary)
                }

                List(results) { movie in
                    Button { play(movie) } label: {
                        HStack(spacing: 24) {
                            PosterImage(url: movie.posterURL)
                                .frame(width: 90, height: 135)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(movie.title)
                                Text(movie.sourceName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                }
                .listStyle(.plain)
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

/// Постер из выдачи: `<img data-src="…/minifull/….jpg">` — 200×300, ~20–35 КБ.
/// Грузится напрямую с домена источника, без Referer (проверено 2026-11-28).
private struct PosterImage: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: .fill)
                default:
                    Color.secondary.opacity(0.2)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            Color.secondary.opacity(0.2)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}
