import SwiftUI

// 録画の一覧の行（録画・まとめ）と、行に付ける印

/// 一覧の 1 行
struct TitleRow: View {
    let title: RecordedTitle
    /// 視聴の状態（未再生は行の右端に青い丸、途中までは進み具合の棒と残り、見終わったものは印なし）
    let state: ViewingState
    /// この録画を削除している途中か（右端の印の代わりに回る印と「削除しています…」を出す）
    var isDeleting = false
    /// この録画の保護を切り替えている途中か（右端の印の代わりに回る印を出す）
    var isChangingProtection = false
    /// この録画を再生しているときの印（右端に出し、途中までの棒の代わりに再生の進み具合の棒を出す。再生していなければ nil）
    var playbackMark: RecordingPlaybackMark?
    /// 再生の進み具合（位置・長さ・残り）を読む（再生している行だけが 1 秒ごとに読む）
    var playbackProgress: () -> (value: Double, total: Double, remaining: Int)? = { nil }
    /// 狭い幅の形（2 行目を短くする）
    @Environment(\.usesCompactLayout) private var compact
    /// 行の頭のロゴ（狭い幅では、ロゴの出る局の局名を省く）
    @Environment(ChannelLogoImages.self) private var logos: ChannelLogoImages?

    var body: some View {
        // 右端の印は 2 行分の高さで縦の中央。未再生の丸と、削除している途中の回る印は同じ場所に出す（2026-11-22。前は番組名の左に青い点）
        HStack(spacing: 8) {
            // 左端に局のロゴ（2026-11-22）
            ChannelLogoSlot(key: title.channel?.logoKey)
            content.frame(maxWidth: .infinity, alignment: .leading)
            trailingMark
        }
    }

