import os
import SwiftUI

// 視聴の画面のうち macOS と iPad で共有するもの：映像・字幕・状態の表示・操作部・キー操作。
// 画面の器（macOS は視聴ウィンドウ、iPad は主画面に全画面で重ねる画面）は OS ごとのファイルの `ViewerView`

/// 視聴ウィンドウの ID
enum ViewerWindowID {
    static let main = "viewer"
}

/// 操作部の重ね出しの時間
enum ViewerOverlayTiming {
    /// マウスが止まってから（iPad はタップしてから）操作部を隠すまで
    static let hideDelay: Duration = .seconds(3)
    /// 位置・音声の表示を書き直す間隔
    static let refreshInterval: TimeInterval = 0.5
    /// 出し入れのアニメーション（窓の左上のボタンも同じ時間で出し入れする）
    static let fadeDuration: TimeInterval = 0.2
}

/// 操作部の出し入れ。出したら、しばらくして隠す
@MainActor
@Observable
final class ViewerOverlayState {
    /// 操作部を出しているか
    var isVisible = true
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    /// 出したまま止めている数（`hold` と `release`）
    @ObservationIgnored private var holds = 0

    /// 出して、`ViewerOverlayTiming.hideDelay` の後に隠す
    func show() {
        isVisible = true
        hide(after: ViewerOverlayTiming.hideDelay)
    }

    /// 出したまま止める（一覧の吹き出しを出している間。`release` で戻す）
    func hold() {
        holds += 1
        hideTask?.cancel()
        isVisible = true
    }

    /// `hold` を戻す。止めているものが無くなったら、出し直して `hideDelay` の後に隠す
    func release() {
        holds = max(0, holds - 1)
        if holds == 0 { show() }
    }

    func hide(after delay: Duration) {
        guard holds == 0 else { return }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            isVisible = false
        }
    }

    func cancel() {
        hideTask?.cancel()
    }

    /// 始めている・止めている・失敗・最後まで、のときは操作部を出し続ける
    static func keepsVisible(_ state: PlaybackState) -> Bool {
        !state.isAdvancing
    }

    /// 操作部を出しているか（出してからの数秒と、始めている・止めている・失敗・最後まで、のとき）
    func controlsShown(_ state: PlaybackState) -> Bool {
        isVisible || Self.keepsVisible(state)
    }
}

/// 再生の窓（画面）の中身：メディアなら OS の標準の再生画面、録画・ライブなら `ViewerStage`。
/// 窓は 1 つで共有し、中身だけを替える（同時には鳴らない。窓を閉じたときの後始末は外側の器が持つ）
struct ViewerContent: View {
    let overlay: ViewerOverlayState
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let media = environment.mediaPlayback {
            // ファイルが替わったら作り直す（前のファイルの AVPlayer を止める）
            MediaPlayerView(playback: media).id(media.url)
        } else {
            ViewerStage(overlay: overlay)
        }
    }
}

/// 映像・字幕・状態の表示と、操作部の重ね出し（視聴の画面の中身）。
/// 字幕は mirne の重ね出しを写した。
/// ライブ：位置のつまみ・←→ を隠し、操作部の左に局のメニューを出す
struct ViewerStage: View {
    @Environment(AppEnvironment.self) private var environment
    let overlay: ViewerOverlayState

    var body: some View {
        let playback = environment.playback
        ZStack {
            Color.black
            if let renderer = environment.renderer {
                VideoSurface(renderer: renderer)
            } else {
                Text("映像を表示できません（\(DeviceWording.thisDevice) では Metal が使えません）").foregroundStyle(.white)
            }
            CaptionOverlayView(model: environment.captions)
            stateOverlay(playback.state)
            liveOverlay
            if overlay.controlsShown(playback.state) {
                VStack {
                    Spacer()
                    ViewerControls(playback: playback, captions: environment.captions)
                        .environment(\.viewerOverlay, overlay)
                }
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: ViewerOverlayTiming.fadeDuration), value: overlay.isVisible)
    }

