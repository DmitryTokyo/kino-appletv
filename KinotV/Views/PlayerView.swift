import AVKit
import SwiftUI

struct PlayerView: View {
    let stream: ResolvedStream
    /// Имя выбранных субтитров: `nil` — выключены. Дорожки берутся из
    /// `stream.subtitles`, а системное меню плеера позволяет менять их на ходу.
    var subtitle: String? = nil
    /// Доля просмотра 0…1: плеер сообщает её раз в пять секунд, пока идёт видео.
    var onProgress: ((Double) -> Void)? = nil

    /// Класс качества, который играет прямо сейчас: «1080p», «720p», «480p».
    @State private var quality: String?
    /// Плашка качества гаснет через несколько секунд, чтобы не висеть поверх кино.
    @State private var showsQuality = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VideoPlayerController(stream: stream, subtitle: subtitle, onProgress: onProgress) { size in
                quality = StreamQuality.label(forWidth: Int(size.width))
            }
            .ignoresSafeArea()

            if let quality {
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
            }
        }
        .onChange(of: quality) { _, _ in
            showsQuality = true
            Task {
                try? await Task.sleep(for: .seconds(8))
                showsQuality = false
            }
        }
    }
}

/// Готовый системный плеер: перемотка, инфопанель, выбор дорожек — всё из коробки.
private struct VideoPlayerController: UIViewControllerRepresentable {
    let stream: ResolvedStream
    let subtitle: String?
    let onProgress: ((Double) -> Void)?
    let onSize: ((CGSize) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(stream: stream, subtitle: subtitle, onProgress: onProgress, onSize: onSize)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        // HLS идёт через локальный прокси: CDN отдаёт 410 на сегменты любому,
        // кроме браузерного, UA. На tvOS заголовки в AVURLAsset не передать
        // (AVURLAssetHTTPHeaderFieldsKey нет), а сегменты Apple не пускает через
        // AVAssetResourceLoader (-12881). Прямые ссылки (mp4) играем как есть.
        let asset = AVURLAsset(url: context.coordinator.playbackURL ?? stream.url)
        let controller = AVPlayerViewController()
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        controller.player = player
        context.coordinator.start(player: player, stream: stream)
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    /// Тикающий наблюдатель живёт в координаторе: без него его не снять,
    /// а не снятый наблюдатель ломает плеер при выходе с экрана.
    final class Coordinator {
        /// Локальный прокси для HLS: держим, пока жив плеер, — он живёт до
        /// `deinit` координатора и останавливается там же.
        let server: LocalStreamServer?
        private let subtitle: String?
        private let onProgress: ((Double) -> Void)?
        private let onSize: ((CGSize) -> Void)?
        private weak var player: AVPlayer?
        private var observer: Any?
        private var sizeTimer: Timer?

        init(
            stream: ResolvedStream,
            subtitle: String?,
            onProgress: ((Double) -> Void)?,
            onSize: ((CGSize) -> Void)?
        ) {
            let isHLS = stream.url.pathExtension.lowercased() == "m3u8"
            self.server = isHLS
                ? LocalStreamServer(
                    remoteURL: stream.url,
                    subtitles: stream.subtitles,
                    duration: stream.duration
                )
                : nil
            self.subtitle = subtitle
            self.onProgress = onProgress
            self.onSize = onSize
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
                self.onSize?(size)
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
