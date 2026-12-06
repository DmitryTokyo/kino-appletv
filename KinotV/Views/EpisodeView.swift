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
///
/// Описания здесь нет намеренно: оно одно на весь сериал и живёт на карточке,
/// а повторённое на каждой серии только отодвигает кнопку «Смотреть».
struct EpisodeView: View {
    let movie: Movie
    let source: VideoSource?
    let posterURL: URL?
    /// Название фильма: серия — часть его карточки, а не отдельный фильм.
    let title: String
    let episode: Episode
    /// Сезоны сериала: по ним считается знаменатель доли просмотра.
    let seasons: [Season]

    @State private var track: Track?
    @State private var subtitle: Track?
    @State private var status = ""
    @State private var playFailed = false
    @State private var stream: ResolvedStream?
    @FocusState private var focus: Playback?

    @ObservedObject private var watched = WatchedStore.shared
    /// Выбор озвучки и субтитров один на сериал: экран серии только показывает
    /// сохранённое и записывает новое.
    @ObservedObject private var playback = PlaybackStore.shared

    private var isWatched: Bool { watched.isWatched(episode, of: movie) }

    private enum Playback: Hashable { case play, watched }

    init(
        movie: Movie,
        source: VideoSource?,
        posterURL: URL?,
        title: String,
        episode: Episode,
        seasons: [Season]
    ) {
        self.movie = movie
        self.source = source
        self.posterURL = posterURL
        self.title = title
        self.episode = episode
        self.seasons = seasons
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
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Metrics.radiusPanel))
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.Metrics.radiusPanel)
                                .strokeBorder(Theme.Palette.hairline, lineWidth: 1)
                        }
                        .shadow(color: Theme.Palette.shadow, radius: 30, y: 18)

                    VStack(alignment: .leading, spacing: 0) {
                        Text(title)
                            .font(Theme.Text.hero)
                            .lineLimit(2)

                        Text("Сезон \(episode.season) · Серия \(episode.number)")
                            .font(Theme.Text.sectionTitle)
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .padding(.top, 16)

                        if let details, !details.isEmpty {
                            Text(details)
                                .font(Theme.Text.label)
                                .foregroundStyle(Theme.Palette.textSecondary)
                                .padding(.top, 8)
                        }

                        if let name = episode.title, !name.isEmpty {
                            Text(name)
                                .font(Theme.Text.title)
                                .foregroundStyle(Theme.Palette.textPrimary)
                                .frame(maxWidth: 980, alignment: .leading)
                                .padding(.top, 18)
                        }

                        if episode.tracks.count > 1 || !episode.subtitles.isEmpty
                            || (source?.playerNames.count ?? 0) > 1 {
                            VStack(alignment: .leading, spacing: 14) {
                                if let players = source?.playerNames, players.count > 1 {
                                    HStack(spacing: 18) {
                                        Text("Плеер")
                                            .font(Theme.Text.label)
                                            .foregroundStyle(Theme.Palette.textTertiary)

                                        PlayerMenu(players: players, selection: playerChoice)
                                    }
                                }

                                if episode.tracks.count > 1 {
                                    HStack(spacing: 18) {
                                        Text("Озвучка")
                                            .font(Theme.Text.label)
                                            .foregroundStyle(Theme.Palette.textTertiary)

                                        TrackMenu(tracks: episode.tracks, selection: $track)
                                    }
                                }

                                if !episode.subtitles.isEmpty {
                                    HStack(spacing: 18) {
                                        Text("Субтитры")
                                            .font(Theme.Text.label)
                                            .foregroundStyle(Theme.Palette.textTertiary)

                                        TrackMenu(
                                            tracks: episode.subtitles,
                                            selection: $subtitle,
                                            emptyTitle: "Выключены",
                                            accessibilityLabel: "Субтитры"
                                        )
                                    }
                                }
                            }
                            .frame(maxWidth: 980, alignment: .leading)
                            .padding(.top, 26)
                        }

                        HStack(spacing: 24) {
                            Button(action: play) {
                                Label("Смотреть", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.Palette.accent)
                            .controlSize(.large)
                            .focused($focus, equals: .play)

                            // Отметка одной серии: на карточке серии её не поставить,
                            // там маленькая кнопка не получала фокус.
                            Button(action: toggleWatched) {
                                // Зелёная только галочка: цвет текста задаёт tvOS,
                                // иначе в фокусе белое на белом.
                                HStack(spacing: 10) {
                                    if isWatched {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Theme.Status.success)
                                    } else {
                                        Image(systemName: "checkmark.circle")
                                    }
                                    Text("Просмотрено")
                                }
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.roundedRectangle)
                            .controlSize(.large)
                            .focused($focus, equals: .watched)

                            if !status.isEmpty {
                                Text(status)
                                    .font(Theme.Text.label)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }

                            if playFailed {
                                Button("Ещё раз", action: play)
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.roundedRectangle)
                                    .controlSize(.large)
                            }
                        }
                        .padding(.top, 34)
                    }
                }
                .padding(.horizontal, Theme.Metrics.contentPadding)
                .padding(.vertical, 56)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // Экран открывается ради одной кнопки — на ней и фокус.
        .defaultFocus($focus, .play)
        // Озвучка и субтитры сериала: сохранённое подхватываем при открытии,
        // а смена здесь применяется ко всем сериям.
        .onAppear(perform: syncChoices)
        .onChange(of: track) { _, choice in
            playback.setAudio(choice?.id, for: movie)
        }
        .onChange(of: subtitle) { _, choice in
            playback.setSubtitles(choice?.id, for: movie)
        }
        .navigationDestination(isPresented: Binding(
            get: { stream != nil },
            set: { if !$0 { stream = nil } }
        )) {
            if let stream {
                PlayerView(
                    stream: stream,
                    info: PlaybackInfo(title: title, episode: episode, audio: track?.title),
                    subtitle: subtitle?.title,
                    alternate: { playing in
                        guard let source else { return nil }
                        return try? await source.resolve(
                            movie,
                            track: track,
                            episode: episode,
                            preferring: nil,
                            avoiding: playing
                        )
                    }
                ) { progress in
                    // 90% серии — просмотрена эта серия, а не сериал целиком.
                    watched.setProgress(progress, episode: episode, of: movie, seasons: seasons)
                }
            }
        }
    }

    /// Сохранённый выбор на весь сериал. Озвучки, которой у этой серии нет,
    /// не подставляем: у каждой серии свой набор, и лучше дорожка по умолчанию,
    /// чем чужая.
    private func syncChoices() {
        track = episode.tracks.first { $0.id == playback.audio(for: movie) }
            ?? episode.tracks.first
        subtitle = episode.subtitles.first { $0.id == playback.subtitles(for: movie) }
    }

    /// Выбор плеера на фильм: «Авто» или имя из конфига.
    private var playerChoice: Binding<String?> {
        Binding(
            get: { playback.player(for: movie) },
            set: { playback.setPlayer($0, for: movie) }
        )
    }

    /// «49 мин · 21 ноя 2026» — что источник говорит об этой серии.
    private var details: String? {
        let parts = [episode.duration, episode.date].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Отметка одной серии: ставит и снимает, сезон и сериал выводятся из серий.
    private func toggleWatched() {
        watched.toggle(episode, of: movie, seasons: seasons)
    }

    private func play() {
        guard let source else { return }
        // «Смотреть» ничего не отмечает: серия становится просмотренной по 90%
        // в плеере, иначе один запуск делал бы просмотренным весь сериал.
        Task {
            playFailed = false
            status = "Готовлю поток…"
            do {
                stream = try await source.resolve(
                    movie,
                    track: track,
                    episode: episode,
                    preferring: playback.player(for: movie),
                    avoiding: nil
                )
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
