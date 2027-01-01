import SwiftUI

// 番組表の番組のシート（詳細・「視聴」・「録画予約」）

/// 番組表から予約するときに渡すもの（mirne mobile で足した）
struct GuideScheduling {
    let service: any ScheduleService
    /// 予約の録画先を決めるのに HDD の一覧を読む
    let deviceInfo: any DeviceInfoService
    /// 予約の一覧（主ウィンドウの予約の画面と同じモデル。予約済みの印に使う）
    let schedules: SchedulesModel
    /// 予約を作るシートの予約先（登録した台）
    let targets: () -> [ScheduleTarget]
    /// 予約の一覧を読み直す（予約を作るシートを閉じたとき）
    let reload: () -> Void
}

/// 押した番組（局と番組）
struct GuideProgramSelection: Equatable {
    let station: Channel
    let event: BroadcastEvent
}

/// 番組表のシート（mirne mobile で足した）
enum GuideSheet: Identifiable {
    case program(GuideProgramSelection)
    case creation(ScheduleCreationModel)

    var id: String {
        switch self {
        case .program(let selection): "program-\(selection.station.scheduleKey)-\(selection.event.eventID)"
        case .creation(let model): "creation-\(ObjectIdentifier(model).hashValue)"
        }
    }
}

/// 番組を押したときの詳細（吹き出しではなく、矢印の無いシート。「閉じる」と Esc で閉じる。
/// 2026-11-19。吹き出しは外を押すと閉じ、マウスを動かすと消えて「録画予約」を押しにくかった）
struct ProgramSheet: View {
    let selection: GuideProgramSelection
    /// nasne に届くか（つながっていない間は nasne と通信する操作を押せなくする。2026-11-24）
    @Environment(\.nasneLink) private var link
    /// 「録画予約」（放送中の番組では「録画する」。予約できない画面では nil）
    let reserve: (() -> Void)?
    /// 「視聴」（ライブで見る口が無ければ nil。放送中の番組だけに出す）
    let watch: (() -> Void)?
    /// その局をライブで見られるか
    let watchAvailability: LiveAvailability
    /// 「録画を停止する…」（放送中で録画中の番組だけ。押すと確かめを出す。止められなければ nil）
    let stopRecording: (() -> Void)?
    let close: () -> Void

    private var event: BroadcastEvent { selection.event }
    /// 終わった番組には「録画予約」を出さない。放送中は出す（torne mobile HB と同じ）
    private var reservable: Bool { event.isReservable(at: Date()) }
    /// 放送中か（「視聴」を出す）
    private var onAir: Bool {
        event.isOnAir(at: Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 閉じる：iPad は左上の ×、macOS は下の「閉じる」
            if SheetCloseLayout.closesAtTop { SheetTopCloseBar(close: close) }
            ScrollView {
                VStack(alignment: .leading, spacing: GuideProgramSheetLayout.spacing) {
                    Text(selection.station.serviceName)
                        .scaledFont(.body)
                        .foregroundStyle(.secondary)
                    Text(ProgramDisplay.timeRange(event))
                        .scaledFont(.body, monospacedDigit: true)
                    Text(event.title)
                        .scaledFont(.title3, weight: .bold)
                        .textSelection(.enabled)
                    if !event.text.isEmpty {
                        Text(event.text)
                            .scaledFont(.body)
                            .textSelection(.enabled)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(GuideProgramSheetLayout.padding)
            }
            // 高さは中身に合わせ、概要が長いときだけ決めた高さで送る（前は枠を最大の高さまで広げていて、
            // iPad では中身の上下に大きな空きが残った。2026-11-22）
            .scrollFitsContentHeight(maxHeight: GuideProgramSheetLayout.maxScrollHeight)
            if hasBottomButtons {
                Divider()
                bottomButtons
            }
        }
        // シートの幅（macOS は決めた幅、iPad は OS の決めるシートの幅いっぱい）
        .sheetContentWidth(GuideProgramSheetLayout.width)
        .sheetFitsContentHeight()
    }

    /// 下の帯にボタンがあるか（iPad は「閉じる」を左上へ出すので、「ライブで見る」「録画予約…」が無ければ帯を出さない）
    private var hasBottomButtons: Bool {
        !SheetCloseLayout.closesAtTop || (watch != nil && onAir) || (reserve != nil && reservable) || stopRecording != nil
    }

    private var bottomButtons: some View {
        HStack {
            Spacer()
            if !SheetCloseLayout.closesAtTop {
                Button("閉じる", action: close)
                    .keyboardShortcut(.cancelAction)
            }
            if let watch, onAir {
                Button(action: watch) { Label("ライブで見る", systemImage: LiveSymbol.watch) }
                    .disabled(watchAvailability.isUnavailable || link != .online)
                    .help(GuideLive.help(watchAvailability))
            }
            // 録画中の番組は、録画予約の代わりに録画を止める（公式の torne® mobile と同じく、録画中の番組にだけ出す）
            if let stopRecording {
                Button(role: .destructive, action: stopRecording) { Label(RecordingStop.actionTitle, systemImage: RecordingStop.symbol) }
                    .disabled(link != .online)
            } else if let reserve, reservable {
                // 放送の始まった番組は「録画する…」、始まる前は「録画予約…」（公式の torne® mobile も始まった番組では「録画する」。押すと同じ予約の作成を出す）
                Button(action: reserve) { Label(onAir ? "録画する…" : "録画予約…", systemImage: "record.circle") }
                    .keyboardShortcut(.defaultAction)
                    .disabled(link != .online)
            }
        }
        .padding()
    }
}

/// 番組の詳細のシートの寸法
/// 番組のシート（番組を押したときに出す詳細）の寸法。
/// Mac のマウスを置いたときの吹き出しは、クリックの軽さを優先して 2026-11-24 に外した（押したときのシートだけにした）
private enum GuideProgramSheetLayout {
    static let padding: CGFloat = 14
    /// 局・時刻・番組名・概要の間
    static let spacing: CGFloat = 6
    /// 幅（macOS。iPad はシートの幅いっぱい）
    static let width: CGFloat = 440
    /// 番組の情報（局名・時刻・番組名・概要）の欄の高さの上限。概要が長いときはこの高さで送る
    static let maxScrollHeight: CGFloat = 460
}
