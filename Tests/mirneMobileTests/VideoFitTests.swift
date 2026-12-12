import CoreGraphics
import Testing

@Suite("映像を画面に収める計算")
struct VideoFitTests {
    @Test("横長の窓では左右に、縦長の窓では上下に黒帯が入り、映像は中央に置かれる")
    func fitsAndCenters() {
        // 割り算の端数があるので、誤差を許して比べる
        func close(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1e-9 }
        let wide = VideoFit.rect(displayAspect: 16.0 / 9.0, in: CGSize(width: 2000, height: 900))
        #expect(close(wide.minX, 200) && close(wide.minY, 0) && close(wide.width, 1600) && close(wide.height, 900))
        let fraction = VideoFit.fraction(displayAspect: 16.0 / 9.0, in: CGSize(width: 2000, height: 900))
        #expect(close(fraction.width, 0.8) && close(fraction.height, 1))
        let tall = VideoFit.rect(displayAspect: 16.0 / 9.0, in: CGSize(width: 1600, height: 1200))
        #expect(tall == CGRect(x: 0, y: 150, width: 1600, height: 900))
    }

    @Test("画面の大きさが 0 なら、割合は全体・矩形は空")
    func zeroSize() {
        #expect(VideoFit.fraction(displayAspect: 4.0 / 3.0, in: .zero) == CGSize(width: 1, height: 1))
        #expect(VideoFit.rect(displayAspect: 4.0 / 3.0, in: .zero) == .zero)
    }
}