    @ViewBuilder
    private var trailingMark: some View {
        if isDeleting {
            // 狭い幅では回る印だけ（文は読み上げの名前に回す）
            if !compact { Text("削除しています…").scaledFont(.caption).foregroundStyle(.secondary) }
            ProgressView().controlSize(.regular)
                .accessibilityLabel("削除しています")
        } else if isChangingProtection {
            ProgressView().controlSize(.regular)
                .accessibilityLabel("保護を切り替えています")
        } else if let playbackMark {
            RecordingPlaybackSymbol(mark: playbackMark)
        } else if state == .unwatched {
            Image(systemName: "circle.fill")
                .font(.system(size: ViewingMark.unwatchedSymbolSize))
                .foregroundStyle(.blue)
                .frame(width: ViewingMark.trailingSlotWidth)
                .help("未再生")
                .accessibilityLabel("未再生")
        } else {
            // 未再生でない行も同じ幅を空け、行の右端をそろえる
            Color.clear.frame(width: ViewingMark.trailingSlotWidth, height: 1)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if title.isRecording { Badge(text: "録画中", tint: .red) }
                Text(ProgramTitleText.display(title.title)).lineLimit(1)
            }
            HStack(spacing: 8) {
                // 狭い幅では日時を短い形にし、局名は行の頭のロゴで分かるので省く（ロゴの無い局だけ出す。2026-11-23）
                if let start = title.displayStart {
                    Text(compact ? NasneDateText.compactDateTime(start) : NasneDateText.dateTime(start))
                }
                if let duration = RecordingFormat.duration(title.durationSeconds) { Text(duration) }
                if let channel = title.channelName, !(compact && showsLogo) { Text(channel).lineLimit(1) }
                if let quality = RecordingFormat.quality(title.desiredQualityMode) { Text(quality) }
                if title.isProtected { Image(systemName: "lock.fill").help("保護") }
            }
            .scaledFont(.caption).foregroundStyle(.secondary)
            if playbackMark != nil {
                // 再生している間は、再生の位置で棒と残りを描き直す（手元の記録は 30 秒ごとなので、それより細かく動かす）
                TimelineView(.periodic(from: .now, by: RecordingPlaybackTiming.progressInterval)) { _ in
                    if let progress = playbackProgress() {
                        HStack(spacing: 6) {
                            // 再生している行は棒と残りを文字と同じ色にして、止まっている行の淡い棒と見分ける。残りは視聴の画面の時刻と同じ書き方
                            ProgressView(value: progress.value, total: progress.total)
                                .progressViewStyle(.linear).controlSize(.mini)
                                .tint(.primary)
                                .frame(maxWidth: ViewingMark.progressWidth)
                            Text("残り \(PlaybackTimeFormat.text(Double(progress.remaining)))")
                                .scaledFont(.caption2, monospacedDigit: true).foregroundStyle(.primary)
                        }
                    }
                }
            } else if let position = state.resumeSeconds {
                HStack(spacing: 6) {
                    let bar = RecordingPlaybackProgress.values(position: position, duration: title.durationSeconds.map(Double.init))
                    ProgressView(value: bar?.value ?? 0, total: bar?.total ?? 1)
                        .progressViewStyle(.linear).controlSize(.mini)
                        .frame(maxWidth: ViewingMark.progressWidth)
                    if let remaining = RecordingFormat.remainingSeconds(state, duration: title.durationSeconds),
                       let text = RecordingFormat.duration(remaining) {
                        Text("残り \(text)").scaledFont(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// 行の頭にこの局のロゴが出ているか
    private var showsLogo: Bool {
        guard let key = title.channel?.logoKey else { return false }
        return logos?.images[key] != nil
    }
}

/// 一覧の行の視聴の印の大きさ
enum ViewingMark {
    /// 未再生の丸（`circle.fill`）の大きさ（体感の値。画面で見て決める）
    static let unwatchedSymbolSize: CGFloat = 10
    /// 行の右端の印の枠の幅（未再生でない行も空けて、右端をそろえる）
    static let trailingSlotWidth: CGFloat = 20
    /// 途中までの進み具合の棒の最大の幅
    static let progressWidth: CGFloat = 120
}

/// 録画の行の背景の塗り分け：視聴の状態とまとめの行を、文字の妨げにならないごく淡い色で見分ける（2026-11-22）。
/// 色は不透明度の低い重ね色にして、ライトとダークの両方で背景になじませる（ダークは少し濃くしないと見えない）。
/// 値は体感（画面で見て決める）。見終わった録画は塗らない
enum RecordingRowTint {
    /// 未再生：淡い青（右端の未再生の丸と同じ系統）
    static let unwatchedLight = 0.07
    static let unwatchedDark = 0.13
    /// 途中まで：淡い琥珀
    static let interruptedLight = 0.09
    static let interruptedDark = 0.11
    /// まとめの行：淡い藤色
    static let groupLight = 0.07
    static let groupDark = 0.12

    /// 録画の行の背景（塗らないなら nil で、一覧のもとの背景のまま）
    static func background(for state: ViewingState, scheme: ColorScheme) -> AnyView? {
        let dark = scheme == .dark
        switch state {
        case .unwatched: return layered(Color.blue.opacity(dark ? unwatchedDark : unwatchedLight))
        case .interrupted: return layered(Color.orange.opacity(dark ? interruptedDark : interruptedLight))
        case .completed: return nil
        }
    }

    /// まとめの行の背景
    static func groupBackground(scheme: ColorScheme) -> AnyView {
        layered(Color.purple.opacity(scheme == .dark ? groupDark : groupLight))
    }

    /// 行のもとの背景の上に淡い色を重ねる
    private static func layered(_ tint: Color) -> AnyView {
        AnyView(ZStack { Color.listRowBase; tint })
    }
}

/// 再生中の印（行の右端の枠）：再生している間は動く波形、止めている間は一時停止の印。色は文字と同じ（2026-11-29。初めはアクセントの色）
struct RecordingPlaybackSymbol: View {
    let mark: RecordingPlaybackMark

    var body: some View {
        Group {
            switch mark {
            case .playing:
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, options: .repeating)
            case .paused:
                Image(systemName: "pause.fill")
            }
        }
        .font(.system(size: RecordingPlaybackTiming.symbolSize))
        // 文字と同じ色（選んだ行では白になり、青い背景でも見える。アクセントの色は選んだ行に溶けた）
        .foregroundStyle(.primary)
        .frame(width: RecordingPlaybackTiming.symbolSlotWidth)
        .help(mark.label)
        .accessibilityLabel(mark.label)
    }
}

/// 再生中の印と棒の寸法・間隔（体感の値。画面で見て決める）
enum RecordingPlaybackTiming {
    /// 再生している行の棒と残りを描き直す間隔（「残り」の分の表示が変わる粒度。0.5 秒にしても見た目はほぼ同じ）
    static let progressInterval: TimeInterval = 1
    /// 再生中の印の大きさ（13 では小さすぎた）
    static let symbolSize: CGFloat = 18
    /// 再生中の印の枠の幅（大きくした印が入る幅。未再生の丸の枠より広い）
    static let symbolSlotWidth: CGFloat = 26
}

/// まとめの行：まとめの名前・件数・未再生の件数・いちばん新しい録画の日時（未再生は視聴の状態で数える）
struct GroupRow: View {
    let group: RecordingGroup
    /// 開いているか（左端の印の形）
    var isExpanded = false
    /// 閉じたまとめの中の録画を再生しているときの印（右端に出す。棒は出さない）
    var playbackMark: RecordingPlaybackMark?
    @Environment(\.textScale) private var textScale

    var body: some View {
        HStack(spacing: 8) {
            // 左端（録画の行の局のロゴと同じ場所・同じ大きさの枠）に開閉の印：閉じていれば重なった板、開いていれば塗った板。
            // 局のロゴは出さない。右端の「›」は先へ移るように見えるのでやめた（2026-11-22）
            Image(systemName: isExpanded ? "rectangle.stack.fill" : "rectangle.stack")
                .font(.system(size: ChannelLogoLayout.height(textScale: textScale) * GroupMarkLayout.symbolScale))
                .foregroundStyle(.secondary)
                .frame(width: ChannelLogoLayout.height(textScale: textScale) * ChannelLogoLayout.aspectRatio,
                       height: ChannelLogoLayout.height(textScale: textScale))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                // 未再生の印は番組名の後ろ（2026-11-21。前は番組名の前）
                HStack(spacing: 6) {
                    Text(group.name).lineLimit(1)
                    if group.unwatchedCount > 0 { Badge(text: "未再生 \(group.unwatchedCount)", tint: .blue).fixedSize() }
                }
                HStack(spacing: 8) {
                    Text("\(group.titles.count) 件")
                    if let latest = group.latestStart { Text("最新 " + NasneDateText.dateTime(latest)) }
                }
                .scaledFont(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let playbackMark { RecordingPlaybackSymbol(mark: playbackMark) }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isExpanded ? "開いている" : "閉じている")
        .accessibilityAddTraits(.isButton)
    }
}

/// まとめの行の開閉の印の寸法（体感の値）
enum GroupMarkLayout {
    /// 印の大きさ（ロゴの枠の高さに対する割合）
    static let symbolScale: CGFloat = 0.8
}

/// 小さな印
struct Badge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text).scaledFont(.caption2, weight: .bold).padding(.horizontal, 4).padding(.vertical, 1)
            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 3))
            .foregroundStyle(tint)
    }
}
