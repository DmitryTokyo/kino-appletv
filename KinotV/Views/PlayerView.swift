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
        var options: [String: Any] = [:]
        if !stream.headers.isEmpty {
            options[AVURLAssetHTTPHeadersKey] = stream.headers
        }
        let asset = AVURLAsset(url: stream.url, options: options)
        let controller = AVPlayerViewController()
        controller.player = AVPlayer(asset: asset)
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
}
