import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import Testing
import UniformTypeIdentifiers

// 大きく出す写真の開き方。

/// 左半分が黒・右半分が白の JPEG。`orientation` は EXIF の向き（6 は右へ 90 度回して見せる）
private func photo(width: Int, height: Int, orientation: Int = 1) throws -> Data {
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()),
                               [kCGImagePropertyOrientation: orientation] as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

@MainActor
@Suite("写真を開く")
struct MediaPhotoImageTests {
    private let url = URL(string: "http://192.0.2.1/photo.jpg")!

    private func request(_ url: URL, side: CGFloat = 400, isZoomed: Bool = false) throws -> PhotoImageRequest {
        try #require(PhotoImageRequest(url: url, viewSize: CGSize(width: side, height: 300), displayScale: 2, isZoomed: isZoomed))
    }

    private func width(_ model: MediaPhotoImageModel, _ url: URL) -> Int? {
        if case .loaded(let image) = model.state(for: url) { image.width } else { nil }
    }

    @Test("長辺の上限まで縮めて開き、元より大きくはしない。向き（EXIF）は直す")
    func decodes() throws {
        let data = try photo(width: 2000, height: 1000)
        let small = try #require(PhotoDecoder.image(from: data, maxPixels: 1024))
        #expect(small.width == 1024 && small.height == 512)
        #expect(PhotoDecoder.image(from: data, maxPixels: nil)?.width == 2000)
        #expect(PhotoDecoder.image(from: data, maxPixels: 4096)?.width == 2000)
        let rotated = try #require(PhotoDecoder.image(from: try photo(width: 2000, height: 1000, orientation: 6), maxPixels: nil))
        #expect(rotated.width == 1000 && rotated.height == 2000)
        #expect(PhotoDecoder.image(from: Data("写真でない".utf8), maxPixels: 1024) == nil)
    }

    @Test("画面の長辺の画素数を刻みに切り上げて頼み、拡大したら元の画素数のまま。画面の大きさが分からない間は頼まない")
    func requests() throws {
        #expect(try request(url).maxPixels == 1024)           // 400 × 2 = 800
        #expect(try request(url, side: 420).maxPixels == 1024)
        #expect(try request(url, side: 600).maxPixels == 1536)
        #expect(try request(url, isZoomed: true).maxPixels == nil)
        #expect(PhotoImageRequest(url: url, viewSize: .zero, displayScale: 2, isZoomed: false) == nil)
    }

    @Test("拡大すると元の画素数で開き直すが、取り直さない。元に戻しても、窓を小さくしても開き直さない")
    func zoomDoesNotFetchAgain() async throws {
        let data = try photo(width: 2000, height: 1000)
        let fetches = Mutex(0)
        let model = MediaPhotoImageModel { _ in
            fetches.withLock { $0 += 1 }
            return data
        }
        await model.show(try request(url))
        #expect(width(model, url) == 1024)
        await model.show(try request(url, isZoomed: true))
        #expect(width(model, url) == 2000)
        await model.show(try request(url))
        #expect(width(model, url) == 2000)
        #expect(fetches.withLock { $0 } == 1)
        // 次の写真へ送ると、頼みが来るまでは読み込み中（前の写真を出さない）
        let next = URL(string: "http://192.0.2.1/next.jpg")!
        #expect(width(model, next) == nil)
        await model.show(try request(next))
        #expect(width(model, next) == 1024)
        #expect(fetches.withLock { $0 } == 2)
    }

    @Test("取れない・写真でないデータは失敗にする")
    func failures() async throws {
        let unreachable = MediaPhotoImageModel { _ in throw URLError(.cannotConnectToHost) }
        await unreachable.show(try request(url))
        guard case .failed = unreachable.state(for: url) else { Issue.record("失敗になっていない"); return }
        let broken = MediaPhotoImageModel { _ in Data("写真でない".utf8) }
        await broken.show(try request(url))
        guard case .failed = broken.state(for: url) else { Issue.record("失敗になっていない"); return }
    }
}
