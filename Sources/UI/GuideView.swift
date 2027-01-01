import os
import SwiftUI

// mirne の `Sources/mirne/GuideView.swift`（8fd441a）を写したもの。
// 変えたところ:
// - 局は mirne の `ChannelList.Entry` ではなく nasne のチャンネル一覧（`Channel`）。並べる局は `GuideLineupModel`
// - データの出所は mirne の `ViewerModel` ではなく `ProgramGuideModel`（nasne の EPGGet → EPGStore）。読み直しの合図はその書き込みの回数
// - 時計は Mac の時刻（mirne は放送の時刻に合わせる）。番組を押しても選局はせず、詳細のシートを出す。マウスを置いたときの吹き出しは外した（2026-11-24）
// - 上の操作の「視聴した局の分だけ集まります」の注記を外した（nasne は全局をまとめて返す。取り直しは開いている間の版数表の見回りで行う）
// - 別ウィンドウ（`WindowID.guide`・`GuideWindowController`）とシートは、まだ写していない

/// 番組表の調べ（数と位置だけ。番組名は書かない）
enum GuideDiagnostics {
    static let logger = Logger(subsystem: AppLog.subsystem, category: "ui")
}

/// 番組表からライブで見る口（mirne mobile で足した）
struct GuideLive {
    let model: LiveModel
    /// その局をライブで見る（視聴ウィンドウを開く）
    let watch: (Channel) -> Void

    /// ボタンの説明（見られない局は理由）
    static func help(_ availability: LiveAvailability) -> String {
        if case .unavailable(let reason) = availability { return "ライブで見られません：\(reason)" }
        return "この局をライブで見る"
    }
}

extension LiveAvailability {
    /// ボタンを押せないか（分からないときは押せるようにし、押してから確かめる）
    var isUnavailable: Bool {
        if case .unavailable = self { return true }
        return false
    }
}

/// 番組表。局を横・時間を縦に並べ、番組を押すとその番組の詳細を出す。
///
/// 今日の朝 4 時から、持っている番組の最後の日までを日をまたいで続けて並べる（日付の選択は、その日へ送るだけ）。
/// 行は 1 時間ずつで、画面に出ている行だけを作る（8 日分の番組の欄を一度に作らない）。
/// 開いたときに局の一覧を読み、番組表を取り直す（版数表が前と同じなら EPGGet は送らない）
struct GuideView: View {
    let guide: ProgramGuideModel
    /// nasne に届くか（つながっていない間は nasne と通信する操作を押せなくする。2026-11-24）
    @Environment(\.nasneLink) private var link
    let lineup: GuideLineupModel
    /// 番組から予約するときの予約のサービスと、作った後の知らせ（mirne mobile で足した）
    var scheduling: GuideScheduling?
    /// 局をライブで見る口（無ければボタンを出さない）
    var live: GuideLive?
    /// メニューの頼みを受け取る（mirne mobile で足した。無ければ受け取らない）
    var commandCenter: MainCommandCenter?
    /// 選べる放送の種類（1 つなら切り替えを出さない。見ている種類は `lineup.broadcastingType`）
    var bands: [Int] = [BroadcastingType.terrestrial]
    /// 開いているシート（番組の詳細か、予約の作成。閉じていれば nil）
    @State private var sheet: GuideSheet?
    /// 知らせの帯（「予約しました」を出す）
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase
    /// 予約済みの印。予約の一覧を読み直している間・読めなかったときは前の印のまま（読み直すたびに消えて点滅しないように）
    @State private var scheduleMarks = ScheduleMarks.none
    /// 録画を止める前の確かめを出している番組（放送中で録画中の番組）
    @State private var pendingStop: GuideProgramSelection?

