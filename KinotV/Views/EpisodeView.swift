import SwiftUI

/// Экран серии: та же карточка кино, но играет одна серия и одна озвучка.
///
/// Зачем отдельный экран. На карточке сериала кнопка «Смотреть» стояла ниже
/// всей сетки серий и молчала о том, что сыграет, а список озвучек был один на
/// весь сериал. У источника же набор дорожек свой у каждой серии (в одной 11,
/// в другой 4, порядок разный), поэтому общий список показывал чужое. Здесь и
/// кнопка, и меню относятся к той серии, которую открыли.
///
/// Данные приходят с карточки (`info`, постер, название): второй раз на сайт
/// не ходим, экран открывается сразу с тем, что уже загружено.
struct EpisodeView: View {
    let movie: Movie
    let source: VideoSource?
    let info: MovieInfo?
    let posterURL: URL?
    /// Название фильма: серия — часть его карточки, а не отдельный фильм.
    let title: String
    let episode: Episode

    @State private var track: Track?
    @State private var status = ""
    @State private var playFailed = false
    @State private var stream: ResolvedStream?
    @FocusState private var focus: Playback?

    @ObservedObject private var watched = WatchedStore.shared

    private enum Playback: Hashable { case play }

    init(
        movie: Movie,
        source: VideoSource?,
        info: MovieInfo?,
        posterURL: URL?,
        title: String,
        episode: Episode
    ) {
        self.movie = movie
        self.source = source
        self.info = info
        self.posterURL = posterURL
        self.title = title
        self.episode = episode
        // Озвучка по умолчанию — та, что у серии первая: человек ничего не
        // выбирал, а играть что-то надо.
        _track = State(initialValue: episode.tracks.first)
    }

    var body: some View {
        ZStack {
            BackdropImage(url: posterURL)

            ScrollView {
                HStack(alignment: .top, spacing: 64) {
                    CardPoster(url: posterURL)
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

                        Text("Сезон \(episode.season) · Серия \(episode.number)")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.top, 16)

                        if let details, !details.isEmpty {
                            Text(details)
                                .font(.system(size: 24))
                                .foregroundStyle(.white.opacity(0.55))
                                .padding(.top, 8)
                        }

                        if let name = episode.title, !name.isEmpty {
                            Text(name)
                                .font(.system(size: 27))
                                .foregroundStyle(.white.opacity(0.8))
                                .frame(maxWidth: 980, alignment: .leading)
                                .padding(.top, 18)
                        }

                        if let description = info?.description, !description.isEmpty {
                            Text(description)
                                .font(.system(size: 25))
                                .lineSpacing(8)
                                .foregroundStyle(.white.opacity(0.82))
                                .frame(maxWidth: 980, alignment: .leading)
                                .padding(.top, 24)
                        }

                        if episode.tracks.count > 1 {
                            HStack(spacing: 18) {
                                Text("Озвучка")
                                    .font(.system(size: 22))
                                    .foregroundStyle(.white.opacity(0.45))

                                TrackMenu(tracks: episode.tracks, selection: $track)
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
                            .focused($focus, equals: .play)

                            if !status.isEmpty {
                                Text(status)
                                    .font(.system(size: 22))
                                    .foregroundStyle(.white.opacity(0.6))
                            }

                            if playFailed {
                                Button("Ещё раз", action: play)
                                    .buttonStyle(.bordered)
                                    .controlSize(.large)
                            }
                        }
                        .padding(.top, 34)
                    }
                }
                .padding(.horizontal, 80)
                .padding(.vertical, 56)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Экран открывается ради одной кнопки — на ней и фокус.
        .defaultFocus($focus, .play)
        .navigationDestination(isPresented: Binding(
            get: { stream != nil },
            set: { if !$0 { stream = nil } }
        )) {
            if let stream {
                PlayerView(stream: stream) { progress in
                    // Пока прогресс общий на фильм: по серии считается отдельно.
                    watched.setProgress(progress, for: movie)
                }
            }
        }
    }

    /// «49 мин · 21 ноя 2026» — что источник говорит об этой серии.
    private var details: String? {
        let parts = [episode.duration, episode.date].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func play() {
        guard let source else { return }
        // Нажал «Смотреть» — фильм попадает в список просмотренного: отметка
        // по-прежнему одна на фильм, а не на серию.
        watched.markWatched(movie)
        Task {
            playFailed = false
            status = "Готовлю поток…"
            do {
                stream = try await source.resolve(movie, track: track, episode: episode)
                status = ""
            } catch {
                // Имя ошибки (`episodeNotFound`) человеку ничего не говорит:
                // показываем причину, подробности остаются в диагностике.
                status = (error as? KinogoError)?.userMessage
                    ?? "Не получилось запустить поток. Попробуй ещё раз."
                playFailed = true
            }
        }
    }
}
