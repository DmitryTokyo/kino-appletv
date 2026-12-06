import AVKit
import SwiftUI

struct PlayerView: View {
    let stream: ResolvedStream
    /// Что показать в подписи: название, серия и озвучка.
    /// Собирают вызывающие — плеер за этими данными не ходит.
    let info: PlaybackInfo
    /// Имя выбранных субтитров: `nil` — выключены. Дорожки берутся из
    /// `stream.subtitles`, а системное меню плеера позволяет менять их на ходу.
    var subtitle: String? = nil
    /// Другой плеер источника для той же серии: аргумент — имя играющего
    /// сейчас. `nil` — переключать некуда (прямая ссылка).
    var alternate: ((String?) async -> ResolvedStream?)? = nil
    /// Доля просмотра 0…1: плеер сообщает её раз в пять секунд, пока идёт видео.
    var onProgress: ((Double) -> Void)? = nil

    /// Качество и имя плеера: подпись внизу обновляется вместе с ABR.
    @StateObject private var model: PlayerInfoModel
    /// Плашка качества гаснет через несколько секунд, чтобы не висеть поверх кино.
    @State private var showsQuality = false
    /// Подпись внизу видна первые секунды после запуска, а дальше — на паузе.
    @State private var showsIntro = false
    /// Что играет сейчас: после переключения источника это уже другой поток.
    @State private var current: ResolvedStream
    /// С какой секунды начать: при переключении — та же сцена минус пять секунд.
    @State private var resumeAt: Double?
    /// Меняется при переключении: новый номер — новый плеер и новый прокси.
    @State private var playerToken = 0
    @State private var switching = false
    @State private var switchFailed = false

    init(
        stream: ResolvedStream,
        info: PlaybackInfo,
        subtitle: String? = nil,
        alternate: ((String?) async -> ResolvedStream?)? = nil,
        onProgress: ((Double) -> Void)? = nil
    ) {
        self.stream = stream
        self.info = info
        self.subtitle = subtitle
        self.alternate = alternate
        self.onProgress = onProgress
        _current = State(initialValue: stream)
        _model = StateObject(wrappedValue: PlayerInfoModel(info: info, player: stream.player))
    }

    var body: some View {
        ZStack {
            VideoPlayerController(
                stream: current,
                model: model,
                subtitle: subtitle,
                startAt: resumeAt,
                onSelect: { attemptSwitch() },
                onProgress: onProgress
            )
            .id(playerToken)
            .ignoresSafeArea()

            if model.quality != nil {
                qualityBadge
            }

            if model.stalled, alternate != nil {
                switchHint
                    .transition(.opacity)
            }

            // Подпись внизу: что за кино, серия, озвучка, качество и плеер.
            // Показывается сама, без нажатий, — системный плеер внизу её не
            // задевает, и ничего не приходится делить с его жестом «вниз».
            if showsIntro || model.isPaused {
                infoCaption
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: showsIntro)
        .task {
            showsIntro = true
            try? await Task.sleep(for: .seconds(6))
            showsIntro = false
        }
        .onChange(of: model.quality) { _, _ in
            showsQuality = true
            Task {
                try? await Task.sleep(for: .seconds(8))
                showsQuality = false
            }
        }
    }

    /// Полоса зависания внизу справа: единственное место, где системная панель
    /// ничего не рисует. Пока она видна, «Выбрать» на пульте переключает
    /// источник — во время зависания эта кнопка всё равно ничего не делает.
    private var switchHint: some View {
        Text(switchFailed ? "Другой источник не ответил" : switching ? "Переключаю…" : "Встало · Выбрать — другой источник")
            .font(Theme.Text.label)
            .foregroundStyle(Theme.Palette.textPrimary)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Theme.Palette.scrim, in: Capsule())
            .padding(.trailing, 60)
            .padding(.bottom, 96)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .accessibilityElement(children: .combine)
    }

