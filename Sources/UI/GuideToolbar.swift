import SwiftUI

// 番組表の上の帯（日付・「現在」・番組の検索など）

/// 番組表の上の帯を、高さだけの空きの上に重ねて置く器（2026-11-24）。
///
/// 番組表を送るたびに、窓の最小の大きさを求める処理（`NSHostingView.minSize`）が画面全体を測り直していて、
/// そのたびに帯の並べ方の候補（`ViewThatFits` の中の `CenteredRow`）を全部測り直していた（Mac でドラッグして送る間の、
/// メインスレッドの時間の約 2 割ずつ。2026-11-24 に Time Profiler で測った）。帯を重ねて置くと、外からは空き（高さだけ）しか測られない。
/// 帯の高さは帯を描いた後に測って空きに渡す（文字の大きさを変えたときなどに追いつく）
struct GuideToolbarSlot<Content: View>: View {
    @Binding var height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .top) {
                content
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
    }
}

/// 上の操作（日付・「現在」・番組の検索など）。送った位置の日付を出すので、送った量のうち「何日目か」だけを見る
struct GuideToolbar: View {
    /// 狭い幅の形（日付の曜日の括弧を省く）
    @Environment(\.usesCompactLayout) private var compact
    let days: [GuideDay]
    let scroll: GuideScrollState
    let moveDay: (Int) -> Void
    let showDay: (Int) -> Void
    let showNow: () -> Void
    /// 選べる放送の種類と、見ている種類（2 つ以上のときだけ日付の隣にメニューを出す）
    let bands: [Int]
    @Binding var band: Int
    /// 番組の検索の語と、欄に打てる状態か（iOS は帯の右に欄を置く。Mac は窓のタイトルの帯に置くので使わない）
    @Binding var searchText: String
    var searchFocused: FocusState<Bool>.Binding
    /// 帯の中央に出す画面の名前（iPhone の横向き。入らない機種では出さない）
    @Environment(\.mainBarTitle) private var title
    /// 上の帯に画面の操作も置いているか（そのときは「現在」を上の帯の左に出す）
    @Environment(\.mainTitleBarHasActions) private var titleBarHasActions
    /// 帯の中央に置く画面の切り替え（Mac。主画面が配る）
    @Environment(\.mainBarSwitcher) private var switcher

    var body: some View {
        Group {
            if let switcher {
                // 切り替えを中央に。入らなければ前後の日のボタンを省いた形も試す
                ViewThatFits(in: .horizontal) {
                    MainBarSwitcherRow(selection: switcher) {
                        HStack(spacing: ScreenActionBarLayout.spacing) { dayControls(showsSteppers: true) }
                    } trailing: { _ in
                        HStack(spacing: ScreenActionBarLayout.spacing) { trailingControls }
                    }
                    MainBarSwitcherRow(selection: switcher) {
                        HStack(spacing: ScreenActionBarLayout.spacing) { dayControls(showsSteppers: false) }
                    } trailing: { _ in
                        HStack(spacing: ScreenActionBarLayout.spacing) { trailingControls }
                    }
                }
            } else if let title {
                ViewThatFits(in: .horizontal) {
                    CenteredRow(spacing: ScreenActionBarLayout.spacing) {
                        HStack(spacing: ScreenActionBarLayout.spacing) { dayControls(showsSteppers: true) }
                        MainBarTitle(text: title)
                        HStack(spacing: ScreenActionBarLayout.spacing) { trailingControls }
                    }
                    rows
                }
            } else {
                rows
            }
        }
        // 録画・予約・情報の帯と同じ余白（狭い幅では段の高さを揃える）
        .screenActionBarPadding()
        // 入りきらなくても、帯の幅は画面の幅のまま（下の番組表を広げて左右にずらさない。2026-11-23）
        .frame(minWidth: 0, maxWidth: .infinity)
    }

    /// 名前を出さない帯。入らなければ前後の日のボタンを省く
    /// （ほかの部品を押しつぶさない。日は日付のメニューから選べる。iPad の窓をいちばん狭くしたとき。2026-11-23）
    private var rows: some View {
        ViewThatFits(in: .horizontal) {
            row(showsSteppers: true)
            row(showsSteppers: false)
        }
    }

    private func row(showsSteppers: Bool) -> some View {
        HStack(spacing: ScreenActionBarLayout.spacing) {
            dayControls(showsSteppers: showsSteppers)
            Spacer()
            trailingControls
        }
    }

    /// 左の日付の操作（「現在」・前後の日・日付）。「現在」はいちばん左（2026-11-24）。上の帯に画面の操作も置くとき
    /// （iPhone の縦向き・iPad の狭い分割）は、「現在」を上の帯の左に出すので、ここには置かない
    @ViewBuilder private func dayControls(showsSteppers: Bool) -> some View {
        let visible = min(scroll.visibleDay, max(days.count - 1, 0))
        // 今の時刻へ送る（2026-11-20 に「今」から改めた）
        if !titleBarHasActions {
            Button("現在", action: showNow)
                // 幅が足りなくても文字を折り返さない（帯の形を選ぶのは `rows`）
                .lineLimit(1)
                .fixedSize()
                .barButtonChrome()
        }
        // 前後の日（OS ごとの部品）
        if showsSteppers {
            GuideDaySteppers(canGoBack: !days.isEmpty && visible > 0,
                             canGoForward: !days.isEmpty && visible < days.count - 1,
                             move: moveDay)
        }
        Picker("日付", selection: Binding(get: { days.isEmpty ? nil : visible }, set: { if let index = $0 { showDay(index) } })) {
            ForEach(days.indices, id: \.self) { index in
                Text(compact ? GuideDayText.compact(days[index]) : ProgramGuide.dayLabel(days[index])).tag(Optional(index))
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
        // iOS はナビゲーションの帯のボタンと同じ形（OS ごと）
        .barMenuChrome()
        // 放送の種類（BS を受信している台だけ。日付のメニューと同じ形）
        if bands.count > 1 {
            Picker("放送", selection: $band) {
                ForEach(bands, id: \.self) { Text(GuideBands.label($0)).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .barMenuChrome()
        }
    }

    /// 右の操作（番組の検索の欄〔iOS〕・「ライブ」「設定」。「更新」と更新の時刻は 2026-11-24 に外した。開いている間は版数表を見回って取り直す）
    @ViewBuilder private var trailingControls: some View {
        if MainSearchPlacement.inScreenBar {
            // 窓が狭いときは検索の欄から縮める（録画の帯と同じ）
            BarSearchField(prompt: ProgramSearchLayout.prompt, text: $searchText, focused: searchFocused)
                .frame(minWidth: ProgramSearchLayout.fieldMinimumWidth, idealWidth: ProgramSearchLayout.fieldWidth,
                       maxWidth: ProgramSearchLayout.fieldWidth)
        }
        // 「ライブ」「設定」（上の帯の右端に置くとき〔iPhone の縦向き・iPad の狭い分割〕は出さない）
        MainBarAccessoryButtons()
    }
}

/// 前の日・次の日のボタンの 2 つ（器は OS ごとの `GuideDaySteppers`）
struct GuideDayStepButtons: View {
    let canGoBack: Bool
    let canGoForward: Bool
    let move: (Int) -> Void

    var body: some View {
        Button("前の日", systemImage: "chevron.left") { move(-1) }
            .disabled(!canGoBack)
        Button("次の日", systemImage: "chevron.right") { move(1) }
            .disabled(!canGoForward)
    }
}
