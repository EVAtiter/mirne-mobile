import SwiftUI

// 番組表の表の中身（局と番組の並び）と、読み直し

/// 番組表の読み直しの決まり
enum GuideReloadTiming {
    /// 番組表が保存されたことによる読み直しを、これより詰めて行わない。巡回や視聴の始めは番組表のセクションが 1 秒に何度も届くので、
    /// 届くたびに読み直すと表を作り直し続けて動きが重くなる。集まった番組が表に出るのが、最大でこの分遅れる
    static let minimumInterval: Duration = .seconds(2)
}

/// 番組表の 1 局（列）
struct GuideStation: Identifiable, Equatable, Sendable {
    let entry: Channel
    let coverage: EPGCoverage?
    var id: String { entry.guideID }
}

extension Channel {
    /// 番組表の列の ID（ネットワーク・TS・サービスの組）
    var guideID: String { "\(networkID)-\(transportStreamID)-\(serviceID)" }
}

/// 番組表に並べるもの。今日の朝 4 時から、持っている番組の最後の日の終わりまでを日をまたいで続けて並べ、1 時間ずつの行に分ける
struct GuideTable: Sendable {
    /// 並べる範囲（最初の日の始まりから最後の日の終わりまで）
    let span: GuideDay
    let days: [GuideDay]
    let stations: [GuideStation]
    /// 1 時間ずつの行（`span` の始まりから）の、局ごとの番組。行をまたぐ番組は、かかるすべての行に入る
    let hours: [[[GuidePlacement]]]

    /// 読み出した番組表から作る（重いので画面の外で行う）
    nonisolated static func build(start: Date, lineup: [Channel], schedules: [EPGStore.ServiceSchedule]) -> GuideTable {
        let days = ProgramGuide.days(from: start, through: schedules.compactMap { $0.coverage?.latestEnd }.max())
        let span = ProgramGuide.span(of: days) ?? ProgramGuide.day(containing: start)
        let hourCount = days.count * 24
        let buckets = schedules.map { schedule in
            ProgramGuide.hourBuckets(ProgramGuide.placements(schedule.events, in: span), hours: hourCount)
        }
        let hours = (0..<hourCount).map { hour in buckets.map { $0[hour] } }
        let stations = zip(lineup, schedules).map { GuideStation(entry: $0, coverage: $1.coverage) }
        return GuideTable(span: span, days: days, stations: stations, hours: hours)
    }
}

/// 番組表の読み直しの合図を見る。合図を読むのはこの小さな view だけにし、番組表の画面全体が描き直されないようにする。
/// 範囲の始まり・局の一覧が変わったら、待たずに読み直す
struct GuideReloadDriver: View {
    let guide: ProgramGuideModel
    let lineup: GuideLineupModel
    let rangeStart: Date?
    let reload: (_ immediate: Bool) async -> Void
    @State private var previous: ReloadKey?

    private struct ReloadKey: Equatable {
        var rangeStart: Date?
        var revision: Int
        var lineup: [String]
    }

    var body: some View {
        // 番組表に書き込んだ回数と局の並びは、ここ（この view の body）で読む。呼ぶ側で読んで渡すと、画面全体が描き直される
        let key = ReloadKey(rangeStart: rangeStart, revision: guide.revision, lineup: lineup.lineup.map(\.guideID))
        Color.clear
            .frame(width: 0, height: 0)
            .task(id: key) {
                let immediate = previous.map { $0.rangeStart != key.rangeStart || $0.lineup != key.lineup } ?? true
                previous = key
                await reload(immediate)
            }
    }
}

/// 読み直しの時刻と順番（画面の描き直しには関わらないので、観測しない入れ物に持つ）
@MainActor
final class GuideLoadState {
    /// 最後に読み直しを始めた時刻
    var lastStarted: ContinuousClock.Instant?
    /// 読み直しを始めた回数と、表に当てた最後の回
    var generation = 0
    var applied = 0
    #if DEBUG
    /// 計測のログを出した番組表の書き換え（同じ書き換えで 2 度出さない。開発用のビルドだけ）
    var measuredRevision: Int?
    #endif
}
