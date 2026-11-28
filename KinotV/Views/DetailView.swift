import SwiftUI

/// Внутренняя страница фильма: постер слева, метаданные и описание справа.
///
/// Название и постер из выдачи видны сразу, остальное догружается со страницы
/// источника — экран не пустой, пока идёт запрос. Без карточки (прямая ссылка)
/// страница всё равно работает: название и кнопка «Смотреть» на месте.
struct DetailView: View {
    let movie: Movie
    let source: VideoSource?

    @State private var info: MovieInfo?
    @State private var tracks: [Track] = []
    @State private var selectedTrack: Track?
    @State private var status = ""
    @State private var stream: ResolvedStream?

    /// Отметка «просмотрено» живёт в UserDefaults, поэтому переживает
    /// переподпись и перезапуск.
    @ObservedObject private var watched = WatchedStore.shared
    private var watchStatus: WatchStatus { watched.status(of: movie) }
    private var isWatched: Bool { watchStatus == .watched }

    private var title: String { info?.title ?? strippingYear(movie.title) }
    private var posterURL: URL? { info?.posterURL ?? movie.posterURL }
    private var subtitle: String? {
        guard let original = info?.originalTitle, original != title else { return nil }
        return original
    }

    var body: some View {
        ZStack {
            BackdropImage(url: posterURL)

            ScrollView {
                HStack(alignment: .top, spacing: 64) {
                    PosterImage(url: posterURL)
                        .frame(width: 340, height: 510)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.6), radius: 30, y: 18)

                    VStack(alignment: .leading, spacing: 0) {
                        Text(title)
                            .font(.system(size: 62, weight: .bold))
                            .lineLimit(2)

                        if let subtitle {
                            Text(subtitle)
                                .font(.system(size: 26))
                                .foregroundStyle(.white.opacity(0.45))
                                .padding(.top, 6)
                        }

                        if let meta, !meta.isEmpty {
                            Text(meta)
                                .font(.system(size: 27))
                                .foregroundStyle(.white.opacity(0.65))
                                .padding(.top, 20)
                        }

                        if let genres, !genres.isEmpty {
                            Text(genres)
                                .font(.system(size: 24))
                                .foregroundStyle(.white.opacity(0.45))
                                .padding(.top, 8)
                        }

                        if !ratings.isEmpty {
                            HStack(spacing: 12) {
                                ForEach(ratings, id: \.label) { rating in
                                    RatingBadge(label: rating.label, value: rating.value)
                                }
                            }
                            .padding(.top, 24)
                        }

                        if let description = info?.description, !description.isEmpty {
                            Text(description)
                                .font(.system(size: 25))
                                .lineSpacing(8)
                                .foregroundStyle(.white.opacity(0.82))
                                .frame(maxWidth: 980, alignment: .leading)
                                .padding(.top, 28)
                        } else if info == nil && status.isEmpty {
                            ProgressView()
                                .padding(.top, 36)
                        }

                        if let credits {
                            Text(credits)
                                .font(.system(size: 22))
                                .foregroundStyle(.white.opacity(0.45))
                                .lineLimit(2)
                                .frame(maxWidth: 980, alignment: .leading)
                                .padding(.top, 24)
                        }

                        if tracks.count > 1 {
                            // Озвучек бывает 10+, и каждая отдельной кнопкой
                            // раздувала страницу. Меню: одна плашка с выбранной,
                            // остальные открываются списком по нажатию.
                            HStack(spacing: 18) {
                                Text("Озвучка")
                                    .font(.system(size: 22))
                                    .foregroundStyle(.white.opacity(0.45))

                                Menu {
                                    ForEach(tracks) { track in
                                        Button {
                                            selectedTrack = track
                                        } label: {
                                            if track == selectedTrack {
                                                Label(track.title, systemImage: "checkmark")
                                            } else {
                                                Text(track.title)
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        // Без `frame(maxWidth:)`: иначе плашка
                                        // растягивается на всю ширину и висит
                                        // пустотой после короткого названия.
                                        Text(selectedTrack?.title ?? "Выбрать")
                                            .font(.system(size: 24))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.55))
                                    }
                                    .padding(.horizontal, 24)
                                    .padding(.vertical, 12)
                                    // Заливка вместо контура: tvOS рисует вокруг
                                    // Menu свою рамку, и любой свой контур внутри
                                    // выглядел второй обводкой. Белая заливка —
                                    // только у «Смотреть», иначе два акцента.
                                    .background(.white.opacity(0.05), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Озвучка")
                            }
                            .frame(maxWidth: 980, alignment: .leading)
                            .padding(.top, 26)
                        }

                        HStack(spacing: 24) {
                            Button(action: play) {
                                Label("Смотреть", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)

                            Button {
                                watched.toggle(movie)
                            } label: {
                                Label(
                                    isWatched ? "Просмотрено" : "Отметить просмотренным",
                                    systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle"
                                )
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .foregroundStyle(isWatched ? Color.green : Color.white.opacity(0.85))

                            if case let .inProgress(progress) = watchStatus {
                                Text("Начато: \(Int(progress * 100))%")
                                    .font(.system(size: 20))
                                    .foregroundStyle(.yellow)
                            }

                            if !status.isEmpty {
                                Text(status)
                                    .font(.system(size: 22))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .padding(.top, 36)
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 56)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { await load() }
        .navigationDestination(isPresented: Binding(
            get: { stream != nil },
            set: { if !$0 { stream = nil } }
        )) {
            if let stream {
                PlayerView(stream: stream) { progress in
                    // Прогресс из плеера: 90% — фильм считается досмотренным.
                    watched.setProgress(progress, for: movie)
                }
            }
        }
    }

    // MARK: - Текст

    /// «2026 · США · 1 ч 45 мин».
    private var meta: String? {
        let parts = [
            info?.year.map(String.init),
            info?.countries.isEmpty == false ? info?.countries.joined(separator: ", ") : nil,
            info?.duration,
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// «Боевик, драма, приключения, триллер» — с заглавной только первое слово.
    private var genres: String? {
        guard let items = info?.genres, !items.isEmpty else { return nil }
        let first = items[0].prefix(1).uppercased() + items[0].dropFirst()
        return ([first] + items.dropFirst()).joined(separator: ", ")
    }

    private var ratings: [(label: String, value: String)] {
        var badges: [(String, String)] = []
        if let kp = info?.kpRating { badges.append(("КП", kp)) }
        if let imdb = info?.imdbRating { badges.append(("IMDb", imdb)) }
        if badges.isEmpty, let site = info?.siteRating {
            badges.append((source?.name ?? movie.sourceName, String(format: "%.1f", site)))
        }
        return badges.map { (label: $0.0, value: $0.1) }
    }

    /// «Режиссёр: Дэвид Эйр · В ролях: Брэд Питт, Дж.К. Симмонс, Анна Лэмб».
    private var credits: String? {
        var parts: [String] = []
        if let director = info?.director { parts.append("Режиссёр: \(director)") }
        if let cast = info?.cast, !cast.isEmpty { parts.append("В ролях: \(cast.joined(separator: ", "))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Загрузка

    private func load() async {
        guard let source else { return }
        // Карточка и озвучки — параллельно: это два независимых похода на сайт.
        async let infoRequest = source.info(movie)
        async let tracksRequest = source.tracks(movie)

        do {
            info = try await infoRequest
            if info == nil { status = "Описание недоступно" }
        } catch {
            status = "Описание не загрузилось"
        }

        // Озвучки необязательны: без них страница работает, просто без выбора.
        tracks = (try? await tracksRequest) ?? []
        selectedTrack = tracks.first
    }

    private func play() {
        guard let source else { return }
        // Нажал «Смотреть» — фильм попадает в список просмотренного.
        // Снять отметку можно кнопкой рядом, история от этого не страдает.
        watched.markWatched(movie)
        Task {
            status = "Готовлю поток…"
            do {
                stream = try await source.resolve(movie, track: selectedTrack)
                status = ""
            } catch {
                status = "Поток не нашёлся: \(error)"
            }
        }
    }
}

/// Постер из JSON-LD (360×540) или миниатюра из выдачи.
private struct PosterImage: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                default:
                    Color.white.opacity(0.06)
                }
            }
        } else {
            Color.white.opacity(0.06)
        }
    }
}

/// Постер во весь экран, размытый: даёт каждому фильму свой цвет фона.
private struct BackdropImage: View {
    let url: URL?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let url {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                                .blur(radius: 70)
                                .opacity(0.55)
                        }
                    }
                }
                LinearGradient(
                    colors: [.black.opacity(0.15), .black.opacity(0.8)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }
}

private struct RatingBadge: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 7) {
            Text(label).bold()
            Text(value)
        }
        .font(.system(size: 21, weight: .semibold))
        .foregroundStyle(.white.opacity(0.9))
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.white.opacity(0.12), in: Capsule())
    }
}
