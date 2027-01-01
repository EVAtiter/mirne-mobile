import SwiftUI

// 番組表の寸法（列の幅・1 分の高さ・狭い幅の形）

/// 番組表の画面の寸法。
enum GuideLayout {
    /// 主ウインドウの文字の倍率（mirne mobile で足した）。列の幅・1 分の高さ・時刻の列の幅・ロゴ・概要を出す高さに掛ける。
    /// 主ウインドウ（`MainView`）が番組表を作る前に書き、倍率が変わったら番組表を作り直す（`.id`）。
    /// 寸法は表のあちこち（行・欄・スクロールの計算）が静的に読むので、環境の値で配らずここに置いた。書くのは主スレッドだけ
    nonisolated(unsafe) static var scale: CGFloat = MainTextSize.standardScale
    /// 1 分の高さ。1 時間で 180 pt（30 分の番組に番組名が 2〜3 行入る）。倍率を掛ける
    static var pointsPerMinute: CGFloat { basePointsPerMinute * scale }
    private static let basePointsPerMinute: CGFloat = 3
    /// 1 時間の行の高さ（番組表は 1 時間ずつの行で並べる）
    static var hourHeight: CGFloat { 60 * pointsPerMinute }
    /// 1 日（朝 4 時から翌朝 4 時）の高さ
    static var dayHeight: CGFloat { 24 * hourHeight }
    /// 狭い幅（iPhone の縦向きなど）のときの局の列の幅。主画面が番組表を作る前に書く（`apply`）。nil なら広い幅
    nonisolated(unsafe) static var compactColumnWidth: CGFloat?
    /// 局の列の幅（倍率を掛ける。狭い幅では画面に決まった数の局が収まる幅）
    static var columnWidth: CGFloat { compactColumnWidth ?? (baseColumnWidth * scale).rounded() }
    private static let baseColumnWidth: CGFloat = 168
    /// 左の時刻の列の幅（倍率を掛ける。狭い幅では詰める）
    static var rulerWidth: CGFloat { ((compactColumnWidth == nil ? baseRulerWidth : baseCompactRulerWidth) * scale).rounded() }
    private static let baseRulerWidth: CGFloat = 32
    /// 狭い幅の時刻の列の幅（2026-11-23。時と日付〔縮めて入れる〕が入る幅。体感の値）
    private static let baseCompactRulerWidth: CGFloat = 22
    /// 局名の横に出すロゴの高さ（nasne のロゴは 64×36。縦横比はそのまま。mirne mobile で足した）
    static var logoHeight: CGFloat { baseLogoHeight * scale }
    private static let baseLogoHeight: CGFloat = 18
    /// 番組の欄に時刻と番組名に加えて概要も出す高さ（倍率を掛ける）
    static var heightForDescription: CGFloat { baseHeightForDescription * scale }
    private static let baseHeightForDescription: CGFloat = 72
    /// 開いたとき・「現在」を押したとき、今の時刻の何時間前から見せるか
    static let hoursBeforeNow = 1
    /// 今の時刻へ送った後、送った位置を守る時間。番組表を開き直すと（Mac）、送った 0.1 秒ほど後に位置がいちばん上へ戻されることがあり、
    /// この間に位置がずれたら送り直す（2026-12-07 に、戻されて 4 時の番組表が出るのを見つけた。戻すのは SwiftUI の中で、こちらからは止められない）。
    /// 戻されるのは送ってから 0.1〜0.4 秒の間だったので、余裕を見た値。体感に関わるので、変えるときは実機で確かめる
    static let scrollSettleDuration: TimeInterval = 1.0
    /// 送り先が覚えている値と同じ位置へ送り直すときに、ずらす量。位置がいちばん上へ戻されても、SwiftUI が覚えている送り先の値
    /// （`ScrollPosition.point`）が前の値のまま残ることがあり、同じ値へ送っても何もしない（2026-12-12 に、mirne で 4 時のまま止まるのを見つけた）。
    /// 値を変えるために少しだけずらす。目に見えない量にする
    static let scrollNudge: CGFloat = 0.5
    /// 局名の行・時刻の列・左上の角の背景。番組の欄（白・ジャンルの色）と分けて、表の枠として見せる。
    /// 3 つとも同じ不透明の色にする（局名の行は半透明の `.bar`、時刻の列は白で揃っていなかった。時刻の列は番組の欄の上に重なるので、透けない色が要る）
    static var frameBackground: Color { Color.windowBackground }
    /// 日の境目（朝 4 時）の線の太さ。1 時間ごとの区切り線（1 pt）と見分けられる太さにする
    static let dayBoundaryThickness: CGFloat = 2
    /// 日の境目の線の色。区切り線（`separatorColor`）より濃くする
    static var dayBoundaryColor: Color { Color.secondaryLabelText }
    /// 画面に見えている行の前後に、余分に作っておく行の数（送り始めたときに、作るのが間に合わず空いて見えないように）
    static let overscanRows = 1
    /// 送った量がまだ分からないうちに作る行の数（開いた直後。すぐに見えている行へ置き換わる）
    static let initialRows = 8
    /// 番組表の中身の幅（時刻の列の幅の空きと、全部の局の列）
    static func contentWidth(stations: Int) -> CGFloat {
        rulerWidth + columnWidth * CGFloat(stations)
    }

