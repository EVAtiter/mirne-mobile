import SwiftUI

// 選んだ録画のカード（再生・保護・削除のボタンと、番組の情報）

/// 録画のカードの狭い幅の絵
enum RecordingCardSymbol {
    /// 「モバイル」の再生のボタン（三角の右に並べる）
    static let mobile = "iphone"
    /// 三角と携帯電話の絵の間
    static let mobileSpacing: CGFloat = 4
    /// 「最初から」の再生のボタン（頭へ戻って再生する、の形）
    static let fromStart = "arrow.counterclockwise"
}

/// 録画のカードのボタンの並び（体感の値。実機で見て決める）
enum CardActionLayout {
    /// 画質ごとの再生のボタンと「最初から」の間（1 段・2 段のどちらでも同じ。中ほどへは離さない）
    static let fromStartGap: CGFloat = 12
}

/// 折りたためる区画の見出し：見出しを押すと開け閉めする。右の矢印は開いていれば下向き。
/// `Section(isExpanded:)` は grouped の Form で開閉の印を出さなかった（AX で見えなかった）ので、見出しをボタンにした。iPad でも押せる
struct CollapsibleSectionHeader: View {
    let title: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            withAnimation(.easeInOut(duration: CollapsibleSectionLayout.animationDuration)) { isExpanded.toggle() }
        } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isExpanded ? "\(title)を閉じる" : "\(title)を開く")
        .accessibilityLabel(title)
        .accessibilityValue(isExpanded ? "開いている" : "閉じている")
    }
}

/// 折りたためる区画の寸法
enum CollapsibleSectionLayout {
    /// 開け閉めの動きの長さ（体感の値）
    static let animationDuration: Double = 0.2
}

/// 保護の切り替えの名前と絵（カードのボタンと右クリック・長押しのメニューで同じものを使う）。
/// 絵は今の状態（保護ありは閉じた鍵・保護なしは開いた鍵）、名前は押すとすること（「保護」／「解除」）。
/// 絵も名前もすることにすると、保護していないのに閉じた鍵が出て、状態が逆に見えた（2026-11-22）
struct RecordingProtectionLabel: View {
    static let protectTitle = "保護"
    static let unprotectTitle = "解除"
    let isProtected: Bool

    var body: some View {
        Label(isProtected ? Self.unprotectTitle : Self.protectTitle, systemImage: isProtected ? "lock" : "lock.open")
    }
}

/// 録画のカード：情報と、再生・保護・削除のボタン。再生の res は持っているが、アドレスは画面に出さない
struct TitleCard: View {
    let title: RecordedTitle
    /// 視聴の状態
    let state: ViewingState
    /// 再生のボタン（視聴の画面を開けない・再生できる画質が無ければ nil で、ボタンを出さない）
    let panel: RecordingPlayPanel?
    /// 再生のボタンを押せない理由（押せるなら nil。押せないときはボタンを灰色にし、理由を説明に出す）
    let playDisabledReason: String?
    /// 続きの位置（途中まで見た録画だけ。ボタンの説明に出す）
    let resume: Double?
    let play: (RecordingPlayAction) -> Void
    /// 保護を切り替えられない理由（切り替えられるなら nil）
    let protectionBlocker: RecordingProtection.Blocker?
    /// この録画の保護を切り替えている途中か（ボタンに回る印を出す）
    let isChangingProtection: Bool
    let toggleProtection: () -> Void
    /// 消せない理由（消せるなら nil）
    let deletionBlocker: RecordingDeletion.Blocker?
    let delete: () -> Void
    /// 録画を止める（録画中の録画だけ。あれば削除のボタンの代わりに出す）
    let stopRecording: (() -> Void)?
    let close: () -> Void
    /// nasne に届くか（つながっていない間は録画を止めるボタンを押せなくする。予約・番組表の画面と同じ）
    @Environment(\.nasneLink) private var link
    /// 「情報」「詳細」の区画を開いているか（保存して、録画を選び直しても起動し直しても引き継ぐ）
    @AppStorage(RecordingsSettingsKey.detailInfoExpanded) private var infoExpanded = true
    @AppStorage(RecordingsSettingsKey.detailLongExpanded) private var longExpanded = true

