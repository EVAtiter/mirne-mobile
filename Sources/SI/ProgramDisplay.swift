import Foundation

/// 番組情報を画面に出すときの決まり。
///
/// 時刻は放送と同じ日本時間で出す（Mac のタイムゾーンが違っても、番組表の時刻と合うように）。
public enum ProgramDisplay {
    private static let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "ja_JP"),
                                               calendar: Calendar(identifier: .gregorian), timeZone: SITables.japan)

    /// 「21:00〜22:00」。開始か長さが不明なら、分かる側だけ
    public static func timeRange(_ event: BroadcastEvent) -> String {
        switch (event.start, event.end) {
        case let (start?, end?): "\(clock(start))〜\(clock(end))"
        case let (start?, nil): "\(clock(start))〜"
        default: "時間未定"
        }
    }

    /// 「21:30」（日本時間）
    public static func clock(_ date: Date) -> String {
        date.formatted(time)
    }
}