    /// ライブを始める前の表示（局の一覧を読んでいる・始められなかった）
    @ViewBuilder
    private var liveOverlay: some View {
        if environment.preparingLive {
            Label("局の一覧を読み込んでいます…", systemImage: "hourglass").viewerBadge()
        } else if let error = environment.liveStartError {
            ErrorBanner(error: error)
                .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)).padding()
        }
    }

    /// 始めている・待っている・失敗・最後まで、の表示（映像の真ん中）
    @ViewBuilder
    private func stateOverlay(_ state: PlaybackState) -> some View {
        switch state {
        case .starting(let stage):
            Label("\(stage.label)…", systemImage: "hourglass").viewerBadge()
        case .waiting:
            Label("受信を待っています…", systemImage: "hourglass").viewerBadge()
        case .failed(let error, let stage):
            let refused = isLiveRefused(error)
            let noPicture = isLiveNoPicture(error)
            VStack(alignment: .leading, spacing: 4) {
                if refused, let station = blockingRecordingStation {
                    // nasne が別の局を録画している：録画中の局しか見られないので、そこへ切り替えるボタンを出す
                    // （局をどう選んだか〔ライブのボタン・番組表・局のメニュー・キー〕によらない）
                    // ボタンは文の幅の中で横の中央に置く（板の幅は文で決まる）
                    VStack(alignment: .center, spacing: 4) {
                        ErrorBanner(error: ErrorPresentation(title: LiveRecordingConflict.title,
                                                             message: LiveRecordingConflict.message(LiveStationMenu.title(station))))
                        Button { environment.switchToRecordingStation() } label: {
                            Label(LiveRecordingConflict.switchTitle, systemImage: LiveSymbol.watch)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    }
                } else {
                    // ライブが映らず、nasne に B-CAS カードが入っていなかったら、そう出す（地上の局でも映らないので、契約の文言は当てはまらない）
                    ErrorBanner(error: noPicture && environment.bcasCardMissing ? ErrorText.liveNoBCASCard : error)
                    Text("（\(stage.label)の途中で止まりました）").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8)).padding()
            // ライブの配信が 511 で断られたら、nasne が録画中かを読む。時間内に映らなかったら、B-CAS カードが入っているかを読む
            .task(id: [refused, noPicture]) {
                if refused { await environment.refreshRecordingStation() }
                if noPicture { await environment.refreshBCASCardStatus() }
            }
        case .ended:
            Label("最後まで再生しました", systemImage: "checkmark.circle").viewerBadge()
        case .idle, .playing, .paused:
            EmptyView()
        }
    }
}

extension ViewerStage {
    /// ライブの配信が 511 で断られたか（ほかの機器が配信を使っている・nasne が別の局を録画している）
    fileprivate func isLiveRefused(_ error: ErrorPresentation) -> Bool {
        environment.playback.kind == .live && error.code == String(LivePlaybackErrors.inUseStatus)
    }

    /// ライブが時間内に映らなかったか（`LivePlaybackErrors.noPicture`）
    fileprivate func isLiveNoPicture(_ error: ErrorPresentation) -> Bool {
        environment.playback.kind == .live && error == ErrorText.present(LivePlaybackErrors.noPicture)
    }

    /// 断られた理由が録画のときの、録画中の局（見ようとした局と別の局を録画しているとき。そうでなければ nil）
    fileprivate var blockingRecordingStation: LiveStation? {
        guard let station = environment.recordingStation, environment.nowPlaying != .live(station.key) else { return nil }
        return station
    }
}

/// ライブの配信が、nasne の録画のために断られたときの文言
enum LiveRecordingConflict {
    static let title = "nasne が録画中です"
    static let switchTitle = "録画中の局に切り替える"

    static func message(_ station: String) -> String {
        "録画している間は、録画中の局（\(station)）しかライブで見られません。"
    }
}

extension EnvironmentValues {
    /// 操作部の並べ方（iOS 版の再生の画面が画面の縦横の比で決める。macOS の視聴ウィンドウはいつも 16:9 なので既定の中央に置く 1 段）
    @Entry var viewerControlsStyle = ViewerControlsStyle.centeredRow
    /// 操作部の出し入れ（一覧の吹き出しを出している間は隠さないように、操作部の中から止める）
    @Entry var viewerOverlay: ViewerOverlayState? = nil
    /// 画面の幅が狭いか（iPhone の縦向きなど。局の一覧を局名だけにする。iOS 版の再生の画面が配る）
    @Entry var viewerIsNarrow = false
    /// 操作部のボタンの並びを避ける、画面の端の安全領域（iOS 版の再生の画面が配る。映像と暗い帯は端まで広げたまま）
    @Entry var viewerControlsSafeArea = EdgeInsets()
}

extension View {
    /// 映像の上の小さな案内
    func viewerBadge() -> some View {
        padding(8).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6)).foregroundStyle(.white)
    }
}

extension View {
    /// 視聴の画面を出したとき・閉じたときの決まった手順（両 OS で共通。2026-12-12 に 2 つの写しをまとめた）：
    /// 出したらキーを受けて操作部を出し、閉じたら操作部の待ちを止め、ディスプレイを眠らせない頼みを外して視聴を終える。
    /// 出している間はディスプレイを眠らせないかを見回る。OS ごとの後始末（iOS の音声のセッション）は `onAppear`・`onDisappear` に渡す
    func viewerLifecycle(environment: AppEnvironment, overlay: ViewerOverlayState, focused: FocusState<Bool>.Binding,
                         isHidden: @escaping () -> Bool,
                         onAppear: @escaping () -> Void = {}, onDisappear: @escaping () -> Void = {}) -> some View {
        self
            .onAppear {
                focused.wrappedValue = true
                overlay.show()
                onAppear()
            }
            .onDisappear {
                overlay.cancel()
                environment.displaySleep.update(ViewerWindowID.main, blocking: false)
                environment.endViewing()
                onDisappear()
            }
            .task { await ViewerBehavior.watchDisplaySleep(environment, isHidden: isHidden) }
    }
}
