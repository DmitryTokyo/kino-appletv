import SwiftUI

/// Экран «Просмотрено»: те же постеры, что в выдаче, но из списка отметок.
///
/// Карточки берутся из снимка в `WatchedList`, а не из сайта: экран открывается
/// мгновенно и работает, даже когда домен источника недоступен.
struct WatchedView: View {
    @ObservedObject private var watched = WatchedStore.shared
    @State private var details: Movie?
    @FocusState private var focusedID: String?

    /// Та же сетка, что на главной: 6 постеров 260×390 в ряд.
    private let columns = Array(
        repeating: GridItem(.fixed(PosterButton.width), spacing: 32, alignment: .top),
        count: 6
    )

    var body: some View {
        Group {
            if watched.list.isEmpty {
                VStack(spacing: 18) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 76))
                        .foregroundStyle(.secondary)
                    Text("Пока ничего не отмечено")
                        .font(.system(size: 30))
                    Text("Отметка ставится кнопкой на странице фильма или сам собой, когда нажимаешь «Смотреть».")
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 820)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 40) {
                        ForEach(watched.list.entries) { entry in
                            PosterButton(
                                movie: entry.movie,
                                isFocused: focusedID == entry.id,
                                isWatched: true
                            ) {
                                details = entry.movie
                            }
                            .focused($focusedID, equals: entry.id)
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 12)
                }
                .focusSection()
            }
        }
        .navigationTitle("Просмотрено")
        .navigationDestination(item: $details) { movie in
            DetailView(movie: movie, source: SourceRegistry.make(ConfigStore.shared).first { $0.name == movie.sourceName })
        }
    }
}
