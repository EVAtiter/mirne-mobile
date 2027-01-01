import CoreGraphics
import Foundation
import ImageIO
import Observation

/// 写真のデータを画像に開く。元の画素数のまま開くと、2,400 万画素の写真 1 枚で約 96 MB を使うので、要る大きさに縮めながら開く
enum PhotoDecoder {
    /// `maxPixels` は長辺の画素数の上限（nil なら元の画素数のまま。元より大きくはしない）。写真の向き（EXIF）は直して返す。開けなければ nil
    static func image(from data: Data, maxPixels: Int?) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let original = longSide(of: source) else { return nil }
        let options: [CFString: Any] = [
            // 埋め込みの縮小版は粗いことがあるので使わず、いつも元の画像から作る
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxPixels ?? original, original),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary)
    }

    private static func longSide(of source: CGImageSource) -> Int? {
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return max(width, height)
    }
}

/// 大きく出す写真に要る画像
struct PhotoImageRequest: Hashable {
    let url: URL
    /// 長辺の画素数（nil なら元の画素数のまま）
    let maxPixels: Int?

    /// 画面に合わせた大きさで出す間は画面の長辺まで、拡大したら元の画素数のまま。画面の大きさがまだ分からなければ nil
    init?(url: URL, viewSize: CGSize, displayScale: CGFloat, isZoomed: Bool) {
        let longSide = max(viewSize.width, viewSize.height) * displayScale
        guard longSide > 0 else { return nil }
        self.url = url
        maxPixels = isZoomed ? nil : Int((longSide / Self.pixelStep).rounded(.up) * Self.pixelStep)
    }

    /// 長辺の画素数の刻み（窓の大きさを少しずつ変える間に、何度も開き直さないように）
    static let pixelStep: CGFloat = 512
}

/// 大きく出す写真 1 枚の読み込み。取ったデータは出している間だけ持ち、大きさを変えて開き直すときに取り直さない
@MainActor
@Observable
final class MediaPhotoImageModel {
    enum State {
        case loading
        case loaded(CGImage)
        case failed
    }

    private var state = State.loading
    /// `state` がどの写真のものか
    private var url: URL?
    /// 今の画像を開いたときの頼み
    @ObservationIgnored private var shown: PhotoImageRequest?
    @ObservationIgnored private var fetched: (url: URL, data: Data)?
    private let fetch: @Sendable (URL) async throws -> Data

    init(fetch: @escaping @Sendable (URL) async throws -> Data = { try await URLSession.shared.data(from: $0).0 }) {
        self.fetch = fetch
    }

    /// その写真の今の状態（送った直後で、まだ頼みが来ていなければ読み込み中。前の写真を新しい写真の題で出さない）
    func state(for url: URL) -> State { url == self.url ? state : .loading }

    /// 頼みの画像を出す。同じ写真のもっと細かい画像を出していれば何もしない。同じ写真を開き直す間は、今の画像を出したままにする
    func show(_ request: PhotoImageRequest) async {
        if let shown, shown.url == request.url {
            if Self.covers(shown.maxPixels, request.maxPixels) { return }
        } else {
            shown = nil
            state = .loading
            url = request.url
        }
        do {
            let data: Data
            if let fetched, fetched.url == request.url {
                data = fetched.data
            } else {
                fetched = nil
                data = try await fetch(request.url)
                try Task.checkCancellation()
                fetched = (request.url, data)
            }
            // 開くのは重い（大きな写真で数百ミリ秒）ので、メインスレッドの外で行う
            let image = await Task.detached(priority: .userInitiated) { PhotoDecoder.image(from: data, maxPixels: request.maxPixels) }.value
            // ほかの写真へ送った・大きさが変わった後なら、次の頼みに任せる
            guard !Task.isCancelled else { return }
            if let image {
                shown = request
                state = .loaded(image)
            } else if shown == nil {
                state = .failed
            }
        } catch {
            if !Task.isCancelled, shown == nil { state = .failed }
        }
    }

    /// 長辺 `current` で開いた画像で、`needed` の頼みが足りるか（nil は元の画素数のまま）
    private static func covers(_ current: Int?, _ needed: Int?) -> Bool {
        guard let current else { return true }
        guard let needed else { return false }
        return current >= needed
    }
}