    /// 局の列 `index` の左端（中身の左端から。時刻の列の幅の空きの右）
    static func columnOffset(_ index: Int) -> CGFloat {
        rulerWidth + columnWidth * CGFloat(index)
    }

    /// 横に `offsetX` 送り、幅 `width` が見えているときに作る局の列（左右に `overscanColumns` の余分。局の数では切らない）
    static func visibleColumns(offsetX: CGFloat, width: CGFloat) -> Range<Int> {
        let first = Int(((offsetX - rulerWidth) / columnWidth).rounded(.down)) - overscanColumns
        let last = Int(((offsetX + width - rulerWidth) / columnWidth).rounded(.up)) + overscanColumns
        return max(first, 0)..<max(last, max(first, 0))
    }

    /// 画面に見えている局の列の左右に、余分に作っておく列の数（行の `overscanRows` と同じ考え方）
    static let overscanColumns = 1
    /// 送った量がまだ分からないうちに作る列の数（開いた直後。広い窓でも足りる数。すぐに見えている列へ置き換わる）
    static let initialColumns = 12
}

/// 狭い幅の番組表（iPhone の縦向きなど）
enum GuideCompactLayout {
    /// 画面の幅に収める局の数（2026-11-23。3 局は列が狭すぎるので 2 局。横向きなど広いときは広い幅の列の幅のまま）
    static let visibleColumns: CGFloat = 2
}

/// 狭い幅の帯の日付の表記
enum GuideDayText {
    /// 「11/4 水」（「11/4(水)」の括弧を省いて空白でつなぐ。帯の幅を稼ぐため。2026-11-23）
    static func compact(_ day: GuideDay) -> String {
        ProgramGuide.dayLabel(day).replacingOccurrences(of: "(", with: " ").replacingOccurrences(of: ")", with: "")
    }
}

/// 番組表の寸法の組（変わったら番組表を作り直す鍵）
struct GuideSizing: Hashable {
    let scale: CGFloat
    let compactColumnWidth: CGFloat?
}

extension GuideLayout {
    /// 番組表の寸法を書く（主画面が番組表を作る前に。書くのは主スレッドだけ）。
    /// `compactWidth` は狭い幅のときの画面の幅（広い幅では nil）。狭い幅では、時刻の列を詰め、局の列を画面に決まった数だけ収まる幅にする
    static func apply(textScale: CGFloat, compactWidth: CGFloat?) -> GuideSizing {
        if scale != textScale { scale = textScale }
        var column: CGFloat?
        if let compactWidth {
            let ruler = (baseCompactRulerWidth * textScale).rounded()
            let fitted = ((compactWidth - ruler) / GuideCompactLayout.visibleColumns).rounded(.down)
            column = min((baseColumnWidth * textScale).rounded(), fitted)
        }
        if compactColumnWidth != column { compactColumnWidth = column }
        return GuideSizing(scale: textScale, compactColumnWidth: column)
    }
}
