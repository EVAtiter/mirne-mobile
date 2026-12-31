import AVKit
import SwiftUI

/// メディアの再生の画面（Mac：AVKit の `AVPlayerView`。標準の操作部・ピクチャ・イン・ピクチャ）。
/// 全画面は視聴ウィンドウの右上のボタンと F で切り替える（`AVPlayerView` は SwiftUI の窓を全画面に入れない窓と見て、
/// 全画面のボタンを出さなかった。2026-11-24。窓を切り替えた後に二つ目のボタンが出ないよう、こちらでは出さない）
struct MediaPlayerSurface: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = HidingControlsPlayerView()
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = false
        view.allowsPictureInPicturePlayback = true
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}

/// カーソルが外へ出たら操作部が隠れる `AVPlayerView`。
///
/// AVKit は、カーソルが操作部を出た知らせを受けたとき、カーソルが操作部の view の `visibleRect` の中にあれば知らせを無視する。
/// その view は自分の範囲で切らない（`clipsToBounds` が偽）ので `visibleRect` が窓全体になり、窓の中を通って出ると
/// 「操作部の上にいる」ままになって、窓の外へ出ても操作部が隠れなかった（2026-12-31・macOS 27）。
/// 操作部の view を自分の範囲で切り、`visibleRect` を操作部の大きさにする
final class HidingControlsPlayerView: AVPlayerView {
    private let pointerWatcher = PointerWatcher()
    /// 範囲で切った操作部の view（作り直されたら切り直す）
    private weak var clippedControls: NSView?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard pointerWatcher.view == nil else { return }
        pointerWatcher.view = self
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: pointerWatcher))
    }

    /// 操作部の view を範囲で切る。AVKit は操作部を後から作るので、カーソルが入った・動いたときに呼ぶ
    func clipControlsIfNeeded() {
        guard clippedControls?.window == nil, let controls = Self.controlsView(in: self) else { return }
        controls.clipsToBounds = true
        clippedControls = controls
    }

    /// 操作部の view：カーソルの出入りを自分でなく上の view に知らせている view。無ければ nil
    static func controlsView(in view: NSView, ancestors: [NSView] = []) -> NSView? {
        let reportsToAncestor = view.trackingAreas.contains { area in
            ancestors.contains { $0 === area.owner as AnyObject? }
        }
        if reportsToAncestor { return view }
        for subview in view.subviews {
            if let found = controlsView(in: subview, ancestors: ancestors + [view]) { return found }
        }
        return nil
    }

    /// カーソルの出入りと動きを受ける（`AVPlayerView` 自身の処理と混ざらないよう、別の物で受ける）
    private final class PointerWatcher: NSResponder {
        weak var view: HidingControlsPlayerView?

        override func mouseEntered(with event: NSEvent) { view?.clipControlsIfNeeded() }
        override func mouseMoved(with event: NSEvent) { view?.clipControlsIfNeeded() }
        override func mouseExited(with event: NSEvent) {}
    }
}
