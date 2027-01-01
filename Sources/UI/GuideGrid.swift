import SwiftUI

// 番組表の格子（時刻の行・番組の欄・時刻の列・線）と、送った位置

/// 見えている局の列を読んで中身を作る。送った量を読むのはこの小さな view だけにし、番組表の画面全体を描き直さない
struct GuideVisibleColumns<Content: View>: View {
    let scroll: GuideScrollState
    /// 局の数（作る列をこの数に切る）
    let count: Int
    @ViewBuilder let content: (Range<Int>) -> Content

    var body: some View {
        content(scroll.visibleColumns.clamped(to: 0..<count))
    }
}

/// 送った量と、見えている大きさ
struct GuideScrollGeometry: Equatable {
    var offset: CGPoint
    var viewportSize: CGSize
}

/// 送った量。番組表の本体は読まず、時刻の列（`y`）・上の操作（`visibleDay`）・行の並び（`visibleRows`）・局の列（`visibleColumns`）だけが読む
/// （読む view だけが描き直される）
@MainActor
@Observable
final class GuideScrollState {
    /// 縦に送った量
    var y: CGFloat = 0
    /// 横に送った量（日付を替えるときに横の位置を保つためだけに使う。描き直しには使わない）
    @ObservationIgnored var x: CGFloat = 0
    /// 見えている高さ（日付のメニューで選んだ日の今の時刻を真ん中に出すためだけに使う。描き直しには使わない）
    @ObservationIgnored var viewportHeight: CGFloat = 0
    /// 画面の上端にある日（何日目か）。日が替わったときだけ変わる
    var visibleDay = 0
    /// 作る行（見えている行と前後の余分）。行の区切りを越えたときだけ変わる
    var visibleRows = 0..<GuideLayout.initialRows
    /// 作る局の列（見えている列と左右の余分）。列の区切りを越えたときだけ変わる。局の数では切らない（放送の種類を替えて局の数が
    /// 変わっても、送った量が変わらなければ呼ばれないので、使う側で局の数に切る）
    var visibleColumns = 0..<GuideLayout.initialColumns

    func update(_ geometry: GuideScrollGeometry, dayCount: Int, hourCount: Int) {
        y = geometry.offset.y
        x = geometry.offset.x
        viewportHeight = geometry.viewportSize.height
        let day = min(max(Int(geometry.offset.y / GuideLayout.dayHeight), 0), max(dayCount - 1, 0))
        if day != visibleDay { visibleDay = day }
        // 行は局名の行の下から始まるので、見えている範囲は送った量から見えている高さまで（局名の行のぶんは余分の行で足りる）
        let first = Int((geometry.offset.y / GuideLayout.hourHeight).rounded(.down)) - GuideLayout.overscanRows
        let last = Int(((geometry.offset.y + geometry.viewportSize.height) / GuideLayout.hourHeight).rounded(.up)) + GuideLayout.overscanRows
        let rows = min(max(first, 0), hourCount)..<min(max(last, 0), hourCount)
        if rows != visibleRows { visibleRows = rows }
        let columns = GuideLayout.visibleColumns(offsetX: geometry.offset.x, width: geometry.viewportSize.width)
        if columns != visibleColumns { visibleColumns = columns }
    }
}

/// 1 時間の行を並べる。行の位置は計算で決め（時刻の列と必ず揃う）、見えている行だけを作る。
///
/// 最初は `LazyVStack` に全部の行を並べたが、まだ作っていない行の高さを見積もりで置くので、「次の日」などで遠くへ送ると
/// 行の位置が計算とずれ、時刻の列と番組の欄が 1 時間ほど食い違った
struct GuideRows: View {
    let table: GuideTable
    let now: Date
    let genreStyle: GuideGenreStyle
    let palette: GuideGenrePalette
    /// 予約済みの印
    let marks: ScheduleMarks
    let scroll: GuideScrollState
    /// 番組を押した（局の列の番号と番組）
    let select: (Int, GuidePlacement) -> Void
    /// 押している番組（時刻をまたぐ番組は行ごとに欄を描くので、押している印をどの行の分にも出すために覚える）
    @State private var pressed: GuidePressedProgram?

