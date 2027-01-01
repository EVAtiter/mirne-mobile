import SwiftUI

// 視聴の画面の操作部（macOS と iOS で共有）

/// 二重音声の選択肢の名前（mirne の DualMonoLabel と同じ）
enum DualMonoLabel {
    static func text(_ channel: DualMonoChannel) -> String {
        switch channel {
        case .main: "主音声"
        case .sub: "副音声"
        case .both: "主＋副"
        }
    }
}

/// 位置のつまみの下に出すチャプターの印
private struct ChapterMarks: View {
    let fractions: [Double]

    var body: some View {
        GeometryReader { geo in
            let inset = ChapterMarkLayout.trackInset
            let width = max(0, geo.size.width - 2 * inset)
            ForEach(Array(fractions.enumerated()), id: \.offset) { _, fraction in
                Capsule()
                    .fill(.white.opacity(ChapterMarkLayout.opacity))
                    .frame(width: ChapterMarkLayout.width, height: ChapterMarkLayout.height)
                    .position(x: inset + width * fraction, y: geo.size.height - ChapterMarkLayout.height / 2)
            }
        }
        .frame(height: ChapterMarkLayout.height)
        .offset(y: ChapterMarkLayout.height + ChapterMarkLayout.gap)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// チャプターの印の寸法（体感の値。画面で見て決める）
enum ChapterMarkLayout {
    static let width: CGFloat = 2
    static let height: CGFloat = 5
    /// つまみの下端から印までの間
    static let gap: CGFloat = 1
    static let opacity: Double = 0.7
    /// 溝の両端の内側の幅（つまみの半分。OS ごと）
    static var trackInset: CGFloat { ChapterMarkPlatform.trackInset }
}

/// 操作部の寸法（体感の値。画面で見て決める）
enum ViewerControlsMetrics {
    /// 操作部の左右・上下の余白（安全領域がこれより広ければ安全領域に合わせる）
    static let horizontalPadding: CGFloat = 14
    static let verticalPadding: CGFloat = 10
    /// ライブの 2 段の形の左右の余白（1 段目・2 段目とも画面の幅いっぱいに並ぶので、録画より広く取る）
    static let liveTwoRowsHorizontalPadding: CGFloat = 32
    /// 1 段の形のボタンの間・左右の組と真ん中の物の間
    static let rowSpacing: CGFloat = 14
    /// 2 段の形の 1 段目（再生の操作）のボタンの間
    static let transportSpacing: CGFloat = 30
    /// 2 段の形の 2 段目のボタンの間の最小（1 段目より 2 段目が広いときは、この間で並べて 1 段目より広げる）
    static let secondRowMinimumSpacing: CGFloat = 16
    /// 横向きの位置のつまみとボタンの段の間（チャプターの印がボタンに近すぎた。2026-11-23）
    static let centeredRowGap: CGFloat = 16
    /// 横向きの中央の再生の操作のボタンの間
    static let centeredTransportSpacing: CGFloat = 22
    /// 音量のつまみの幅（macOS）
    static let volumeSliderWidth: CGFloat = 90
    /// 2 段の形の段の間
    static let rowGap: CGFloat = 12
}

/// 操作部の並べ方
enum ViewerControlsStyle {
    /// 1 段で、真ん中の物を中央に置く（iPhone・iPad の横向き・macOS）。
    /// 録画：左に速さ〜ミュート（macOS は音量のつまみも）、中央に再生の操作、右端に時刻。
    /// ライブ：左端に「ライブ」の印と画質〜ミュート、中央に局のメニュー、右端に一時停止。
    /// 1 段に入らない幅（macOS の小さい窓など）では 2 段にする
    case centeredRow
    /// 2 段（iPhone・iPad の縦向き）
    case twoRows
}

/// 操作部の絵（文字の代わり。読み上げの名前は文字のまま）
enum ViewerControlsSymbol {
    /// 等速のときの速さのメニュー（ほかの速さのときは「1.5倍」の文字）
    static let rate = "gauge.with.dots.needle.67percent"
    /// 音声の切り替え（絵の横に「1/2」）
    static let audio = "waveform"
}

/// 映像の下に重ねる操作部（iPhone・iPad・macOS で同じ形。2026-11-23）。
/// 中央に置く 1 段の形（横長の画面）：左に速さ〜ミュート、中央に再生の操作（ライブは局のメニュー）、右端に時刻（ライブは一時停止）。
/// 2 段の形（縦長の画面と、1 段に入らない幅）：時刻を位置のつまみの両端に、1 段目に再生の操作を中央に大きく、2 段目に残りを等間隔に並べる（ボタンは減らさない）
struct ViewerControls: View {
    let playback: PlaybackController
    let captions: CaptionOverlayModel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.viewerControlsStyle) private var style
    @Environment(\.viewerControlsSafeArea) private var safeArea
    /// 位置のつまみを動かしている間の位置（離したら、そこへ飛ぶ）
    @State private var scrubbing: Double?
    /// 2 段の形の 1 段目の幅（2 段目をこの幅に並べる）
    @State private var firstRowWidth: CGFloat = 0
    /// 番組表にサブチャンネルも並べるか（ライブの局のメニューも従う）
    @AppStorage(GuideSettingsKey.showsSubchannels) private var showsSubchannels = GuideSettingsKey.defaultShowsSubchannels

    private var isLive: Bool { playback.kind == .live }
    private var twoRows: Bool { style == .twoRows }
    /// 操作部の左右の余白（ライブの 2 段の形は、両端の「ライブ」と一時停止が画面の端に寄りすぎたので広げる。2026-11-23）
    private var horizontalPadding: CGFloat {
        twoRows && isLive ? ViewerControlsMetrics.liveTwoRowsHorizontalPadding : ViewerControlsMetrics.horizontalPadding
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: ViewerOverlayTiming.refreshInterval)) { _ in
            Group {
                switch style {
                case .twoRows: twoRowBody
                // 1 段に入らない幅（真ん中の物と左右の組が重なる）では 2 段にする
                case .centeredRow: ViewThatFits(in: .horizontal) { centeredRowBody; twoRowBody }
                }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.white)
            .padding(.leading, max(horizontalPadding, safeArea.leading))
            .padding(.trailing, max(horizontalPadding, safeArea.trailing))
            .padding(.top, ViewerControlsMetrics.verticalPadding)
            // ホームインジケーターの上に置く（横向きで中央のボタンに線が重なった。2026-11-23）
            .padding(.bottom, max(ViewerControlsMetrics.verticalPadding, safeArea.bottom))
            .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
        }
    }

    /// 1 段で真ん中の物を中央に置く形（録画は再生の操作、ライブは局のメニュー）。左右の組を同じ幅にして、真ん中の物を画面の中央に置く
    private var centeredRowBody: some View {
        VStack(spacing: ViewerControlsMetrics.centeredRowGap) {
            if !isLive, let duration = recordingDuration {
                positionSlider(duration: duration)
            }
            CenteredRow(spacing: ViewerControlsMetrics.rowSpacing) {
                HStack(spacing: ViewerControlsMetrics.rowSpacing) {
                    if isLive {
                        liveBadge
                    } else {
                        rateMenu
                    }
                    qualityMenu
                    audioButton
                    dualMonoMenu
                    captionsButton
                    muteButton
                    volumeSlider
                }
                if isLive {
                    if let live = environment.live {
                        LiveStationMenu(live: live, current: currentStation, showsSubchannels: showsSubchannels) { environment.playLive($0) }
                    } else {
                        Color.clear.frame(width: 0, height: 0)
                    }
                    playPauseButton
                } else {
                    transportControls
                    timeText
                }
            }
        }
    }

    /// 2 段の形
    private var twoRowBody: some View {
        VStack(spacing: ViewerControlsMetrics.rowGap) {
            if !isLive {
                if let duration = recordingDuration {
                    HStack(spacing: 8) {
                        Text(PlaybackTimeFormat.text(scrubbing ?? playback.displaySeconds))
                        positionSlider(duration: duration)
                        Text(PlaybackTimeFormat.text(playback.durationSeconds))
                    }
                    .font(.footnote)
                    .monospacedDigit()
                } else {
                    // 長さの分からない録画は、つまみを出さず時刻だけ
                    timeText.font(.footnote)
                }
            }
            Group {
                if isLive {
                    // 左端に「ライブ」の印、中央に局のメニュー（長い局名は 1 行で切る）、右端に一時停止
                    HStack(spacing: ViewerControlsMetrics.rowSpacing) {
                        liveBadge
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let live = environment.live {
                            LiveStationMenu(live: live, current: currentStation, showsSubchannels: showsSubchannels,
                                            truncatesTitle: true) { environment.playLive($0) }
                        }
                        playPauseButton
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                } else {
                    transportControls
                        .font(.title2)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { firstRowWidth = $0 }
            // 2 段目は 1 段目と同じ幅に、両端を揃えて等間隔に並べる（画面の幅いっぱいでは間延びした。2026-11-23）
            SpreadRow(width: firstRowWidth, minimumSpacing: ViewerControlsMetrics.secondRowMinimumSpacing) {
                if !isLive {
                    rateMenu
                }
                qualityMenu
                audioButton
                dualMonoMenu
                captionsButton
                muteButton
                volumeSlider
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// 位置のつまみを出す録画の長さ（長さの分からない録画は nil）
    private var recordingDuration: Double? {
        guard let duration = playback.durationSeconds, duration > 0 else { return nil }
        return duration
    }

    /// 位置のつまみ。動かしている間は位置だけ変え、離したところで張り直す
    private func positionSlider(duration: Double) -> some View {
        Slider(value: Binding(get: { min(scrubbing ?? playback.displaySeconds ?? 0, duration) },
                              set: { scrubbing = $0 }),
               in: 0...duration) { editing in
            guard !editing, let target = scrubbing else { return }
            scrubbing = nil
            playback.seek(to: target)
        }
        .controlSize(.small)
        .tint(.white)
        // AppKit が描くので、明るい外観では暗い操作部の上で見えにくい（二重音声のメニューと同じ）
        .environment(\.colorScheme, .dark)
        .disabled(!playback.canSeek)
        // チャプターの位置の印（つまみの下に細い縦線。つまみは OS が描くので、溝の両端の内側の幅は体感の値で合わせる）
        .overlay(alignment: .bottom) {
            ChapterMarks(fractions: ChapterNavigation.fractions(environment.chapters, duration: duration))
        }
    }

    /// 速さのメニュー（録画だけ）
    private var rateMenu: some View {
        RateMenu(rate: playback.playbackRate, canChange: playback.canChangeRate) { playback.setRate($0) }
    }

    /// 画質のメニュー（選べる画質が 2 つ以上のときだけ）
    @ViewBuilder private var qualityMenu: some View {
        let qualities = environment.qualityChoices
        if qualities.count > 1 {
            QualityMenu(choices: qualities, current: playback.currentResource) { environment.switchQuality(to: $0) }
                .disabled(!environment.canChangeQuality)
        }
    }

    /// 音声の切り替え（音声が 2 本以上のときだけ）。2 段の形は絵と「1/2」
    @ViewBuilder private var audioButton: some View {
        let audio = playback.engine.audioStatus
        if audio.tracks.count > 1 {
            let position = (audio.selectedIndex ?? 0) + 1
            Button {
                playback.cycleAudio()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: ViewerControlsSymbol.audio)
                    Text("\(position)/\(audio.tracks.count)").monospacedDigit()
                }
            }
            .disabled(!playback.canChangeAudio)
            .help("音声を切り替える（A）")
            .accessibilityLabel("音声 \(position) / \(audio.tracks.count)")
        }
    }

    /// 二重音声の主・副（二重音声のときだけ。2 段の形でも文字のまま）
    @ViewBuilder private var dualMonoMenu: some View {
        if playback.engine.audioStatus.layout == .dualMono {
            ViewerChoiceMenu(choices: DualMonoChannel.allCases.map { channel in
                ViewerChoice(id: DualMonoLabel.text(channel), title: DualMonoLabel.text(channel),
                             isSelected: channel == playback.dualMonoChannel) { playback.selectDualMono(channel) }
            }) {
                Text(DualMonoLabel.text(playback.dualMonoChannel))
            }
            .disabled(!playback.canChangeDualMono)
            .help("二重音声の主・副を選ぶ")
        }
    }

    /// 字幕（字幕のある番組だけ）
    @ViewBuilder private var captionsButton: some View {
        if captions.isAvailable {
            Button { captions.isEnabled.toggle() } label: {
                Image(systemName: captions.isEnabled ? "captions.bubble.fill" : "captions.bubble")
            }
            .help(captions.isEnabled ? "字幕を消す（C）" : "字幕を出す（C）")
        }
    }

    /// アプリの中の音量のつまみ（macOS だけ。iPhone・iPad は端末の音量ボタンで変える）
    @ViewBuilder private var volumeSlider: some View {
        if ViewerControlsLayout.showsVolumeSlider {
            Slider(value: Binding(get: { Double(playback.volume) }, set: { playback.volume = Float($0) }), in: 0...1)
                .frame(width: ViewerControlsMetrics.volumeSliderWidth)
                .help("音量（⌘↑・⌘↓）")
        }
    }

    private var muteButton: some View {
        Button { playback.isMuted.toggle() } label: {
            Image(systemName: playback.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        }
        .help("ミュート（M）")
    }

    /// 一時停止・再開（ライブは止める・今の放送から見直す）
    private var playPauseButton: some View {
        Button {
            environment.togglePause()
        } label: {
            Image(systemName: playback.state == .paused ? "play.fill" : "pause.fill").frame(minWidth: 18)
        }
        .disabled(!playback.state.isInProgress)
        .help(isLive ? (playback.state == .paused ? "今の放送から見直す（スペース）" : "止める（スペース）") : "一時停止・再開（スペース）")
    }

    /// 再生の操作を中央に並べる形（2 段の 1 段目・横向き）：前のチャプター・10 秒戻る・一時停止・10 秒進む・次のチャプター
    private var transportControls: some View {
        HStack(spacing: twoRows ? ViewerControlsMetrics.transportSpacing : ViewerControlsMetrics.centeredTransportSpacing) {
            if hasChapters { previousChapterButton }
            backButton
            playPauseButton.font(twoRows ? .largeTitle : .title2)
            forwardButton
            if hasChapters { nextChapterButton }
        }
    }

    /// チャプターのある録画か（前後のチャプターのボタンを出す）
    private var hasChapters: Bool { !environment.chapters.isEmpty }

    private var previousChapterButton: some View {
        Button { environment.seekChapter(forward: false) } label: { Image(systemName: "backward.end.fill") }
            .disabled(!playback.canSeek)
            .help("前のチャプター（Shift + ←）")
    }

    private var nextChapterButton: some View {
        Button { environment.seekChapter(forward: true) } label: { Image(systemName: "forward.end.fill") }
            .disabled(!playback.canSeek)
            .help("次のチャプター（Shift + →）")
    }

    // 記号は 10 秒の形（SeekPolicy.skipSeconds を変えたら記号も合わせる。SF Symbols は 5・10・15・30 秒など）
    private var backButton: some View {
        Button { playback.skip(by: -SeekPolicy.skipSeconds) } label: { Image(systemName: "gobackward.10") }
            .disabled(!playback.canSeek)
            .help("\(Int(SeekPolicy.skipSeconds)) 秒戻る（←）")
    }

    private var forwardButton: some View {
        Button { playback.skip(by: SeekPolicy.skipSeconds) } label: { Image(systemName: "goforward.10") }
            .disabled(!playback.canSeek)
            .help("\(Int(SeekPolicy.skipSeconds)) 秒進む（→）")
    }

    /// 「0:00:00 / 0:00:00」
    private var timeText: some View {
        Text(PlaybackTimeFormat.text(scrubbing ?? playback.displaySeconds) + " / " + PlaybackTimeFormat.text(playback.durationSeconds))
            .monospacedDigit()
    }

    private var liveBadge: some View {
        Text("ライブ")
            .font(.caption.bold())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.red.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
            .fixedSize()
    }

    /// いま見ている局
    private var currentStation: LiveStationKey? {
        if case .live(let key) = environment.nowPlaying { return key }
        return nil
    }
}

/// 3 つを、真ん中の物が中央に来るように並べる（左の物は左端、右の物は右端）。
/// 要る幅は「左右の広いほう × 2 + 真ん中 + 間 × 2」（`ViewThatFits` はこの幅で入るかを見る）
struct CenteredRow: Layout {
    let spacing: CGFloat

    private func neededWidth(_ sizes: [CGSize]) -> CGFloat {
        guard sizes.count == 3 else { return sizes.reduce(0) { $0 + $1.width } }
        return max(sizes[0].width, sizes[2].width) * 2 + sizes[1].width + spacing * 2
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let needed = neededWidth(sizes)
        return CGSize(width: max(needed, proposal.width ?? needed), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[1].place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
    }
}

/// 決めた幅に、両端を揃えて等間隔に並べる（2 段の形の 2 段目）。
/// 中身が入りきらないときは、`minimumSpacing` の間で並べて幅を広げる（ボタンを減らさない）
struct SpreadRow: Layout {
    /// 並べる幅（0 なら中身と最小の間で決まる幅）
    let width: CGFloat
    let minimumSpacing: CGFloat

    private func naturalWidth(_ sizes: [CGSize]) -> CGFloat {
        sizes.reduce(0) { $0 + $1.width } + minimumSpacing * CGFloat(max(0, sizes.count - 1))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let height = sizes.map(\.height).max() ?? 0
        // 渡された幅より広げない（`width` は 1 つ前の描画で測った幅なので、回転の直後は前の向きの幅が残っている）
        let fitted = min(width, proposal.width ?? width)
        return CGSize(width: max(fitted, naturalWidth(sizes)), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        guard !sizes.isEmpty else { return }
        let total = sizes.reduce(0) { $0 + $1.width }
        // 1 つだけなら中央に置く
        if sizes.count == 1 {
            subviews[0].place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
            return
        }
        let spacing = max(minimumSpacing, (bounds.width - total) / CGFloat(sizes.count - 1))
        var x = bounds.minX
        for (subview, size) in zip(subviews, sizes) {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            x += size.width + spacing
        }
    }
}