    /// 並べている番組表（最初の読み込みが済むまで nil）
    @State private var table: GuideTable?
    /// 並べる範囲の始まり（朝 4 時）。開いている間に日が替わっても、開き直すか「現在」を押すまでは動かさない
    /// （始まりを動かすと、見ている位置が 1 日分ずれる）
    @State private var rangeStart: Date?
    /// 表示した後に今の時刻へ送る（読み込みが済んでから）
    @State private var scrollRequest = 0
    /// 「現在」へ送るのを、読み込みが済むまで待っている
    @State private var pendingScrollToNow = false
    @State private var position = ScrollPosition(point: .zero)
    /// 今の時刻へ送った位置と、それを守る期限（`GuideLayout.scrollSettleDuration`。人が送り始めたら・日を替えたら外す）
    @State private var settlingScroll: (point: CGPoint, until: Date)?
    /// 局名の行の高さ（左上の角を同じ高さで塗り、時刻の列をその下から出す）
    @State private var headerHeight: CGFloat = 0
    /// 狭い幅の形（局名の欄の取得の時刻を省く）
    @Environment(\.usesCompactLayout) private var compact
    /// 送った量（時刻の列と上の操作だけが読む）
    @State private var scroll = GuideScrollState()
    @State private var loading = GuideLoadState()
    /// 局のロゴの絵（serviceID ごと。`lineup.logos` が変わったときだけ PNG を読み直す）
    @State private var logoImages: [Int: Image] = [:]
    /// 番組の検索の語（空なら番組表を出す。2026-11-24）
    @State private var searchText = ""
    /// 番組の検索で絞るジャンル（nil ならすべて）
    @State private var searchGenre: ProgramGenreCategory?
    /// 番組の検索の索引（番組表を読み直したときに作り直す）
    @State private var searchIndex = ProgramSearchIndex.empty
    /// 上の帯の高さ（帯を高さだけの空きの上に重ねて置くため。`GuideToolbarSlot`）
    @State private var toolbarHeight: CGFloat = 0
    /// 検索の欄に打てる状態か
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // 帯は高さだけの空きの上に重ねる（下の `GuideToolbarSlot` の説明。2026-11-24）
            GuideToolbarSlot(height: $toolbarHeight) {
                GuideToolbar(days: table?.days ?? [], scroll: scroll,
                             moveDay: moveDay(by:), showDay: showDay(_:), showNow: showNow,
                             bands: bands, band: Binding(get: { lineup.broadcastingType }, set: { lineup.broadcastingType = $0 }),
                             searchText: $searchText, searchFocused: $searchFocused)
            }
            Divider()
            if lineup.lineup.isEmpty {
                lineupPlaceholder
            } else {
                let searching = ProgramSearchQuery.isActive(searchText)
                grid
                    // ほかのアプリから戻るクリックで、番組のシートを出さない（macOS。窓を前面にするだけ）
                    .overlay { ActivationClickBlocker() }
                    // 検索の間は番組表を隠すだけにする（作り直すと、語を消して戻ったときに見ていた位置が失われる）
                    .opacity(searching ? 0 : 1)
                    .allowsHitTesting(!searching)
                    .accessibilityHidden(searching)
                    .overlay {
                        if searching {
                            ProgramSearchResults(index: searchIndex, query: searchText, genre: $searchGenre, marks: scheduleMarks,
                                                 logos: logoImages) { result in
                                sheet = .program(GuideProgramSelection(station: result.channel, event: result.event))
                            }
                            .background(Color.windowBackground)
                        }
                    }
            }
        }
        // 番組の検索の欄（Mac は窓のタイトルの帯の右。iOS は帯の中に置くので何もしない）
        .mainToolbarSearch(text: $searchText, focused: $searchFocused, prompt: ProgramSearchLayout.prompt)
        // 番組表の書き込み・局の一覧の変化を見て読み直す。見るのは下の小さな view だけにし、この画面全体は描き直さない
        .background {
            GuideReloadDriver(guide: guide, lineup: lineup, rangeStart: rangeStart) { immediate in
                await reload(immediate: immediate)
            }
        }
        .onAppear {
            if rangeStart == nil { rangeStart = ProgramGuide.day(containing: Date()).start }
        }
        // 開いたとき・放送の種類を替えたときに局の一覧を読み、番組表を取り直す
        .task(id: lineup.broadcastingType) {
            await lineup.load()
            async let logos: Void = lineup.loadLogos()
            await guide.refresh()
            await logos
        }
        // 開いていて前面にある間は、版数表を見回り、変わっていたら取り直す（同じなら EPGGet を送らない）
        .task(id: GuideMonitorKey(scenePhase: scenePhase, broadcastingType: lineup.broadcastingType)) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: ProgramGuideRefreshTiming.checkInterval)
                await guide.refreshQuietly()
            }
        }
        // ライブで見られる局を知る（Browse だけ。チューナーは動かない）。放送の種類を替えたときも読む
        // （開いた時点では BS を受信しているかがまだ分からず地上だけを読むので、BS に替えたら BS の帯域を読み足す。読み終えていれば何もしない）
        .task(id: lineup.broadcastingType) { await live?.model.load() }
        // 予約済みの印のために予約の一覧を読む（まだ読んでいなければ。作った・変えた・消した後は主ウィンドウの予約のモデルが読み直す）
        .task {
            if let model = scheduling?.schedules, model.schedules == .idle { await model.reload() }
        }
        .onChange(of: scheduling?.schedules.schedules.value, initial: true) { _, value in
            if let value { scheduleMarks = ScheduleMarks(value) }
        }
        .onChange(of: lineup.logos, initial: true) {
            logoImages = lineup.logos.compactMapValues(GuideLogo.image(from:))
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .program(let selection):
                ProgramSheet(selection: selection,
                             reserve: scheduling == nil ? nil : { reserve(selection) },
                             watch: live.map { live in { self.sheet = nil; live.watch(selection.station) } },
                             watchAvailability: live?.model.availability(of: selection.station) ?? .unknown,
                             stopRecording: canStop(selection) ? { pendingStop = selection } : nil,
                             close: { self.sheet = nil })
                    // シートの外（番組表）をクリックしても閉じる（Mac。2026-11-24）
                    .closesOnOutsideClick { self.sheet = nil }
                    .alert(RecordingStop.confirmTitle, isPresented: Binding(get: { pendingStop != nil }, set: { _ in })) {
                        Button(RecordingStop.confirmButton, role: .destructive) { stopRecording() }
                        Button("キャンセル", role: .cancel) { pendingStop = nil }
                    } message: {
                        if let stop = pendingStop {
                            Text(RecordingStop.confirmBody(time: ProgramDisplay.timeRange(stop.event), title: stop.event.title))
                        }
                    }
            case .creation(let creation):
                ScheduleCreationView(model: creation, channelName: { _ in creation.program?.channel.serviceName ?? "" }) { createdID in
                    let title = creation.program?.title
                    self.sheet = nil
                    if createdID != nil {
                        // 知らせの帯に出す（前はアラート）
                        environment.notices.post(MainNotice(id: "guide.reservation", kind: .success, title: "予約しました",
                                                            detail: title.flatMap { $0.isEmpty ? nil : $0 }))
                    }
                    // 作られたか分からないまま閉じたときも読み直す（作られていれば予約済みの印が出る）
                    scheduling?.reload()
                }
            }
        }
        .onChange(of: scrollRequest) { scrollToNow() }
        // メニュー：番組表の「現在」へ
        .onChange(of: commandCenter?.pending, initial: true) {
            guard let center = commandCenter else { return }
            if center.consume(.guideNow) { showNow() }
        }
    }

    /// 番組を押した：詳細のシートを出す（吹き出しではなく、「閉じる」で閉じる。2026-11-19）
    private func showProgram(station index: Int, placement: GuidePlacement) {
        guard let table, table.stations.indices.contains(index) else { return }
        sheet = .program(GuideProgramSelection(station: table.stations[index].entry, event: placement.event))
    }

    /// 番組の録画を止められるか（放送中の番組で、同じ局で録画中の予約が読んである一覧にちょうど 1 つあり、止める頼みがあるとき）
    private func canStop(_ selection: GuideProgramSelection) -> Bool {
        guard environment.recordingStopper != nil, let list = scheduling?.schedules.schedules.value else { return false }
        return RecordingStop.schedule(recording: selection.event, on: selection.station, in: list, now: Date()) != nil
    }

    /// 確かめの「停止」：シートを閉じて録画を止める（止める予約は一覧を読み直してから決める。後始末は `AppEnvironment.stopRecording`）
    private func stopRecording() {
        guard let selection = pendingStop else { return }
        pendingStop = nil
        sheet = nil
        Task { await environment.stopRecording(.program(selection.event, selection.station)) }
    }

    /// シートの「録画予約」：同じシートを番組の予約の作成に替える
    private func reserve(_ selection: GuideProgramSelection) {
        guard let scheduling, let program = ScheduleProgram(station: selection.station, event: selection.event),
              program.isReservable(at: Date()) else { return }
        sheet = .creation(ScheduleCreationModel(program: program, service: scheduling.service,
                                                destination: RecordDestination.resolver(for: scheduling.deviceInfo),
                                                targets: scheduling.targets()))
    }

    /// 並べる局が無いとき（読み込み中・失敗・テレビの局が無い）
    @ViewBuilder private var lineupPlaceholder: some View {
        switch lineup.channels {
        case .idle, .loading, .failed:
            // 読み込み中・読み込めなかったことは知らせの帯に出す（「もう一度読み込む」も帯に）
            Color.clear
        case .loaded:
            ContentUnavailableView("テレビの局がありません", systemImage: "list.bullet.rectangle",
                                   description: Text("nasne のチャンネル一覧に、テレビの局がありません。"))
                // 残りの高さいっぱいに広げる（macOS では中身の高さにしかならず、上の帯ごと窓の縦の真ん中に寄る。メディアの空のフォルダーと同じ。2026-11-24）
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 上の操作

    /// 今日の、今の時刻の少し前へ送る（「現在」ボタン・番組表を開き直したとき）。日が替わっていたら、範囲の始まりを今日にしてから送る
    private func showNow() {
        let today = ProgramGuide.day(containing: Date()).start
        if today != rangeStart || table?.span.start != today {
            pendingScrollToNow = true
            rangeStart = today
        } else {
            scrollRequest += 1
        }
    }

    /// 前後の日へ。見ている時刻と横の位置は変えない（日付を替えても同じ時間帯を見られるように）
    private func moveDay(by offset: Int) {
        guard let table else { return }
        let target = scroll.visibleDay + offset
        guard table.days.indices.contains(target) else { return }
        scrollVertically(to: scroll.y + CGFloat(offset) * GuideLayout.dayHeight, in: table)
    }

    /// 日付のメニューで選んだ日へ。その日の今の時刻を、番組の欄の見えている高さの真ん中に出す。横の位置は変えない（2026-12-07。
    /// それまでは見ていた時間帯を保っていた。前後の日のボタンは今も見ていた時間帯を保つ）
    private func showDay(_ index: Int) {
        guard let table, table.days.indices.contains(index) else { return }
        let now = Date()
        // 選んだ日の、今と同じ時刻（日の始まり〔朝 4 時〕からの長さを揃える）
        let target = table.days[index].start.addingTimeInterval(now.timeIntervalSince(ProgramGuide.day(containing: now).start))
        let row = CGFloat(target.timeIntervalSince(table.span.start) / 3600) * GuideLayout.hourHeight
        // 番組の欄の見えている高さ（局名の行は上に留まるので除く）
        let rowsHeight = max(scroll.viewportHeight - headerHeight, 0)
        // 上端は選んだ日の始まりより前にしない（朝の早い時刻だと上端が前の日に入り、日付のメニューが前の日を指すため。そのときは真ん中より上に出る）
        let dayTop = CGFloat(table.days[index].start.timeIntervalSince(table.span.start) / 3600) * GuideLayout.hourHeight
        scrollVertically(to: max(row - rowsHeight / 2, dayTop), in: table)
    }

    private func scrollVertically(to y: CGFloat, in table: GuideTable) {
        settlingScroll = nil
        let limit = CGFloat(table.days.count - 1) * GuideLayout.dayHeight + (GuideLayout.dayHeight - GuideLayout.hourHeight)
        scrollGuide(to: CGPoint(x: scroll.x, y: min(max(y, 0), max(limit, 0))))
    }

    /// 縦横の位置へ送る（番組表の位置を送るのはすべてここを通す）。送り先が覚えている値と同じなら少しずらして送る（`GuideLayout.scrollNudge`）。
    /// 位置が戻されても覚えている値は残ることがあり、同じ値へ送っても SwiftUI が何もしないため
    private func scrollGuide(to point: CGPoint) {
        var target = point
        if let current = position.point, abs(current.x - point.x) < GuideLayout.scrollNudge, abs(current.y - point.y) < GuideLayout.scrollNudge {
            target.y += point.y >= GuideLayout.scrollNudge ? -GuideLayout.scrollNudge : GuideLayout.scrollNudge
        }
        position.scrollTo(point: target)
    }

    /// 今の時刻の `hoursBeforeNow` 時間前の行へ、左端から（今までの「現在」と同じ）
    private func scrollToNow() {
        guard let table else { return }
        let now = Date()
        let hour = table.span.contains(now) ? Int(now.timeIntervalSince(table.span.start) / 3600) - GuideLayout.hoursBeforeNow : 0
        let point = CGPoint(x: 0, y: CGFloat(max(hour, 0)) * GuideLayout.hourHeight)
        scrollGuide(to: point)
        settlingScroll = (point, now.addingTimeInterval(GuideLayout.scrollSettleDuration))
    }

    /// 今の時刻へ送った直後に位置が戻されていたら、送り直す（期限を過ぎたら守るのをやめる）
    private func keepSettlingScroll(_ offset: CGPoint) {
        guard let settling = settlingScroll else { return }
        guard Date() < settling.until else { settlingScroll = nil; return }
        if abs(offset.x - settling.point.x) > 1 || abs(offset.y - settling.point.y) > 1 {
            scrollGuide(to: settling.point)
        }
    }

    // MARK: - グリッド

    @ViewBuilder private var grid: some View {
        if let table {
            // 今の時刻は分の単位で進める（Mac の時刻の分の境目に合わせる）
            TimelineView(.periodic(from: MinuteBoundary.floor(Date()), by: 60)) { context in
                tableView(table, now: context.date)
            }
        } else {
            Color.clear
        }
    }

    private func tableView(_ table: GuideTable, now: Date) -> some View {
        let palette = GuideGenrePalette()
        let style = GuideGenreStyle.both
        return ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    GuideRows(table: table, now: now, genreStyle: style, palette: palette, marks: scheduleMarks, scroll: scroll,
                              select: showProgram(station:placement:))
                } header: {
                    header(table)
                }
            }
            .guideTrailingScrollerInset()
            // 斜めのスワイプでも自由に動かす（Mac のトラックパッド・Magic Mouse。iPad・iPhone は元から）
            .guideFreeScrolling()
            // マウスの左ボタンを押したまま動かして送る（Mac。2026-11-24）
            .guideMouseDragScrolling()
        }
        .scrollPosition($position)
        // 下端の安全領域（iPad・iPhone の OS のタブバー）を無視し、横のスクロールバーを画面の下端（タブバーの裏）に出す。
        // タブバーは重なるだけにする（最後の行の真ん中はタブバーに隠れる。2026-11-23）。Mac は切り替えを各画面の帯に置くので（2026-11-24）、
        // 下端に重なるのは知らせの板だけ
        .ignoresSafeArea(.container, edges: .bottom)
        // 送った量だけを時刻の列・上の操作・作る行の範囲へ渡す（この値を読むのはその 3 つだけなので、番組の欄は描き直さない）
        .onScrollGeometryChange(for: GuideScrollGeometry.self) {
            GuideScrollGeometry(offset: CGPoint(x: $0.contentOffset.x + $0.contentInsets.leading, y: $0.contentOffset.y + $0.contentInsets.top),
                                viewportSize: $0.containerSize)
        } action: { old, geometry in
            scroll.update(geometry, dayCount: table.days.count, hourCount: table.hours.count)
            keepSettlingScroll(geometry.offset)
        }
        // 人が送り始めたら、今の時刻の位置を守るのをやめる（送り直して人の操作と取り合わない）
        .onScrollPhaseChange { _, phase in
            if phase == .tracking || phase == .interacting || phase == .decelerating { settlingScroll = nil }
        }
        .overlay(alignment: .topLeading) {
            FloatingRuler(scroll: scroll, top: headerHeight) { rulerContent(table, now: now) }
        }
        .overlay(alignment: .topLeading) { corner }
    }

    private func header(_ table: GuideTable) -> some View {
        // ほかの局に番組表があるのに無い局は、nasne が番組表を返さない局（版数表に載っていない）。
        // どの局にも無ければ、まだ取っていないだけ（mirne mobile で足した。mirne は「未取得」だけ）
        let hasAnyCoverage = table.stations.contains { $0.coverage != nil }
        // 見えている列の局名だけを作る（列の位置は計算で決め、番組の欄と揃える。全部の列の幅の空きで送れる範囲を保つ）
        return GuideVisibleColumns(scroll: scroll, count: table.stations.count) { columns in
            ZStack(alignment: .topLeading) {
                Color.clear.frame(width: GuideLayout.contentWidth(stations: table.stations.count), height: 0)
                ForEach(Array(columns), id: \.self) { index in
                    stationHeader(table.stations[index], hasAnyCoverage: hasAnyCoverage)
                        .alignmentGuide(.leading) { _ in -GuideLayout.columnOffset(index) }
                }
            }
        }
        .background(GuideLayout.frameBackground)
        .overlay(alignment: .bottom) { GuideRule(axis: .horizontal) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
    }

    /// 局名の欄 1 つ（リモコンキー・ロゴ・局名・視聴のボタンと、取得の時刻または番組表の無い断り）
    private func stationHeader(_ station: GuideStation, hasAnyCoverage: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if let key = station.entry.remoteControlKey {
                    Text("\(key)").scaledFont(.headline, monospacedDigit: true).foregroundStyle(.secondary)
                }
                if let logo = logoImages[station.entry.serviceID] {
                    ChannelLogoImage(image: logo).frame(height: GuideLayout.logoHeight)
                }
                Text(station.entry.serviceName).scaledFont(.headline).lineLimit(1)
                if let live {
                    // 局名の欄の端の視聴のボタン（局名そのものを押しても視聴は始めない）
                    Spacer(minLength: 0)
                    let availability = live.model.availability(of: station.entry)
                    Button { live.watch(station.entry) } label: { Image(systemName: LiveSymbol.watch) }
                        .buttonStyle(.borderless)
                        .disabled(availability.isUnavailable || link != .online)
                        .help(GuideLive.help(availability))
                        .accessibilityLabel("この局をライブで見る")
                }
            }
            // 狭い幅では取得の時刻を省く（2026-11-23。番組表の無い局・まだ取っていない局の断りは残す）
            if !(compact && station.coverage != nil) {
                Text(station.coverage.map { "取得 \(ProgramGuide.receivedLabel($0.lastReceived))" }
                     ?? (hasAnyCoverage ? "nasne の番組表なし" : "未取得"))
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    // 局の欄の中央に置く（2026-11-23。局名の行は左寄せのまま）
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(width: GuideLayout.columnWidth, alignment: .leading)
        .overlay(alignment: .leading) { GuideRule(axis: .vertical) }
    }

    /// 左上の角（時刻の列の上・局名の行の左）。スクロールの外から重ね、横に送った局名が時刻の列の上へ入り込まないようにする。
    /// 局名の行の中に左へ留める並びを入れると、行の高さが決まらず局名が上で切れた
    private var corner: some View {
        Rectangle().fill(GuideLayout.frameBackground)
            .frame(width: GuideLayout.rulerWidth, height: headerHeight)
            .overlay(alignment: .bottom) { GuideRule(axis: .horizontal) }
            .overlay(alignment: .trailing) { GuideRule(axis: .vertical) }
            .allowsHitTesting(false)
    }

    /// 時刻の列の中身（番組の欄の上に重なるので、背景を塗って下の欄を隠す）。日の境目（朝 4 時）には日付を添え、線を太くする
    private func rulerContent(_ table: GuideTable, now: Date) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(table.hours.indices, id: \.self) { index in
                    let dayStart = index % 24 == 0
                    VStack(spacing: 1) {
                        Text(ProgramGuide.hourLabel(index))
                            .scaledFont(.callout, weight: .semibold, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                        if dayStart, table.days.indices.contains(index / 24) {
                            let label = ProgramGuide.rulerDayLabel(table.days[index / 24])
                            Group {
                                Text(label.date)
                                Text(label.weekday)
                            }
                            .scaledFont(.caption2, weight: .semibold, monospacedDigit: true)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        }
                    }
                    .padding(.top, 2)
                    .frame(width: GuideLayout.rulerWidth, height: GuideLayout.hourHeight, alignment: .top)
                    .overlay(alignment: .top) {
                        if dayStart, index > 0 { GuideDayBoundary() } else { GuideRule(axis: .horizontal) }
                    }
                }
            }
            if let y = GuideHourRow.nowOffset(now, from: table.span.start, within: table.span.end.timeIntervalSince(table.span.start)) {
                GuideNowLine(width: GuideLayout.rulerWidth).offset(y: y)
            }
        }
        .background(GuideLayout.frameBackground)
        .overlay(alignment: .trailing) { GuideRule(axis: .vertical) }
    }

    // MARK: - 読み込みと選局

    /// 番組表を読み直す。読み出しも表の組み立てもメインスレッドの外で行う。
    /// `immediate` でなければ（番組表が保存されただけなら）、前の読み直しから `GuideReloadTiming.minimumInterval` たつまで待つ
    private func reload(immediate: Bool) async {
        guard let start = rangeStart else { return }
        if !immediate, let last = loading.lastStarted {
            let wait = GuideReloadTiming.minimumInterval - (ContinuousClock.now - last)
            if wait > .zero { try? await Task.sleep(for: wait) }
            // 待っている間に次の合図が来た（その合図の読み直しが同じ時刻まで待つ）
            guard !Task.isCancelled else { return }
        }
        loading.lastStarted = .now
        loading.generation += 1
        let generation = loading.generation
        #if DEBUG
        let revisionAtRead = guide.revision
        #endif
        let stations = lineup.lineup
        let services = stations.map(\.guideServiceKey)
        // 範囲の終わりは持っている番組で決まるので、始まりから先をすべて読む（番組表は nasne から 8 日分ほど）
        let read = await guide.store.schedules(of: services, overlapping: start..<Date.distantFuture)
        // 番組マークの正規化も画面の外で行う（CS の 9 千件ほどで 0.07 秒。2026-12-03 に測った）
        let (built, index) = await Task.detached(priority: .userInitiated) {
            let schedules = read.map { $0.normalizingBroadcastMarks() }
            return (GuideTable.build(start: start, lineup: stations, schedules: schedules),
             ProgramSearchIndex(sources: zip(stations, schedules).map { ProgramSearchIndex.Source(channel: $0, events: $1.events) }))
        }.value
        // 読み始めた後で取り消されても、読んだ結果は新しいので使う（次々に合図が来ると、取り消してばかりで表が変わらなくなる）。
        // 後から読み始めた結果が先に出ていれば、古いほうは捨てる
        guard generation > loading.applied else { return }
        loading.applied = generation
        GuideDiagnostics.logger.info("番組表を組んだ: 局 \(built.stations.count, privacy: .public)・日 \(built.days.count, privacy: .public)・行 \(built.hours.count, privacy: .public)・番組の欄 \(built.hours.joined().map(\.count).reduce(0, +), privacy: .public)・範囲のある局 \(built.stations.filter { $0.coverage != nil }.count, privacy: .public)")
        // 局のある表を初めて出したときに「現在」へ送る。局の一覧は開いた後で届くので、局 0 の表（表の代わりに「読んでいます」を
        // 出している間）で送っても、スクロールする表がまだ無く、届いた後の表が下の方に出ていた（mirne mobile で直した。
        // mirne は局の一覧を初めから持っている）
        let isFirstLoad = (table?.stations.isEmpty ?? true) && !built.stations.isEmpty
        table = built
        searchIndex = index
        #if DEBUG
        // 非機能要件の計測（「番組表の取得 → 表示」）：EPGGet で書き換えた番組表を、初めて表に出したとき（開発用のビルドだけ）
        if let fetch = guide.lastChangedFetch, fetch.revision == revisionAtRead, loading.measuredRevision != fetch.revision {
            loading.measuredRevision = fetch.revision
            PerformanceLog.logger.info("計測: 番組表の取り直しを始めてから表を出すまで \(fetch.startedAt.elapsedMilliseconds, privacy: .public) ms（取得と保存 \(fetch.fetchMilliseconds, privacy: .public) ms・局 \(built.stations.count, privacy: .public)・日 \(built.days.count, privacy: .public)）")
        }
        #endif
        if isFirstLoad || pendingScrollToNow {
            pendingScrollToNow = false
            scrollRequest += 1
        }
    }
}

/// 番組表の見回りを回し直す鍵（前面にあるか・見ている放送の種類）
private struct GuideMonitorKey: Hashable {
    let scenePhase: ScenePhase
    let broadcastingType: Int
}