    var body: some View {
        let rows = scroll.visibleRows.clamped(to: 0..<table.hours.count)
        let columns = scroll.visibleColumns.clamped(to: 0..<table.stations.count)
        ZStack(alignment: .topLeading) {
            // 全部の行の大きさの空き（送れる範囲を決める）
            Color.clear
                .frame(width: GuideLayout.contentWidth(stations: table.stations.count),
                       height: GuideLayout.hourHeight * CGFloat(table.hours.count))
            ForEach(Array(rows), id: \.self) { hour in
                GuideHourRow(hour: hour, start: table.span.start.addingTimeInterval(TimeInterval(hour) * 3600),
                             stations: table.stations, columns: columns, cells: table.hours[hour], now: now,
                             genreStyle: genreStyle, palette: palette, marks: marks, pressed: pressed) { station, placement in
                    // 番組を押したら詳細のシートを出す（選局はまだ無い。mirne mobile で足した）
                    select(station, placement)
                } press: { program, isDown in
                    if isDown {
                        pressed = program
                    } else if pressed == program {
                        pressed = nil
                    }
                }
                    .equatable()
                    .alignmentGuide(.top) { _ in -CGFloat(hour) * GuideLayout.hourHeight }
            }
        }
    }
}

/// 1 時間の行。全局の、その 1 時間にかかる番組の欄を並べる。
///
/// 行をまたぐ番組は、かかる行ごとに同じ大きさの欄を同じ位置に描いて、行の範囲で切る（つなぎ目はずれないので、1 つの欄に見える）。
/// 同じ内容なら描き直さない（今の時刻が進んでも、放送中・終わったが変わらない欄は描き直さない）
struct GuideHourRow: View, Equatable {
    let hour: Int
    /// この行の始まりの時刻
    let start: Date
    let stations: [GuideStation]
    /// 作る局の列（見えている列と左右の余分。`stations` の番号）
    let columns: Range<Int>
    /// 局ごとの、この 1 時間にかかる番組
    let cells: [[GuidePlacement]]
    let now: Date
    let genreStyle: GuideGenreStyle
    let palette: GuideGenrePalette
    /// 予約済みの印（mirne mobile で足した）
    let marks: ScheduleMarks
    /// 押している番組（無ければ nil）
    let pressed: GuidePressedProgram?
    /// 番組を押した（局の列の番号と番組）
    let select: (Int, GuidePlacement) -> Void
    /// 番組を押し始めた（true）・離した（false）
    let press: (GuidePressedProgram, Bool) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.hour == rhs.hour && lhs.start == rhs.start && lhs.now == rhs.now && lhs.stations == rhs.stations
            && lhs.columns == rhs.columns && lhs.cells == rhs.cells && lhs.genreStyle == rhs.genreStyle && lhs.palette == rhs.palette && lhs.marks == rhs.marks
            && lhs.pressed == rhs.pressed
    }

    /// この行の始まりからの分（行の中での番組の位置）
    private var startMinutes: Double { Double(hour * 60) }

    var body: some View {
        // 見えている列の欄だけを作る（時刻の列の幅の空きの右から、列の番号で位置を決める。時刻の列そのものはスクロールの外に重ねる）。
        // 前は全部の局の欄を並べていて、局の多い BS・CS で、放送の種類を替えた直後と縦に送ったときに待たされた（2026-12-03）
        ZStack(alignment: .topLeading) {
            // 位置の基準（中身の左端から全部の列の幅）。これが無いと、作った列のかたまりの左端が行の左端に寄せられ、
            // 列が左へずれて右の局が空いた（2026-12-03 に確かめで見つかった）
            Color.clear.frame(width: GuideLayout.contentWidth(stations: stations.count), height: GuideLayout.hourHeight)
            ForEach(Array(columns), id: \.self) { index in
                cell(stations[index], index: index, placements: cells.indices.contains(index) ? cells[index] : [])
                    .alignmentGuide(.leading) { _ in -GuideLayout.columnOffset(index) }
            }
        }
        .frame(width: GuideLayout.contentWidth(stations: stations.count), height: GuideLayout.hourHeight, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            if let y = Self.nowOffset(now, from: start, within: 3600) {
                GuideNowLine(width: nil).offset(y: y)
            }
        }
        .overlay(alignment: .top) {
            // 日の境目（朝 4 時。最初の日の始まりは局名の行の線と重なるので引かない）
            if hour > 0, hour % 24 == 0 { GuideDayBoundary() }
        }
    }

    private func cell(_ station: GuideStation, index: Int, placements: [GuidePlacement]) -> some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(station.coverage == nil ? AnyShapeStyle(.quaternary.opacity(0.4)) : AnyShapeStyle(.background))
            ForEach(placements) { placement in
                let program = GuidePressedProgram(station: index, eventID: placement.id)
                ProgramCell(placement: placement, isOnAir: placement.event.isOnAir(at: now),
                            hasEnded: placement.event.hasEnded(at: now),
                            scheduleMark: marks.mark(placement.event, on: station.entry), genreStyle: genreStyle,
                            genreColor: placement.event.genre.flatMap(palette.color(for:)),
                            isPressed: pressed == program) {
                    select(index, placement)
                } press: { isDown in
                    press(program, isDown)
                }
                    .equatable()
                    .offset(y: CGFloat(placement.offsetMinutes - startMinutes) * GuideLayout.pointsPerMinute)
            }
        }
        .frame(width: GuideLayout.columnWidth, height: GuideLayout.hourHeight, alignment: .topLeading)
        .clipped()
        .overlay(alignment: .leading) { GuideRule(axis: .vertical) }
    }

    /// 今の時刻の線の位置（`start` からの距離）。`length` 秒の間に入っていなければ nil
    static func nowOffset(_ now: Date, from start: Date, within length: TimeInterval) -> CGFloat? {
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= 0, elapsed < length else { return nil }
        return CGFloat(elapsed / 60) * GuideLayout.pointsPerMinute - 1
    }
}

