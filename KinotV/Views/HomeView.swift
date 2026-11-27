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
                    Button(movie.title) { play(movie) }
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