    /// Возвращает `true`, если нажатие забрали: система его не увидит.
    private func attemptSwitch() -> Bool {
        guard model.stalled, !switching, let alternate else { return false }
        switching = true
        switchFailed = false
        let position = model.position
        let playing = current.player
        Task { @MainActor in
            let other = await alternate(playing)
            // Тот же плеер — это не переключение: у источника нет второго.
            guard let other, other.player != playing else {
                switching = false
                switchFailed = true
                try? await Task.sleep(for: .seconds(5))
                if model.stalled { switchFailed = false }
                return
            }
            // Минус пять секунд: на новой нарезке та же сцена ещё в буфере.
            resumeAt = max(position - 5, 0)
            current = other
            model.player = other.player
            model.quality = nil
            model.stalled = false
            playerToken += 1
            switching = false
        }
        return true
    }

    /// «720p» в правом верхнем углу: размер картинки, которая играет сейчас.
    private var qualityBadge: some View {
        Text(model.quality ?? "")
            .font(Theme.Text.cardTitle)
            .foregroundStyle(Theme.Palette.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(Theme.Palette.scrim, in: Capsule())
            .padding(.top, 28)
            .padding(.trailing, 44)
            .opacity(showsQuality ? 1 : 0)
            .animation(.easeInOut(duration: 0.4), value: showsQuality)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    private var infoCaption: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.titleLine)
                .font(Theme.Text.body)
                .foregroundStyle(Theme.Palette.textPrimary)
                .lineLimit(1)

            if let detail = model.detailLine {
                Text(detail)
                    .font(Theme.Text.label)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(Theme.Palette.scrim, in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusPanel))
        .padding(.leading, 60)
        .padding(.bottom, 96)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .accessibilityElement(children: .combine)
    }
}

/// Строки подписи и состояние паузы.
@MainActor
final class PlayerInfoModel: ObservableObject {
    let info: PlaybackInfo
    /// Плеер, который отдал поток: «cinemar», «datavex», у прямой ссылки —
    /// имя источника. `nil` — поток пришёл не от источника.
    @Published var player: String?
    /// Класс качества, который играет прямо сейчас: «1080p», «720p», «480p».
    @Published var quality: String?
    /// Пауза: на паузе подпись показывается снова.
    @Published var isPaused = false
    /// Плеер ждёт данные: в этот момент предлагаем другой источник.
    @Published var stalled = false
    /// Текущая секунда: с неё продолжим на другом источнике.
    @Published var position: Double = 0

    init(info: PlaybackInfo, player: String?) {
        self.info = info
        self.player = player
    }

    /// «Матрица» или «Гангстерленд · Сезон 2 · Серия 1».
    var titleLine: String { info.sheetTitleLine }

    /// «LostFilm · 1080p · cinemar»; пустые поля не печатаются.
    var detailLine: String? { info.sheetDetailLine(quality: quality, player: player) }
}

