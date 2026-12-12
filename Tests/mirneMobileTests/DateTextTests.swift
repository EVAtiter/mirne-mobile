import Foundation
import Testing

@Suite("日時の短い書式")
struct DateTextTests {
    private func date(_ text: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: text))
    }

    @Test("狭い幅の書式は渡した時間帯で書く")
    func compactInGivenTimeZone() throws {
        let instant = try date("2026-11-20T15:30:00Z")   // 日本時間では 11/21(土) 0:30
        #expect(CompactDateText.dateTime(instant, in: ScheduleText.timeZone) == "11/21(土) 00:30")
        #expect(CompactDateText.time(instant, in: ScheduleText.timeZone) == "00:30")
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(CompactDateText.dateTime(instant, in: utc) == "11/20(金) 15:30")
    }

    @Test("予約の時刻は日本時間の日付で、終わりに日付を付けるかを決める")
    func scheduleRangeUsesJapanDay() throws {
        // 日本時間では日をまたぐ（23:30〜翌 0:30）が、協定世界時では同じ日（14:30〜15:30）
        let crossStart = try date("2026-11-21T14:30:00Z")
        let crossEnd = try date("2026-11-21T15:30:00Z")
        #expect(ScheduleText.timeRange(start: crossStart, end: crossEnd)
                == "\(ScheduleText.dateTime(crossStart))〜\(ScheduleText.dateTime(crossEnd))")
        // 日本時間では同じ日（8:30〜9:30）だが、協定世界時では日をまたぐ（23:30〜翌 0:30）
        let sameStart = try date("2026-11-20T23:30:00Z")
        let sameEnd = try date("2026-11-21T00:30:00Z")
        #expect(ScheduleText.timeRange(start: sameStart, end: sameEnd).components(separatedBy: "〜")[1]
                != ScheduleText.dateTime(sameEnd))
    }

    @Test("予約の時間帯は nasne の壁時計（日本時間）")
    func scheduleTimeZoneIsJapan() {
        #expect(ScheduleText.timeZone.secondsFromGMT() == 9 * 3600)
    }

    @Test("録画・情報の画面の日時は、端末の時間帯によらず日本時間で書く")
    func nasneDateTextUsesJapanTime() throws {
        #expect(NasneDateText.timeZone.secondsFromGMT() == 9 * 3600)
        let instant = try date("2026-11-20T15:30:00Z")   // 日本時間では 11/21(土) 0:30
        let utc = try #require(TimeZone(identifier: "UTC"))
        let japanStyle = Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: NasneDateText.timeZone)
        let utcStyle = Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: utc)
        #expect(NasneDateText.dateTime(instant) == instant.formatted(japanStyle))
        #expect(NasneDateText.dateTime(instant) != instant.formatted(utcStyle))
        #expect(NasneDateText.dateTimeWithSeconds(instant)
                == instant.formatted(Date.FormatStyle(date: .abbreviated, time: .standard, timeZone: NasneDateText.timeZone)))
        #expect(NasneDateText.compactDateTime(instant) == "11/21(土) 00:30")
    }
}
