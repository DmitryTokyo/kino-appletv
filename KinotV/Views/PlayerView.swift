import AVKit
import SwiftUI

struct PlayerView: View {
    let stream: ResolvedStream
    /// Доля просмотра 0…1: плеер сообщает её раз в пять секунд, пока идёт видео.
    var onProgress: ((Double) -> Void)? = nil

    /// Класс качества, который играет прямо сейчас: «1080p», «720p», «480p».
    @State private var quality: String?
    /// Плашка качества гаснет через несколько секунд, чтобы не висеть поверх кино.
    @State private var showsQuality = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VideoPlayerController(stream: stream, onProgress: onProgress) { size in
                quality = StreamQuality.label(forWidth: Int(size.width))
            }
            .ignoresSafeArea()

            if let quality {
                Text(quality)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.5), in: Capsule())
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
    let onProgress: ((Double) -> Void)?
    let onSize: ((CGSize) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(stream: stream, onProgress: onProgress, onSize: onSize)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        // На tvOS нет AVURLAssetHTTPHeaderFieldsKey — заголовки в AVURLAsset не
        // передать. Проверено 2026-11-28: cinemap отдаёт HLS без Referer, поэтому
        // обычного AVURLAsset хватает. Если CDN начнёт требовать заголовки —
        // проксировать поток через AVAssetResourceLoaderDelegate.
        //
        // Ассет идёт через лоадер качества: он оставляет в мастере варианты не
        // ниже 720p, чтобы ABR не проваливался в 480p и ниже.
        let asset = context.coordinator.loader.asset()
        let controller = AVPlayerViewController()
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        controller.player = player
        context.coordinator.start(player: player, audio: stream.audio)
        player.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    /// Тикающий наблюдатель живёт в координаторе: без него его не снять,
    /// а не снятый наблюдатель ломает плеер при выходе с экрана.
    final class Coordinator {
        /// Слабая ссылка внутри ассета: без сильной тут делегат умрёт вместе с
        /// `makeUIViewController`, и плеер не получит мастер.
        let loader: QualityFloorLoader
        private let onProgress: ((Double) -> Void)?
        private let onSize: ((CGSize) -> Void)?
        private weak var player: AVPlayer?
        private var observer: Any?
        private var sizeTimer: Timer?

        init(stream: ResolvedStream, onProgress: ((Double) -> Void)?, onSize: ((CGSize) -> Void)?) {
            self.loader = QualityFloorLoader(realURL: stream.url)
            self.onProgress = onProgress
            self.onSize = onSize
        }

        func start(player: AVPlayer, audio: Int? = nil) {
            self.player = player
            if let audio { selectAudio(audio, in: player) }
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
        }

        /// Дорожки звука в мастере HLS идут в том же порядке, что `audio.names`
        /// у источника: имена в мастере технические (`rus0`, `eng7`), индекс —
        /// единственная связь между ними. Нет группы или индекса — играет
        /// дорожка по умолчанию, как без выбора.
        private func selectAudio(_ index: Int, in player: AVPlayer) {
            guard let item = player.currentItem else { return }
            Task { @MainActor in
                guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible),
                      group.options.indices.contains(index) else { return }
                item.select(group.options[index], in: group)
            }
        }
    }
}
