import AVFoundation
import Foundation

/// Подмена мастера HLS на лету.
///
/// AVPlayer получает адрес со схемой `kinotv-quality`; делегат скачивает
/// настоящий мастер, оставляет в нём варианты не ниже 720p и отдаёт обратно.
/// Дальше плеер ходит на CDN сам: `StreamQuality.floored` сделал адреса
/// абсолютными, поэтому перехват нужен только для одного запроса.
///
/// Сеть здесь — `URLSession`, а не `HTTPClient`: это слой плеера, тестами он не
/// покрыт (вьюхи проверяются глазами), а вся разборная логика лежит в
/// `StreamQuality` и покрыта тестами.
final class QualityFloorLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let scheme = "kinotv-quality"

    private let realURL: URL
    private let floor: Int
    private let session: URLSession
    private let queue = DispatchQueue(label: "kinotv.quality-floor")

    init(realURL: URL, floor: Int = StreamQuality.hdWidth, session: URLSession = .shared) {
        self.realURL = realURL
        self.floor = floor
        self.session = session
    }

    /// Ассет с перехваченным мастером. Держать сам лоадер обязан вызывающий:
    /// `AVAssetResourceLoader.delegate` слабая ссылка.
    func asset() -> AVURLAsset {
        var components = URLComponents(url: realURL, resolvingAgainstBaseURL: false)
        components?.scheme = Self.scheme
        let asset = AVURLAsset(url: components?.url ?? realURL)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url, url.scheme == Self.scheme,
              let target = Self.originalURL(from: url, scheme: realURL.scheme) else { return false }
        session.dataTask(with: target) { [weak self] data, _, error in
            if let error {
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let data, !data.isEmpty else {
                loadingRequest.finishLoading(with: URLError(.badServerResponse))
                return
            }
            let master = String(decoding: data, as: UTF8.self)
            let body = self?.rewrite(master, base: target) ?? master
            if let info = loadingRequest.contentInformationRequest {
                info.contentType = "application/vnd.apple.mpegurl"
                info.contentLength = Int64(body.utf8.count)
                info.isByteRangeAccessSupported = false
            }
            loadingRequest.dataRequest?.respond(with: Data(body.utf8))
            loadingRequest.finishLoading()
        }.resume()
        return true
    }

    private func rewrite(_ master: String, base: URL) -> String {
        guard base == realURL else { return master }
        return StreamQuality.floored(master, minWidth: floor, base: base)
    }

    /// `kinotv-quality://host/path` → `https://host/path` той же схемой, что и
    /// настоящий мастер: поток может быть и `http`.
    private static func originalURL(from url: URL, scheme: String?) -> URL? {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = scheme ?? "https"
        return components?.url
    }
}