/// Готовый системный плеер: перемотка, инфопанель, выбор дорожек — всё из коробки.
private struct VideoPlayerController: UIViewControllerRepresentable {
    let stream: ResolvedStream
    let model: PlayerInfoModel
    let subtitle: String?
    let startAt: Double?
    let onSelect: () -> Bool
    let onProgress: ((Double) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(stream: stream, model: model, subtitle: subtitle, onProgress: onProgress)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        // HLS идёт через локальный прокси: CDN отдаёт 410 на сегменты любому,
        // кроме браузерного, UA. На tvOS заголовки в AVURLAsset не передать
        // (AVURLAssetHTTPHeaderFieldsKey нет), а сегменты Apple не пускает через
        // AVAssetResourceLoader (-12881). Прямые ссылки (mp4) играем как есть.
        let asset = AVURLAsset(url: context.coordinator.playbackURL ?? stream.url)
        let controller = PlayerViewController()
        let item = AVPlayerItem(asset: asset)
        // Название и строку серии получает системная вкладка «Инфо»: из
        // externalMetadata tvOS показывает именно название и описание.
        item.externalMetadata = Self.metadata(for: model.info)
        let player = AVPlayer(playerItem: item)
        controller.player = player
        // Во время зависания «Выбрать» переключает источник и не доходит до
        // системы; в остальное время нажатие уходит системному плееру.
        controller.onSelect = onSelect
        context.coordinator.start(player: player, stream: stream)
        if let startAt, startAt > 1 {
            player.seek(
                to: CMTime(seconds: startAt, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
        }
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    /// Система показывает из `externalMetadata` только название и описание,
    /// поэтому сезон с серией живут в описании.
    private static func metadata(for info: PlaybackInfo) -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []

        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = info.title as NSString
        items.append(title)

        if let line = info.episodeLine {
            let description = AVMutableMetadataItem()
            description.identifier = .commonIdentifierDescription
            description.value = line as NSString
            items.append(description)
        }
        return items
    }

    /// Системный плеер, который умеет отдать одно нажатие «Выбрать» наружу.
///
/// Пока серия встала, эта кнопка всё равно ничего не делает, поэтому её можно
/// забрать под переключение источника. В обычном воспроизведении она уходит
/// системе и ставит паузу, как раньше.
final class PlayerViewController: AVPlayerViewController {
    var onSelect: (() -> Bool)?

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let onSelect,
           presses.contains(where: { $0.type == .select }),
           onSelect() {
            return
        }
        super.pressesBegan(presses, with: event)
    }
}

/// Тикающий наблюдатель живёт в координаторе: без него его не снять,
    /// а не снятый наблюдатель ломает плеер при выходе с экрана.
    final class Coordinator {
        /// Локальный прокси для HLS: держим, пока жив плеер, — он живёт до
        /// `deinit` координатора и останавливается там же.
        let server: LocalStreamServer?
        private let model: PlayerInfoModel
        private let diagnostics: PlaybackDiagnostics
        private let subtitle: String?
        private let onProgress: ((Double) -> Void)?
        private weak var player: AVPlayer?
        private var observer: Any?
        private var sizeTimer: Timer?

        init(
            stream: ResolvedStream,
            model: PlayerInfoModel,
            subtitle: String?,
            onProgress: ((Double) -> Void)?
        ) {
            let isHLS = stream.url.pathExtension.lowercased() == "m3u8"
            let title = stream.headers.isEmpty ? "Прямая ссылка" : model.info.sheetTitleLine
            let audio = model.info.audio ?? "-"
            let provider = stream.player ?? "-"
            let diagnostics = PlaybackDiagnostics(context: "\(title) | audio=\(audio) | provider=\(provider)")
            self.diagnostics = diagnostics
            self.server = isHLS
                ? LocalStreamServer(
                    remoteURL: stream.url,
                    subtitles: stream.subtitles,
                    duration: stream.duration,
                    diagnostics: diagnostics
                )
                : nil
            self.model = model
            self.subtitle = subtitle
            self.onProgress = onProgress
        }

        func start(player: AVPlayer, stream: ResolvedStream) {
            self.player = player
            diagnostics.record("start hls-proxy=\(server != nil)")
            if stream.audio != nil { selectAudio(stream, in: player) }
            if !stream.subtitles.isEmpty { selectSubtitles(in: player) }
            observer = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 5, preferredTimescale: 600),
                queue: .main
            ) { [weak self] time in
                guard let self, let item = self.player?.currentItem else { return }
                // У HLS длительность появляется не сразу; без неё долю не посчитать.
                let duration = item.duration.seconds
                guard duration.isFinite, duration > 0 else { return }
                let fraction = time.seconds / duration
                guard fraction.isFinite else { return }
                self.onProgress?(min(max(fraction, 0), 1))
            }
            // Разрешение меняется на ходу (ABR переключает вариант), а KVO на
            // `presentationSize` не обещан — раз в секунду читаем напрямую.
            sizeTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                guard let self, let item = self.player?.currentItem else { return }
                let size = item.presentationSize
                if size.width > 0, size.height > 0 {
                    self.model.quality = StreamQuality.label(forWidth: Int(size.width))
                }
                self.model.isPaused = self.player?.timeControlStatus != .playing
                self.model.stalled = self.player?.timeControlStatus == .waitingToPlayAtSpecifiedRate
                if let time = self.player?.currentTime().seconds, time.isFinite {
                    self.model.position = max(time, 0)
                }
                self.noteWaiting(player: self.player, item: item)
            }
        }

        private var waitingSince: ContinuousClock.Instant?
        private var lastReportAt = 0
        private var reportedFailure = false

        private func noteWaiting(player: AVPlayer?, item: AVPlayerItem) {
            guard let player else { return }
            if item.status == .failed, !reportedFailure {
                reportedFailure = true
                reportPlayback("failed", player: player, item: item)
                return
            }
            guard player.timeControlStatus == .waitingToPlayAtSpecifiedRate else {
                if lastReportAt > 0, !reportedFailure {
                    reportPlayback("waiting ended", player: player, item: item)
                    diagnostics.endIncident()
                }
                waitingSince = nil
                lastReportAt = 0
                return
            }
            let now = ContinuousClock.now
            if waitingSince == nil {
                waitingSince = now
                diagnostics.record("waiting position=\(player.currentTime().seconds)s")
            }
            let elapsed = Int(waitingSince?.duration(to: now).components.seconds ?? 0)
            guard elapsed >= 8, lastReportAt == 0 || elapsed - lastReportAt >= 10, !reportedFailure else { return }
            lastReportAt = elapsed
            reportPlayback("waiting \(elapsed)s", player: player, item: item)
        }

        private func reportPlayback(_ state: String, player: AVPlayer, item: AVPlayerItem) {
            let time = player.currentTime()
            let buffered = item.loadedTimeRanges
                .map(\.timeRangeValue)
                .first(where: { $0.containsTime(time) })
                .map { $0.end.seconds - time.seconds } ?? 0
            let reason = player.reasonForWaitingToPlay?.rawValue ?? "-"
            let error = item.error.map { $0 as NSError }
            let lastError = item.errorLog()?.events.last
            let access = item.accessLog()?.events.last
            let failedResource = lastError?.uri
                .flatMap { URL(string: $0) }
                .map { PlaybackDiagnostics.resourceID($0.path) } ?? "-"
            let message = "\(state) position=\(time.seconds)s buffer=\(buffered)s "
                + "status=\(item.status.rawValue) reason=\(reason) empty=\(item.isPlaybackBufferEmpty) "
                + "error=\(error?.domain ?? "-")/\(error?.code ?? 0) "
                + "avError=\(lastError?.errorDomain ?? "-")/\(lastError?.errorStatusCode ?? 0) "
                + "resource=\(failedResource) stalls=\(access?.numberOfStalls ?? 0)"
            NSLog("kinotv-player: %@", message)
            diagnostics.record(message)
            diagnostics.report(message)
        }

        deinit {
            if let observer { player?.removeTimeObserver(observer) }
            sizeTimer?.invalidate()
            server?.stop()
        }

        /// Адрес для AVURLAsset: прокси, если он поднялся, иначе прямой.
        var playbackURL: URL? { server?.masterURL }

        /// Дорожки звука в мастере HLS идут в том же порядке, что `audio.names`
        /// у источника: имена в мастере технические (`rus0`, `eng7`), индекс —
        /// единственная связь между ними. Проверено 29.11.2026 на живом мастере:
        /// AVFoundation отдаёт ровно порядок `EXT-X-MEDIA` группы `audio0`.
        /// Если опций стало другое число, список разъехался — играет дорожка
        /// по умолчанию, как без выбора.
        private func selectAudio(_ stream: ResolvedStream, in player: AVPlayer) {
            guard let item = player.currentItem else { return }
            Task { @MainActor in
                guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible),
                      let index = stream.audioOption(optionsCount: group.options.count)
                else { return }
                item.select(group.options[index], in: group)
            }
        }

        /// Субтитры — по имени дорожки: оно приходит из плейлиста источника и
        /// уходит в `NAME` группы `EXT-X-MEDIA`, которую добавляет прокси.
        /// Ничего не выбрано — выключаем, иначе системное меню само включит
        /// то, что посчитает подходящим по языку.
        private func selectSubtitles(in player: AVPlayer) {
            guard let item = player.currentItem else { return }
            let name = subtitle
            Task { @MainActor in
                guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible)
                else { return }
                if let name, let option = group.options.first(where: { $0.displayName == name }) {
                    item.select(option, in: group)
                } else if group.allowsEmptySelection {
                    item.select(nil, in: group)
                }
            }
        }
    }
}