    var body: some View {
        SelectionCardContent(title: ProgramTitleText.display(title.title), close: close) {
            if let description = title.description, !description.isEmpty {
                Text(description).scaledFont(.callout).textSelection(.enabled)
            }
            // 題の下に概要（見出しなし）、その下に局〜保護をまとめた「情報」と「詳細」の区画。どちらも折りたためる（前の情報の欄と同じ）
            VStack(alignment: .leading, spacing: 6) {
                CollapsibleSectionHeader(title: "情報", isExpanded: $infoExpanded)
                    .scaledFont(.callout, weight: .semibold)
                if infoExpanded {
                    VStack(alignment: .leading, spacing: 4) {
                        if let channel = title.channelName { SelectionCardField("局", value: channel) }
                        if let start = title.displayStart {
                            SelectionCardField("日時", value: NasneDateText.dateTime(start))
                        }
                        if let duration = RecordingFormat.duration(title.durationSeconds) { SelectionCardField("長さ", value: duration) }
                        if !title.genres.isEmpty { SelectionCardField("ジャンル", value: title.genres.joined(separator: "・")) }
                        if let quality = RecordingFormat.quality(title.desiredQualityMode) { SelectionCardField("画質", value: quality) }
                        if !title.playableResources.isEmpty {
                            // ムーブ専用の res は再生に使わないので並べない
                            SelectionCardField("再生できる画質",
                                               value: title.playableResources.map { RecordingFormat.resourceQuality($0.quality) }.joined(separator: "・"))
                        }
                        if let copies = RecordingFormat.copyCount(title.copyCountRemaining) { SelectionCardField("残りコピー回数", value: copies) }
                        SelectionCardField("視聴", value: RecordingFormat.viewing(state, duration: title.durationSeconds))
                        if title.isProtected { SelectionCardField("保護", value: "あり") }
                    }
                }
            }
            if let long = title.longDescription, !long.isEmpty {
                // 改行は CR で届くことがある。Text は CR も改行として出す
                VStack(alignment: .leading, spacing: 6) {
                    CollapsibleSectionHeader(title: "詳細", isExpanded: $longExpanded)
                        .scaledFont(.callout, weight: .semibold)
                    if longExpanded {
                        Text(long).scaledFont(.callout).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        } actions: {
            // 1 段に収まらなければ、保護と削除を下の段の右へ回す（ボタンの名前が折り返して 2 行になっていた）
            // 1 段に収まるときは、「最初から」を画質ごとの再生のボタンから離し、残りの幅の中ほどに置く（右へ寄せても「保護」とは
            // くっつけない。最も右でも「最初から」の右端が「保護」の左端まで）。「保護」は「削除…」の左隣
            // 「最初から」は再生のボタンから決まった間で置く（中ほどに置くと iPhone の横向きで浮いて見えた。2026-11-23）
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    playButtons
                    fromStartButton.padding(.leading, CardActionLayout.fromStartGap - 8)
                    Spacer(minLength: 8)
                    protectButton
                    deleteOrStopButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        playButtons
                        fromStartButton.padding(.leading, CardActionLayout.fromStartGap - 8)
                    }
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        protectButton
                        deleteOrStopButton
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var playButtons: some View {
        if case .actions(let actions, _) = panel {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                let button = Button { play(action) } label: {
                    if action.resource.quality == TitleResource.mobileQuality {
                        // 「モバイル」は携帯電話の絵にする（文字では間延びして見えた。2026-11-23。どの OS も）
                        HStack(spacing: RecordingCardSymbol.mobileSpacing) {
                            Image(systemName: "play.fill")
                            Image(systemName: RecordingCardSymbol.mobile)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(action.buttonLabel ?? action.label)
                    } else {
                        // 三角の絵で再生と分かるので、名前は画質だけ（2026-11-21）
                        Label(action.buttonLabel ?? action.label, systemImage: "play.fill").lineLimit(1)
                    }
                }
                .fixedSize()
                .disabled(playDisabledReason != nil)
                .help(playDisabledReason ?? resume.map { "続きから再生（\(PlaybackTimeFormat.text($0)) から）" } ?? "番組の開始から再生")
                if index == 0 { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
            }
        }
    }

    /// 「最初から」（続きのある録画だけ）
    @ViewBuilder
    private var fromStartButton: some View {
        if case .actions(_, let fromStart?) = panel {
            Button { play(fromStart) } label: {
                // 絵だけ（読み上げの名前は文字のまま）
                Image(systemName: RecordingCardSymbol.fromStart)
            }
            .accessibilityLabel(fromStart.label)
                .lineLimit(1).fixedSize()
                .buttonStyle(.bordered)
                .disabled(playDisabledReason != nil)
                .help(playDisabledReason ?? "番組の開始から再生（元画質）")
        }
    }

    /// 「保護」／「解除」（鍵の絵は今の状態）。切り替えている途中は、鍵の絵の代わりに回る印を出す。
    /// 行の右端にも回る印を出す（右クリック・長押しのメニューで切り替えたときは、カードを開いていないことがあるため）
    private var protectButton: some View {
        Button(action: toggleProtection) {
            if isChangingProtection {
                // 回る印だけ（鍵の絵のボタンと同じ幅に近づける）
                ProgressView().controlSize(.small)
            } else {
                // どの OS・幅でも鍵の絵だけ（絵は今の状態。2026-11-23。名前は読み上げと説明に回す）
                RecordingProtectionLabel(isProtected: title.isProtected)
                    .labelStyle(.iconOnly)
            }
        }
        .accessibilityLabel(title.isProtected ? RecordingProtectionLabel.unprotectTitle : RecordingProtectionLabel.protectTitle)
        .lineLimit(1).fixedSize()
        .buttonStyle(.bordered)
        .disabled(protectionBlocker != nil)
        .help(protectionBlocker?.text ?? (title.isProtected ? "保護を解除する（削除できるようになる）" : "保護する（削除できなくなる）"))
    }

    /// 録画中の録画は録画を止めるボタン、それ以外は削除のボタン（同じ位置）
    @ViewBuilder private var deleteOrStopButton: some View {
        if let stopRecording {
            Button(role: .destructive, action: stopRecording) {
                Image(systemName: RecordingStop.symbol)
            }
            .accessibilityLabel(RecordingStop.actionTitle)
            .buttonStyle(.bordered)
            .lineLimit(1).fixedSize()
            .disabled(link != .online)
            .help(RecordingStop.buttonHelp)
        } else {
            deleteButton
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive, action: delete) {
            // ゴミ箱の絵だけ（2026-11-23。どの OS も）
            Image(systemName: CardDeleteSymbol.name)
        }
        .accessibilityLabel("削除…")
        // 鍵のボタンと同じく地のあるボタンにする（絵だけでは押せるものに見えにくい）
        .buttonStyle(.bordered)
            .lineLimit(1).fixedSize()
            .disabled(deletionBlocker != nil)
            .help(deletionBlocker?.text ?? "この録画を削除する")
    }
}
