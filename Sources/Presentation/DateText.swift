import Foundation

// 日時の短い書式（予約の時刻・狭い幅の行）。画面の部品に依存しないので、ここに置いて試験する

/// 予約の時刻の表記（一覧・シート・確かめの文で同じものを使う）。
/// 予約の時刻は nasne の壁時計（日本時間）で書く。番組表・番組の検索・繰り返しの曜日と同じで、端末の時間帯によらない（2026-12-12）
enum ScheduleText {
    /// 予約の時刻を書く時間帯
    static let timeZone = NasneDateTime.timeZone

    private static let dateTimeStyle: Date.FormatStyle = {
        var style = Date.FormatStyle.dateTime.month().day().weekday(.abbreviated).hour().minute()
        style.timeZone = timeZone
        return style
    }()
    private static let timeStyle: Date.FormatStyle = {
        var style = Date.FormatStyle.dateTime.hour().minute()
        style.timeZone = timeZone
        return style
    }()
    private static let calendar = NasneDateTime.calendar

    /// 「11月20日(木) 21:00」
    static func dateTime(_ date: Date) -> String { date.formatted(dateTimeStyle) }

    static func timeRange(_ schedule: RecordSchedule) -> String { timeRange(start: schedule.start, end: schedule.end) }

    /// 「11月20日(木) 21:00〜21:54」。終わりが別の日なら終わりにも日付を付ける
    static func timeRange(start: Date, end: Date) -> String {
        let endText = calendar.isDate(start, inSameDayAs: end) ? end.formatted(timeStyle) : dateTime(end)
        return "\(dateTime(start))〜\(endText)"
    }

    /// 狭い幅の行の「11/20(木) 21:00〜21:54」。終わりが別の日なら終わりにも日付を付ける
    static func compactTimeRange(_ schedule: RecordSchedule) -> String {
        let sameDay = calendar.isDate(schedule.start, inSameDayAs: schedule.end)
        let end = sameDay ? CompactDateText.time(schedule.end, in: timeZone) : CompactDateText.dateTime(schedule.end, in: timeZone)
        return "\(CompactDateText.dateTime(schedule.start, in: timeZone))〜\(end)"
    }

    static func title(_ schedule: RecordSchedule) -> String {
        ProgramTitleText.display(schedule.title)
    }
}

/// nasne の日時（録画・情報の画面）の表記。
/// 番組表・予約と同じく nasne の壁時計（日本時間）で書き、端末の時間帯によらない（海外から VPN でつないでも番組表と同じ時刻になる。2026-12-12）。
/// 書式（日付と時刻の長さ・並び）は端末の言語の既定のまま
enum NasneDateText {
    /// 録画・情報の画面の時刻を書く時間帯
    static let timeZone = NasneDateTime.timeZone

    private static let dateTimeStyle = Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: timeZone)
    private static let dateTimeWithSecondsStyle = Date.FormatStyle(date: .abbreviated, time: .standard, timeZone: timeZone)

    /// 日付と時刻（分まで）
    static func dateTime(_ date: Date) -> String { date.formatted(dateTimeStyle) }

    /// 日付と時刻（秒まで。本体の時刻）
    static func dateTimeWithSeconds(_ date: Date) -> String { date.formatted(dateTimeWithSecondsStyle) }

    /// 狭い幅の行の「11/22(土) 23:30」
    static func compactDateTime(_ date: Date) -> String { CompactDateText.dateTime(date, in: timeZone) }
}

/// 番組名の出し方（録画・予約・情報の画面で共通）
public enum ProgramTitleText {
    /// 番組名が空のときに出す文
    public static let untitled = "（番組名なし）"

    /// 空なら `untitled`
    public static func display(_ title: String?) -> String {
        guard let title, !title.isEmpty else { return untitled }
        return title
    }
}

/// 分の境目（秒を切り捨てた時刻）。一覧を分ごとに選び直す画面と、予約の開始で共通
public enum MinuteBoundary {
    public static func floor(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}

/// 狭い幅の行に出す短い日時の書式
/// 時間帯は呼ぶ側が渡す（予約は `ScheduleText.timeZone`・録画は `NasneDateText.timeZone`。どちらも日本時間）
enum CompactDateText {
    private static func format(_ timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(locale: Locale(identifier: "ja_JP"), calendar: Calendar(identifier: .gregorian), timeZone: timeZone)
            .month(.defaultDigits).day(.defaultDigits).weekday(.abbreviated).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    }
    private static func timeFormat(_ timeZone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(locale: Locale(identifier: "ja_JP"), calendar: Calendar(identifier: .gregorian), timeZone: timeZone)
            .hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
    }

    /// 「11/22(土) 23:30」
    static func dateTime(_ date: Date, in timeZone: TimeZone) -> String {
        date.formatted(format(timeZone))
    }

    /// 「23:30」
    static func time(_ date: Date, in timeZone: TimeZone) -> String {
        date.formatted(timeFormat(timeZone))
    }
}
