import AVKit
import SwiftUI

struct PlayerView: View {
    let stream: ResolvedStream
    /// Что показать в шторке: название, серия и озвучка.
    /// Собирают вызывающие — плеер за этими данными не ходит.
    let info: PlaybackInfo
    /// Имя выбранных субтитров: `nil` — выключены. Дорожки берутся из
    /// `stream.subtitles`, а системное меню плеера позволяет менять их на ходу.
    var subtitle: String? = nil
    /// Доля просмотра 0…1: плеер сообщает её раз в пять секунд, пока идёт видео.
    var onProgress: ((Double) -> Void)? = nil

    /// Качество, имя плеера и метаданные общие для плашки в углу и шторки:
    /// шторка перерисовывается, пока открыта, вместе с ABR.
    @StateObject private var model: PlayerInfoModel
    /// Плашка качества гаснет через несколько секунд, чтобы не висеть поверх кино.
    @State private var showsQuality = false

    init(
        stream: ResolvedStream,
        info: PlaybackInfo,
        subtitle: String? = nil,
        onProgress: ((Double) -> Void)? = nil
    ) {
        self.stream = stream
        self.info = info
        self.subtitle = subtitle
        self.onProgress = onProgress
        _model = StateObject(wrappedValue: PlayerInfoModel(info: info, player: stream.player))
    }

    var body: some View {
        ZStack {
            VideoPlayerController(
                stream: stream,
                model: model,
                subtitle: subtitle,
                onProgress: onProgress
            )
            .ignoresSafeArea()

            // Своя шторка сверху: системная панель снизу по свайпу вниз не
            // выезжает, вниз забирает контейнер плеера (см. `PlayerHostController`).
            VStack(spacing: 0) {
                if model.sheetVisible {
                    PlayerSheet(model: model)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let quality = model.quality {
                Text(quality)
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
        }
        .animation(.easeOut(duration: 0.22), value: model.sheetVisible)
        .onChange(of: model.quality) { _, _ in
            showsQuality = true
            Task {
                try? await Task.sleep(for: .seconds(8))
                showsQuality = false
            }
        }
    }
}

/// Строки шторки и её таймер.
///
/// Живёт в `PlayerView`, а нажатия ему передаёт контейнер плеера:
/// пока шторка на экране, вниз уходит в неё, а не в системные контролы.
@MainActor
final class PlayerInfoModel: ObservableObject {
    let info: PlaybackInfo
    /// Плеер, который отдал поток: «cinemar», «datavex», у прямой ссылки —
    /// имя источника. `nil` — поток пришёл не от источника.
    let player: String?
    /// Класс качества, который играет прямо сейчас: «1080p», «720p», «480p».
    @Published var quality: String?

    /// Открыта ли своя шторка. Меняется только нажатиями пульта и таймером.
    @Published private(set) var sheetVisible = false

    /// Сколько шторка висит без свайпа: 12 секунд — в заданном диапазоне 10–15.
    private let sheetLifetime: Duration = .seconds(12)
    /// Сколько не забирать вниз после того, как системный бар открыли: столько
    /// живёт его собственная панель, а нажатия в ней продлевают окно.
    private let systemControlsWindow: TimeInterval = 6
    /// До этого момента вниз и вверх уходят системе: человек только что убрал
    /// шторку или уже листает системный бар.
    private var systemControlsUntil = Date.distantPast
    private var hideTask: Task<Void, Never>?

    init(info: PlaybackInfo, player: String?) {
        self.info = info
        self.player = player
    }

    /// «Матрица» или «Гангстерленд · Сезон 2 · Серия 1».
    var titleLine: String { info.sheetTitleLine }

    /// «LostFilm · 1080p · cinemar»; пустые поля не печатаются.
    var detailLine: String? { info.sheetDetailLine(quality: quality, player: player) }

    /// Свайп вниз. `true` — нажатие наше и до системы не дойдёт.
    func handleDown() -> Bool {
        let now = Date()
        if sheetVisible { return true }
        // Человек только что убрал шторку или листает системный бар: вниз
        // работает как раньше, а окно продлевается каждым нажатием.
        if now < systemControlsUntil {
            systemControlsUntil = now.addingTimeInterval(systemControlsWindow)
            return false
        }
        showSheet()
        return true
    }

    /// Свайп вверх. `true` — шторка ушла и нажатие наше.
    func handleUp() -> Bool {
        if sheetVisible {
            hideSheet()
            // Следующий вниз открывает системные контролы, как просили:
            // шторку убрали свайпом вверх — вниз снова системный.
            systemControlsUntil = Date().addingTimeInterval(systemControlsWindow)
            return true
        }
        // Шторки нет — вверх открывает системный бар, как раньше.
        systemControlsUntil = Date().addingTimeInterval(systemControlsWindow)
        return false
    }

    private func showSheet() {
        sheetVisible = true
        hideTask?.cancel()
        hideTask = Task { [weak self, sheetLifetime] in
            try? await Task.sleep(for: sheetLifetime)
            guard !Task.isCancelled else { return }
            self?.sheetVisible = false
        }
    }

    private func hideSheet() {
        hideTask?.cancel()
        hideTask = nil
        sheetVisible = false
    }
}

/// Шторка сверху: две строки, узкая полоса. Свайп вниз открывает её, свайп
/// вверх убирает, через 12 секунд она гаснет сама.
private struct PlayerSheet: View {
    @ObservedObject var model: PlayerInfoModel

    var body: some View {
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
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .frame(maxWidth: 1200, alignment: .leading)
        .background(Theme.Palette.sidebar, in: RoundedRectangle(cornerRadius: Theme.Metrics.radiusPanel))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Metrics.radiusPanel)
                .stroke(Theme.Palette.hairline, lineWidth: 1)
        )
        .padding(.top, 40)
        .padding(.horizontal, 40)
        .accessibilityElement(children: .combine)
    }
}

/// Системный плеер и перехват вниз/вверх.
///
/// `AVPlayerViewController` не даёт перенастроить себя, но нажатия фокуса
/// всплывают из его вида в родительский контроллер. Оттуда и решаем: открыть
/// свою шторку или пропустить нажатие системе (перемотка, меню дорожек).
private struct VideoPlayerController: UIViewControllerRepresentable {
    let stream: ResolvedStream
    let model: PlayerInfoModel
    let subtitle: String?
    let onProgress: ((Double) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(stream: stream, model: model, subtitle: subtitle, onProgress: onProgress)
    }

