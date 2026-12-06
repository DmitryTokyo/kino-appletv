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
    @State private var subtitles: [Track] = []
    @State private var selectedSubtitle: Track?
    @State private var seasons: [Season] = []
    /// Карточка загружается: кнопки «Смотреть» и «Просмотрено» до неё не
    /// рисуются — у сериала они относились бы не к тому, к чему надо.
    @State private var loading = true
    /// Страница говорит, что это сериал. Отличает фильм от сериала, у которого
    /// серии не разобрались.
    @State private var isSeries = false
    /// Выбранный сезон. Храним номер, а не сезон: список сезонов перезагружается,
    /// и копия структуры устарела бы молча.
    @State private var seasonNumber: Int?
    /// Серия, открытая на своём экране.
    @State private var openedEpisode: Episode?
    @State private var status = ""
    /// Поток не открылся: рядом со статусом появляется «Ещё раз».
    @State private var playFailed = false
    @State private var stream: ResolvedStream?

    /// Список сезонов раскрыт поверх карточки.
    @State private var seasonMenuOpen = false
    /// Кнопка-триггер «Сезон N»: подсвечиваем, пока в фокусе.
    @FocusState private var seasonTriggerFocused: Bool
    /// Сезон в раскрытом списке.
    @FocusState private var focusedMenuSeason: Int?
    @FocusState private var focusedEpisode: String?

    /// Отметка «просмотрено» живёт в UserDefaults, поэтому переживает
    /// переподпись и перезапуск.
    @ObservedObject private var watched = WatchedStore.shared
    /// Озвучка и субтитры запоминаются на фильм целиком: у сериала один выбор
    /// на все серии, и при следующем заходе меню показывает его же.
    @ObservedObject private var playback = PlaybackStore.shared
    private var watchStatus: WatchStatus { watched.status(of: movie) }
    /// У сериала кнопка «Просмотрено» относится к открытому сезону, а не
    /// ко всему сериалу: сериал целиком отмечать больше нечем.
    private var watchedButtonOn: Bool {
        guard let current = currentSeason, !seasons.isEmpty else {
            return watchStatus == .watched
        }
        return watched.isWatched(current, of: movie)
    }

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

                        if let subtitle {
                            Text(subtitle)
                                .font(Theme.Text.body)
                                .foregroundStyle(Theme.Palette.textSecondary)
                                .padding(.top, 6)
                        }

                        if let meta, !meta.isEmpty {
                            Text(meta)
                                .font(Theme.Text.body)
                                .foregroundStyle(Theme.Palette.textSecondary)
                                .padding(.top, 20)
                        }

                        if let genres, !genres.isEmpty {
                            Text(genres)
                                .font(Theme.Text.label)
                                .foregroundStyle(Theme.Palette.textTertiary)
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
                                .font(Theme.Text.body)
                                .lineSpacing(8)
                                .foregroundStyle(Theme.Palette.textPrimary)
                                .frame(maxWidth: 980, alignment: .leading)
                                .padding(.top, 28)
                        } else if loading {
                            ProgressView()
                                .padding(.top, 36)
                        }

                        if let credits {
                            Text(credits)
                                .font(Theme.Text.caption)
                                .foregroundStyle(Theme.Palette.textTertiary)
                                .lineLimit(2)
                                .frame(maxWidth: 980, alignment: .leading)
                                .padding(.top, 24)
                        }

                        if tracks.count > 1 || !subtitles.isEmpty {
                            trackChoices
                                .frame(maxWidth: 980, alignment: .leading)
                                .padding(.top, 26)
                        }

                        if !seasons.isEmpty {
                            series
                                .frame(maxWidth: 1560, alignment: .leading)
                                .padding(.top, 34)
                        }

                        // Пока карточка в пути, неизвестно, фильм это или сериал,
                        // а у сериала обе кнопки значат не то же, что у фильма:
                        // «Просмотрено» относится к сезону, «Смотреть» вообще
                        // лишняя. Нажать не туда хуже, чем подождать секунду.
                        if !loading {
                            HStack(spacing: 24) {
                                // У сериала кнопки нет: играет та серия, которую
                                // нажал, а озвучка выбирается на её экране. Если
                                // серии не разобрались, кнопка остаётся — иначе
                                // играть нечем.
                                if seasons.isEmpty {
                                    Button(action: play) {
                                        Label("Смотреть", systemImage: "play.fill")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Theme.Palette.accent)
                                    .controlSize(.large)
                                }

                                Button(action: toggleWatched) {
                                    // Цвет шрифта задаёт tvOS: в фокусе кнопка светлеет
                                    // и текст становится тёмным. Свой `foregroundStyle`
                                    // на всей подписи эту подмену отменял — в фокусе
                                    // белое на белом. Поэтому зелёная только галочка,
                                    // а текст остаётся системным: залитая и пустая
                                    // галочка одного цвета читались одинаково.
                                    HStack(spacing: 10) {
                                        if watchedButtonOn {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(Theme.Status.success)
                                        } else {
                                            Image(systemName: "checkmark.circle")
                                        }
                                        Text("Просмотрено")
                                    }
                                }
                                .buttonStyle(.bordered)
                                // tvOS рисует bordered-кнопку капсулой; остальные
                                // кнопки в приложении — скруглённые прямоугольники.
                                .buttonBorderShape(.roundedRectangle)
                                .controlSize(.large)

                                if case let .inProgress(progress) = watchStatus {
                                    Text("Начато: \(Int(progress * 100))%")
                                        .font(Theme.Text.caption)
                                        .foregroundStyle(Theme.Status.inProgress)
                                }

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
                            .padding(.top, 36)
                        }
                    }
                }
                .padding(.horizontal, Theme.Metrics.contentPadding)
                .padding(.vertical, 56)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(seasonMenuOpen)
        }
        .overlay {
            if seasonMenuOpen {
                seasonSheet
            }
        }
        .animation(.easeOut(duration: 0.15), value: seasonMenuOpen)
        .task { await load() }
        // Возврат с экрана серии: там могли выбрать другую озвучку.
        .onAppear { syncChoices() }
        .onChange(of: selectedTrack) { _, track in
            playback.setAudio(track?.id, for: movie)
        }
        .onChange(of: selectedSubtitle) { _, subtitle in
            playback.setSubtitles(subtitle?.id, for: movie)
        }
        .navigationDestination(item: $openedEpisode) { episode in
            EpisodeView(
                movie: movie,
                source: source,
                posterURL: posterURL,
                title: title,
                episode: episode,
                seasons: seasons
            )
        }
        .navigationDestination(isPresented: Binding(
            get: { stream != nil },
            set: { if !$0 { stream = nil } }
        )) {
            if let stream {
                PlayerView(
                    stream: stream,
                    info: PlaybackInfo(title: title, audio: selectedTrack?.title),
                    subtitle: selectedSubtitle?.title,
                    alternate: { playing in
                        guard let source else { return nil }
                        return try? await source.resolve(
                            movie,
                            track: selectedTrack,
                            episode: nil,
                            preferring: nil,
                            avoiding: playing
                        )
                    }
                ) { progress in
                    // Прогресс из плеера: 90% — фильм считается досмотренным.
                    watched.setProgress(progress, for: movie)
                }
            }
        }
    }

    // MARK: - Озвучка и субтитры

    /// Выбор до запуска. У сериала он один на все серии: имя дорожки, а не
    /// номер — у каждой серии свой набор, и совпавшее имя подхватится там,
    /// где оно есть.
    private var trackChoices: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let players = source?.playerNames, players.count > 1 {
                HStack(spacing: 18) {
                    Text("Плеер")
                        .font(Theme.Text.label)
                        .foregroundStyle(Theme.Palette.textTertiary)

                    PlayerMenu(players: players, selection: playerChoice)
                }
            }

            if tracks.count > 1 {
                HStack(spacing: 18) {
                    Text(seasons.isEmpty ? "Озвучка" : "Озвучка сериала")
                        .font(Theme.Text.label)
                        .foregroundStyle(Theme.Palette.textTertiary)

                    TrackMenu(tracks: tracks, selection: $selectedTrack)
                }
            }

            if !subtitles.isEmpty {
                HStack(spacing: 18) {
                    Text("Субтитры")
                        .font(Theme.Text.label)
                        .foregroundStyle(Theme.Palette.textTertiary)

                    TrackMenu(
                        tracks: subtitles,
                        selection: $selectedSubtitle,
                        emptyTitle: "Выключены",
                        accessibilityLabel: "Субтитры"
                    )
                }
            }
        }
    }

    /// Выбор плеера на фильм: «Авто» или имя из конфига.
    private var playerChoice: Binding<String?> {
        Binding(
            get: { playback.player(for: movie) },
            set: { playback.setPlayer($0, for: movie) }
        )
    }

    // MARK: - Сезоны и серии

    /// Два уровня внутри карточки: выпадашка сезона, под ней — серии выбранного.
    ///
    /// Своих обложек у сезонов на сайте нет, а постер фильма, повторённый в
    /// каждом сезоне, ничего не сообщал: сезон теперь выбирается списком, как
    /// дорожку. Серия — номер на заглушке.
    ///
    /// Вопрос «к какому сезону эти серии» решает шапка сетки: она приклеена
    /// к верху, пока листаешь. На 20 сериях это четыре ряда, и без неё
    /// выпадашка уезжает за верхний край.
    private var series: some View {
        VStack(alignment: .leading, spacing: 18) {
            seasonTrigger

            if let current = currentSeason {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        LazyVGrid(columns: episodeColumns, alignment: .leading, spacing: 26) {
                            ForEach(current.episodes) { item in
                                EpisodeCard(
                                    episode: item,
                                    isWatched: watched.isWatched(item, of: movie),
                                    focus: $focusedEpisode,
                                    onOpen: { openedEpisode = item }
                                )
                            }
                        }
                        .padding(.top, 16)
                        .padding(.bottom, 6)
                    } header: {
                        seasonHeader(current)
                    }
                }
            }
        }
    }

    /// Выпадашка сезона: текущий сезон и число серий. Список — в `seasonSheet`.
    private var seasonTrigger: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Сезоны")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textTertiary)

            Button(action: openSeasonMenu) {
                HStack(spacing: 14) {
                    Text(seasonNumber.map { "Сезон \($0)" } ?? "Сезон")
                        .font(Theme.Text.title)

                    if let count = currentSeason?.episodes.count {
                        Text("\(count) серий")
                            .font(Theme.Text.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }

                    Image(systemName: "chevron.down")
                        .font(Theme.Text.caption.weight(.semibold))
                        .foregroundStyle(Theme.Palette.icon)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(
                    seasonTriggerFocused ? Theme.Palette.surfaceFocused : Theme.Palette.surface,
                    in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusPanel)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Metrics.radiusPanel)
                        .strokeBorder(
                            seasonTriggerFocused ? Theme.Palette.focusRing : Theme.Palette.hairline,
                            lineWidth: seasonTriggerFocused ? Theme.Metrics.focusRing : 1
                        )
                }
            }
            .buttonStyle(.plain)
            .hoverEffectDisabled()
            .focusEffectDisabled()
            .focused($seasonTriggerFocused)
        }
    }

    /// Раскрытый список сезонов. Карточка под ним гаснет и фокус не ловит:
    /// иначе стрелка уводила бы в сетку серий за панелью.
    private var seasonSheet: some View {
        ZStack {
            Theme.Palette.scrim
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 6) {                Text("Сезон")
                    .font(Theme.Text.menuItem)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)

                ForEach(seasons) { season in
                    Button {
                        pick(season.number)
                    } label: {
                        HStack(spacing: 16) {
                            // Просмотренный сезон — зелёная галочка слева:
                            // правый «checkmark» показывает выбор, а не отметку.
                            Image(systemName: "checkmark.circle.fill")
                                .font(Theme.Text.title)
                                .foregroundStyle(Theme.Status.success)
                                .opacity(watched.isWatched(season, of: movie) ? 1 : 0)

                            Text("Сезон \(season.number)")
                                .font(Theme.Text.title)
                                .fontWeight(focusedMenuSeason == season.number ? .semibold : .regular)

                            Spacer(minLength: 40)

                            Text("\(season.episodes.count) серий")
                                .font(Theme.Text.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)

                            Image(systemName: "checkmark")
                                .font(Theme.Text.caption.weight(.semibold))
                                .opacity(season.number == seasonNumber ? 1 : 0)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(
                            focusedMenuSeason == season.number
                                ? Theme.Palette.surfaceFocused
                                : .clear,
                            in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                        )
                    }
                    .buttonStyle(.plain)
                    .hoverEffectDisabled()
                    .focusEffectDisabled()
                    .focused($focusedMenuSeason, equals: season.number)
                }
            }
            .padding(20)
            .frame(width: 520)
            .background(Theme.Palette.sidebar, in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusSheet))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Metrics.radiusSheet)
                    .strokeBorder(Theme.Palette.hairline, lineWidth: 1)
            }
            .onExitCommand(perform: closeSeasonMenu)
        }
        // Начальный фокус в списке — выбранный сезон. `defaultFocus` надёжнее
        // перевода фокуса через `Task`: срабатывает, когда панель уже на экране.
        .defaultFocus($focusedMenuSeason, seasonNumber ?? seasons.first?.number ?? 1)
        .transition(.opacity)
    }

    /// Шапка сетки серий: какой сезон открыт.
    ///
    /// Прилипает к верху при прокрутке — ради этого она и закреплена: на
    /// длинном сезоне по номеру видно, чьи это серии, даже когда триггер
    /// сезона уехал за верхний край. Кнопки здесь нет: сезон меняет только
    /// выпадашка, второе такое же действие путало.
    private func seasonHeader(_ season: Season) -> some View {
        HStack(spacing: 22) {
            Text("Сезон \(season.number) · \(season.episodes.count) серий")
                .font(Theme.Text.label)
                .foregroundStyle(Theme.Palette.textSecondary)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Фон обязателен: под приклеенной шапкой прокручиваются карточки.
        .background {
            Theme.Palette.background.opacity(0.92)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Theme.Palette.hairline)
                        .frame(height: 1)
                }
        }
    }

    /// Раскрывает список сезонов и уводит в него фокус.
    ///
    /// Список получает фокус через `defaultFocus`, а `Task` страхует: в одном
    /// tvOS оставляет его на нажатой кнопке, и панель открывается без фокуса.
    private func openSeasonMenu() {
        focusedEpisode = nil
        seasonMenuOpen = true
        Task { @MainActor in
            await Task.yield()
            focusedMenuSeason = seasonNumber ?? seasons.first?.number
        }
    }

    private func pick(_ number: Int) {
        seasonNumber = number
        closeSeasonMenu()
    }

    /// Закрывает список и возвращает фокус на триггер — по кнопке «Назад»
    /// человек ждёт, что останется там, откуда открывал.
    private func closeSeasonMenu() {
        seasonMenuOpen = false
        focusedMenuSeason = nil
        Task { @MainActor in
            await Task.yield()
            seasonTriggerFocused = true
        }
    }

    private var currentSeason: Season? {
        guard let seasonNumber else { return seasons.first }
        return seasons.first { $0.number == seasonNumber } ?? seasons.first
    }

    private var episodeColumns: [GridItem] {
        // Пять, а не шесть: справа от постера остаётся 1396 pt (1920 − 2×60 −
        // 340 − 64), а шесть карточек по 240 pt со спаями дают 1560 — шестая
        // обрезалась краем. Пять (1296 pt) влезают ровно.
        Array(repeating: GridItem(.fixed(EpisodeCard.width), spacing: 24, alignment: .top), count: 5)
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

    /// Ставит меню на сохранённый выбор: первую озвучку, если выбора нет, и
    /// сохранённые субтитры (или «Выключены»).
    private func syncChoices() {
        selectedTrack = tracks.first { $0.id == playback.audio(for: movie) } ?? tracks.first
        selectedSubtitle = subtitles.first { $0.id == playback.subtitles(for: movie) }
    }

    private func load() async {
        guard let source else {
            loading = false
            return
        }
        // Один заход на сайт: страница и embed качаются по разу, а карточка,
        // озвучки, субтитры и сезоны разбираются из уже скачанного. Экран
        // обновляется одним разом — блок сезонов больше не приезжает позже
        // кнопок и не сдвигает их вниз.
        let card = await source.card(movie)
        info = card.info
        isSeries = card.isSeries
        tracks = card.tracks
        subtitles = card.subtitles
        seasons = card.seasons
        loading = false

        // Озвучки и субтитры необязательны: без них страница работает.
        syncChoices()
        // Открываем первый непросмотренный сезон: у сериала это то место, где
        // человек остановился. Все просмотрены — первый, как и раньше.
        seasonNumber = watched.firstUnwatchedSeason(in: seasons, of: movie)?.number

        if isSeries && seasons.isEmpty {
            // Страница — сериал, а серии не разобрались: «Смотреть» сыграет
            // первую, и человек должен понимать, почему сезонов нет.
            status = "Серии не загрузились"
        } else if info == nil {
            status = "Описание недоступно"
        }
    }

    /// Кнопка «Просмотрено»: у фильма — вся запись, у сериала — все серии
    /// открытого сезона. Отметки отдельных серий живут на карточках.
    private func toggleWatched() {
        if !seasons.isEmpty, let current = currentSeason {
            watched.setSeason(
                current,
                watched: !watched.isWatched(current, of: movie),
                of: movie,
                seasons: seasons
            )
        } else {
            watched.toggle(movie)
        }
    }

    private func play() {
        guard let source else { return }
        // Нажал «Смотреть» — фильм попадает в список просмотренного.
        // Снять отметку можно кнопкой рядом, история от этого не страдает.
        watched.markWatched(movie)
        Task {
            playFailed = false
            status = "Готовлю поток…"
            do {
                // Здесь только фильм: у сериала своя кнопка на экране серии.
                stream = try await source.resolve(
                    movie,
                    track: selectedTrack,
                    episode: nil,
                    preferring: playback.player(for: movie),
                    avoiding: nil
                )
                status = ""
            } catch {
                // Имя ошибки (`playlistNotFound`) человеку ничего не говорит:
                // показываем причину, подробности остаются в диагностике.
                status = (error as? KinogoError)?.userMessage
                    ?? "Не получилось запустить поток. Попробуй ещё раз."
                playFailed = true
            }
        }
    }
}

