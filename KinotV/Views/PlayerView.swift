import AVKit
import SwiftUI

struct PlayerView: View {
    let stream: ResolvedStream

    var body: some View {
        VideoPlayerController(stream: stream)
            .ignoresSafeArea()
    }
}

/// Готовый системный плеер: перемотка, инфопанель, выбор дорожек — всё из коробки.
private struct VideoPlayerController: UIViewControllerRepresentable {
    let stream: ResolvedStream

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        // На tvOS нет AVURLAssetHTTPHeaderFieldsKey — заголовки в AVURLAsset не
        // передать. Проверено 2026-11-28: cinemap отдаёт HLS без Referer, поэтому
        // обычного AVURLAsset хватает. Если CDN начнёт требовать заголовки —
        // проксировать поток через AVAssetResourceLoaderDelegate.
        let asset = AVURLAsset(url: stream.url)
        let controller = AVPlayerViewController()
        controller.player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        controller.player?.play()
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
}