    func makeUIViewController(context: Context) -> PlayerHostController {
        // HLS идёт через локальный прокси: CDN отдаёт 410 на сегменты любому,
        // кроме браузерного, UA. На tvOS заголовки в AVURLAsset не передать
        // (AVURLAssetHTTPHeaderFieldsKey нет), а сегменты Apple не пускает через
        // AVAssetResourceLoader (-12881). Прямые ссылки (mp4) играем как есть.
        let asset = AVURLAsset(url: context.coordinator.playbackURL ?? stream.url)
        let host = PlayerHostController(model: model)
        let item = AVPlayerItem(asset: asset)
        // Название и строку серии получает системная вкладка «Инфо»: из
        // externalMetadata tvOS показывает именно название и описание.
        item.externalMetadata = Self.metadata(for: model.info)
        let player = AVPlayer(playerItem: item)
        host.attach(player: player)
        context.coordinator.start(player: player, stream: stream)
        player.play()
        return host
    }

    func updateUIViewController(_ controller: PlayerHostController, context: Context) {}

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

    /// Тикающий наблюдатель живёт в координаторе: без него его не снять,
    /// а не снятый наблюдатель ломает плеер при выходе с экрана.
    final class Coordinator {
        /// Локальный прокси для HLS: держим, пока жив плеер, — он живёт до
        /// `deinit` координатора и останавливается там же.
        let server: LocalStreamServer?
        private let model: PlayerInfoModel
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
            self.server = isHLS
                ? LocalStreamServer(
                    remoteURL: stream.url,
                    subtitles: stream.subtitles,
                    duration: stream.duration
                )
                : nil
            self.model = model
            self.subtitle = subtitle
            self.onProgress = onProgress
        }

        func start(player: AVPlayer, stream: ResolvedStream) {
            self.player = player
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
                guard let self, let size = self.player?.currentItem?.presentationSize,
                      size.width > 0, size.height > 0 else { return }
                self.model.quality = StreamQuality.label(forWidth: Int(size.width))
            }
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

/// Контейнер `AVPlayerViewController`: принимает нажатия пульта и решает,
/// показать свою шторку или отдать вниз системе.
private final class PlayerHostController: UIViewController {
    private let playerController = AVPlayerViewController()
    private let model: PlayerInfoModel

    init(model: PlayerInfoModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        addChild(playerController)
        playerController.view.frame = view.bounds
        playerController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(playerController.view)
        playerController.didMove(toParent: self)
    }

    func attach(player: AVPlayer) {
        playerController.player = player
    }

    /// Фокус вниз/вверх всплывает сюда из вида плеера. Свой перехват
    /// (см. `PlayerInfoModel.handleDown/handleUp`) не пускает нажатие дальше,
    /// и системная панель не открывается; остальные нажатия идут как раньше.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var remaining = presses
        for press in presses {
            switch press.type {
            case .downArrow:
                if model.handleDown() { remaining.remove(press) }
            case .upArrow:
                if model.handleUp() { remaining.remove(press) }
            default:
                break
            }
        }
        if !remaining.isEmpty {
            super.pressesBegan(remaining, with: event)
        }
    }
}