/// 1 番組の欄。同じ内容なら描き直さない（押したときの処理は比べない）
private struct ProgramCell: View, Equatable {
    let placement: GuidePlacement
    let isOnAir: Bool
    let hasEnded: Bool
    /// 予約済みの印（時刻の横に赤い録画の印。一部だけ録るときは中の空いた印。予約していなければ nil）
    let scheduleMark: ScheduleMark?
    let genreStyle: GuideGenreStyle
    /// ジャンルの色。ジャンルが無い番組は nil（色を付けない）
    let genreColor: Color?
    /// この番組を押している（どの行の分の欄で押していても）
    let isPressed: Bool
    let select: () -> Void
    /// 押し始めた（true）・離した（false）
    let press: (Bool) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.placement == rhs.placement && lhs.isOnAir == rhs.isOnAir && lhs.hasEnded == rhs.hasEnded
            && lhs.scheduleMark == rhs.scheduleMark && lhs.genreStyle == rhs.genreStyle && lhs.genreColor == rhs.genreColor
            && lhs.isPressed == rhs.isPressed
    }

    private var event: BroadcastEvent { placement.event }
    private var height: CGFloat { CGFloat(placement.lengthMinutes) * GuideLayout.pointsPerMinute }

    /// 欄の背景。背景を塗る設定ならジャンルの淡い色、そうでなければ放送中の番組だけを強調色で塗る
    private var background: AnyShapeStyle {
        if genreStyle.paintsBackground {
            return genreColor.map { AnyShapeStyle($0.opacity(GuideGenreLayout.backgroundOpacity)) } ?? AnyShapeStyle(.clear)
        }
        return isOnAir ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(.clear)
    }

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: GuideScheduleMark.spacing) {
                    Text(event.start.map(ProgramDisplay.clock) ?? "")
                        .scaledFont(.caption, monospacedDigit: true)
                        .foregroundStyle(.secondary)
                    if let scheduleMark {
                        // 背景（ジャンルの色）・放送中の枠とぶつからないよう、時刻の横に小さく出す（2026-11-20 に決めた）
                        ScheduleMarkIcon(mark: scheduleMark, style: .caption2)
                    }
                }
                Text(event.title)
                    .scaledFont(.callout, weight: .semibold)
                    .multilineTextAlignment(.leading)
                if height >= GuideLayout.heightForDescription, !event.text.isEmpty {
                    Text(event.text)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .padding(.leading, genreStyle.showsStripe ? GuideGenreLayout.stripeWidth : 0)
            .frame(width: GuideLayout.columnWidth, height: height, alignment: .topLeading)
            .background(background)
            .overlay(alignment: .leading) {
                if genreStyle.showsStripe, let genreColor {
                    Rectangle().fill(genreColor).frame(width: GuideGenreLayout.stripeWidth)
                }
            }
            .opacity(hasEnded ? 0.55 : 1)
            .overlay {
                // 背景をジャンルの色で塗るときは、放送中の番組を塗らずに枠で示す。枠は帯と同じジャンルの色で描く
                // （ジャンルが無い番組は強調色）
                if isOnAir, genreStyle.paintsBackground {
                    Rectangle().strokeBorder(genreColor ?? Color.accentColor, lineWidth: GuideGenreLayout.onAirOutlineWidth)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .overlay(alignment: .top) { GuideRule(axis: .horizontal) }
            .opacity(isPressed ? GuideProgramPress.pressedOpacity : 1)
        }
        .buttonStyle(GuideProgramButtonStyle(press: press))
    }
}

