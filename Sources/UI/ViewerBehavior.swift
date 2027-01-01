import os
import SwiftUI

// 視聴の画面のキー操作と、ディスプレイを眠らせない見回り（macOS と iOS で共有）

/// 視聴ウィンドウで受けるキー（文字だけのキー。主ウィンドウの検索欄で打った文字では効かない）
enum ViewerKeys {
    /// 全画面の切り替え（録画・ライブ・メディアで同じ。メディアでもこちらで受ける）
    static let fullScreen = "f"
    /// 録画とライブで共通のキーと、ライブの数字キー（リモコンキー）
    /// "0" は ⌘0（標準の大きさに戻す）と、ライブのリモコンキー 10 の両方
    static let all: Set<KeyEquivalent> = Set([.space, "m", "a", "c", KeyEquivalent(Character(fullScreen)), "q", "s", "t", "0", .leftArrow, .rightArrow, .upArrow, .downArrow]
                                             + LiveRemoteKeys.keys.map { KeyEquivalent($0.character) })
}

/// ディスプレイのスリープの抑止の決まり
enum DisplaySleepTiming {
    /// 抑えるかを見直す間隔。再生の始まり・終わり・一時停止・最小化への追従はこの間隔まで遅れてよい
    /// （ディスプレイが眠るまでの時間は分の単位なので、数秒の遅れは見えない。mirne と同じ）
    static let checkInterval: Duration = .seconds(2)
}

/// 音量のキー操作の 1 回の変化
enum ViewerVolumeStep {
    static let increment: Float = 0.1
}

/// 視聴の画面の、OS に依らない振る舞い（キー操作・ディスプレイのスリープ）
@MainActor
enum ViewerBehavior {
    /// 窓の操作（全画面・常に最前面・標準の大きさ）。iPad には無いので nil
    struct WindowActions {
        let toggleFullScreen: () -> Void
        let toggleAlwaysOnTop: () -> Void
        let resetSize: () -> Void
    }

    /// キー操作。スペースで一時停止、←→ で 10 秒戻る・進む、M でミュート、A で音声の切り替え、C で字幕、⌘↑↓ で音量、Q で画質、S で速さ。
    /// macOS は F で全画面、T で常に最前面、⌘0 で標準の大きさ。
    /// ライブ：スペースで止めると受信を切り、再開すると今の放送から見直す。↑ で次の局・↓ で前の局、数字キーでリモコンキーの局
    static func handle(_ press: KeyPress, environment: AppEnvironment, window: WindowActions?) -> KeyPress.Result {
        let playback = environment.playback
        let command = press.modifiers.contains(.command)
        let live = playback.kind == .live
        switch press.key {
        case .space where !command:
            environment.togglePause()
        case .upArrow where !command && live:
            // ↑ で次の局、↓ で前の局（テレビのリモコンのチャンネルの ▲ ▼ と同じ向き）
            environment.stepLive(1)
        case .downArrow where !command && live:
            environment.stepLive(-1)
        case .leftArrow where live, .rightArrow where live:
            return .ignored
        case "m" where !command:
            playback.isMuted.toggle()
        case "a" where !command:
            playback.cycleAudio()
        case "q" where !command:
            // 次の画質へ（録画は元画質とモバイル、ライブは DR・3倍・モバイルを回る）
            environment.cycleQuality()
        case "s" where !command && !live:
            // 次の速さへ（1・1.25・1.5・2 倍を回る。録画中の録画は等速だけで、何もしない）
            playback.cycleRate()
        case "c" where !command:
            environment.captions.isEnabled.toggle()
        case KeyEquivalent(Character(ViewerKeys.fullScreen)) where !command:
            guard let window else { return .ignored }
            window.toggleFullScreen()
        case "t" where !command:
            // 常に最前面の切り替え（mirne と同じ T。全画面の間は切り替えない）
            guard let window else { return .ignored }
            window.toggleAlwaysOnTop()
        case "0" where command:
            // 標準の大きさに戻す（全画面の間は何もしない）
            guard let window else { return .ignored }
            window.resetSize()
        case .leftArrow where !command && press.modifiers.contains(.shift):
            // Shift + ←→：前後のチャプターへ（チャプターの無い録画では何もしない）
            environment.seekChapter(forward: false)
        case .rightArrow where !command && press.modifiers.contains(.shift):
            environment.seekChapter(forward: true)
        case .leftArrow where !command:
            playback.skip(by: -SeekPolicy.skipSeconds)
        case .rightArrow where !command:
            playback.skip(by: SeekPolicy.skipSeconds)
        case .upArrow where command:
            environment.stepVolume(up: true)
        case .downArrow where command:
            environment.stepVolume(up: false)
        default:
            guard live, !command, let number = LiveRemoteKeys.number(for: press.key.character) else { return .ignored }
            environment.selectLive(remoteKey: number)
        }
        return .handled
    }

    /// キーを受け、効いたら操作部を出す（両 OS で共通）
    static func handleKey(_ press: KeyPress, environment: AppEnvironment, window: WindowActions?,
                          overlay: ViewerOverlayState) -> KeyPress.Result {
        let result = handle(press, environment: environment, window: window)
        if result == .handled { overlay.show() }
        return result
    }

    /// 再生している間（一時停止中・窓をしまっているときを除く）、ディスプレイを眠らせない。
    /// 一時停止・最小化への追従は `DisplaySleepTiming.checkInterval` まで遅れてよい（mirne と同じ見直し方）
    static func watchDisplaySleep(_ environment: AppEnvironment, isHidden: () -> Bool) async {
        let playback = environment.playback
        while !Task.isCancelled {
            let playing = playback.state.isAdvancing
            environment.displaySleep.update(ViewerWindowID.main, blocking: playing && !isHidden())
            try? await Task.sleep(for: DisplaySleepTiming.checkInterval)
        }
        environment.displaySleep.update(ViewerWindowID.main, blocking: false)
    }
}
