import CoreGraphics

/// 表示のアスペクト比を保って、映像を画面（窓）に収める計算。
/// 描画（`VideoRenderer`）と字幕の重ね合わせ（`CaptionOverlay`）で共通（前は 2 か所に同じ式があった。2026-12-12 にまとめた）
enum VideoFit {
    /// 画面に対する映像の幅と高さの割合（1 未満の側に黒帯が入る）。画面の大きさが 0 なら (1, 1)
    static func fraction(displayAspect: Double, in size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: 1, height: 1) }
        let viewAspect = size.width / size.height
        if viewAspect > displayAspect {
            return CGSize(width: displayAspect / viewAspect, height: 1)
        }
        return CGSize(width: 1, height: viewAspect / displayAspect)
    }

    /// 画面の中に収めた映像の矩形（中央に置く）
    static func rect(displayAspect: Double, in size: CGSize) -> CGRect {
        let fraction = fraction(displayAspect: displayAspect, in: size)
        let width = size.width * fraction.width
        let height = size.height * fraction.height
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }
}