/// 押している番組（局の列の番号と番組の event_id。event_id は局の中でだけ一意なので、列と組にする）
struct GuidePressedProgram: Equatable {
    let station: Int
    let eventID: UInt16
}

/// 番組の欄の押している間の印
enum GuideProgramPress {
    /// 押している間の欄の不透明度（体感の値。変えたら実機で確かめる）
    static let pressedOpacity = 0.6
}

/// 番組の欄のボタンの見た目。押している間の印は自分では付けず、押し始め・離したことを知らせるだけにする。
/// 時刻をまたぐ番組は 1 時間の行ごとに同じ欄を描いて行で切るので、OS の印（`.plain`）では押した行の分だけが
/// 明るくなり、帯のように見えた（2026-11-27）。印は番組表が覚えた「押している番組」から、どの行の分にも同じに付ける
private struct GuideProgramButtonStyle: ButtonStyle {
    let press: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, isPressed in press(isPressed) }
    }
}

/// スクロールの外に重ねる時刻の列。横には動かず、縦は送った量だけずらす。局名の行の下で切る。
///
/// 1.0.2 の後に一度、時刻の列を局の列と同じ横の並びの「左に留める見出し」にした。横に送るたびに並び全体（全局の番組の欄）の
/// 配置を計算し直すことになり、横のスクロールだけがもたついたので、スクロールの外へ出した
struct FloatingRuler<Content: View>: View {
    let scroll: GuideScrollState
    let top: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        content
            .offset(y: top - scroll.y)
            .frame(width: GuideLayout.rulerWidth, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .allowsHitTesting(false)
    }
}

/// 今の時刻の線。幅を渡さなければ行の幅いっぱい
struct GuideNowLine: View {
    let width: CGFloat?

    var body: some View {
        Rectangle()
            .fill(.red)
            .frame(width: width, height: 2)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .allowsHitTesting(false)
    }
}

/// 日の境目（朝 4 時）の線。1 時間ごとの区切り線より太く濃く引く
struct GuideDayBoundary: View {
    var body: some View {
        Rectangle()
            .fill(GuideLayout.dayBoundaryColor)
            .frame(height: GuideLayout.dayBoundaryThickness)
            .allowsHitTesting(false)
    }
}

/// 番組表の区切り線。overlay に `Divider` を置くと向きが定まらず、横線のつもりが列の中央に縦線として出たので、向きを決めて引く
struct GuideRule: View {
    let axis: Axis

    var body: some View {
        Rectangle()
            .fill(Color.separatorLine)
            .frame(width: axis == .vertical ? 1 : nil, height: axis == .horizontal ? 1 : nil)
    }
}

/// 予約済みの印
enum GuideScheduleMark {
    /// 赤い録画の印
    static let symbol = "record.circle"
    /// 番組の一部だけを録る予約（一部だけ重なるマニュアル予約）の印：中の空いた丸（2026-11-24）
    static let partSymbol = "circle"
    /// 時刻との間
    static let spacing: CGFloat = 3
}

/// 予約済みの印（番組表の欄と番組の検索の結果で共通。絵・色・読み上げ）
struct ScheduleMarkIcon: View {
    let mark: ScheduleMark
    /// 文字の大きさ（番組表の欄は小さく、検索の結果は少し大きく）
    let style: Font.TextStyle

    var body: some View {
        Image(systemName: mark == .whole ? GuideScheduleMark.symbol : GuideScheduleMark.partSymbol)
            .scaledFont(style)
            .foregroundStyle(.red)
            .accessibilityLabel(mark == .whole ? "予約済み" : "一部を予約済み")
    }
}