/// Серия на карточке фильма: заглушка с номером и отметка просмотра.
///
/// Отметка здесь только видна, а ставится на экране серии: маленькая кнопка
/// поверх карточки на tvOS не получала фокус, и отметить серию было нечем.
private struct EpisodeCard: View {
    static let width: CGFloat = 240

    let episode: Episode
    let isWatched: Bool
    /// Фокус карточки приходит снаружи: сетка должна знать, какая серия открыта.
    let focus: FocusState<String?>.Binding
    let onOpen: () -> Void

    private var isFocused: Bool { focus.wrappedValue == episode.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: onOpen) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                        .fill(isFocused ? Theme.Palette.surfaceFocused : Theme.Palette.surface)

                    HStack(spacing: 16) {
                        Text("\(episode.number)")
                            .font(Theme.Text.number)
                            .foregroundStyle(Theme.Palette.textPrimary)
                            .frame(minWidth: 54, alignment: .trailing)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Серия \(episode.number)")
                                .font(Theme.Text.label)
                            if let duration = episode.duration {
                                Text(duration)
                                    .font(Theme.Text.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(width: Self.width, height: 124)
                .overlay(alignment: .topTrailing) {
                    if isWatched {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(Theme.Status.success)
                            .padding(10)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Metrics.radiusCard)
                        .strokeBorder(
                            isFocused ? Theme.Palette.focusRing : Theme.Palette.hairline,
                            lineWidth: isFocused ? Theme.Metrics.focusRing : 1
                        )
                }
            }
            .buttonStyle(.plain)
            .hoverEffectDisabled()
            .focusEffectDisabled()
            .focused(focus, equals: episode.id)

            Text(episode.title ?? "Серия \(episode.number)")
                .font(Theme.Text.caption)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .foregroundStyle(isFocused ? Theme.Palette.textPrimary : Theme.Palette.textTertiary)
        }
        .frame(width: Self.width, alignment: .leading)
        .scaleEffect(isFocused ? Theme.Metrics.focusScale : 1)
        .animation(.easeOut(duration: 0.15), value: isFocused)
        .frame(width: Self.width)
    }
}
