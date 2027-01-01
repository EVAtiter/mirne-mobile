import Foundation
import Testing

/// 試験用の SI。手で組み立てる（実放送の内容はリポジトリに入れない）
enum SISample {
    /// 「番組」（JIS X 0208。ARIB の初期状態は G0 が漢字）
    static let title: [UInt8] = [0x48, 0x56, 0x41, 0x48]
    /// 「次」
    static let next: [UInt8] = [0x3C, 0x21]
    static let transportStreamID: UInt16 = 0x1234
    static let originalNetworkID: UInt16 = 0x5678

    /// MPEG-2 の CRC32
    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte) << 24
            for _ in 0..<8 {
                crc = crc & 0x8000_0000 != 0 ? (crc << 1) ^ 0x04C1_1DB7 : crc << 1
            }
        }
        return crc
    }

    /// 長さと CRC を埋めてセクションにする（`body` は section_length の後ろから CRC の前まで）
    static func section(tableID: UInt8, body: [UInt8]) -> [UInt8] {
        let length = body.count + 4
        var bytes = [tableID, 0xF0 | UInt8(length >> 8), UInt8(length & 0xFF)] + body
        let crc = crc32(bytes)
        bytes += [UInt8(crc >> 24), UInt8(crc >> 16 & 0xFF), UInt8(crc >> 8 & 0xFF), UInt8(crc & 0xFF)]
        return bytes
    }

    /// 日本時間の年月日時分秒を、MJD＋BCD の 5 バイトに
    static func time(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> [UInt8] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        let mjd = Int(date.timeIntervalSince1970 / 86400) + 40587
        func bcd(_ value: Int) -> UInt8 { UInt8((value / 10) << 4 | value % 10) }
        return [UInt8(mjd >> 8), UInt8(mjd & 0xFF), bcd(hour), bcd(minute), bcd(second)]
    }

    /// 日本時間の Date
    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    struct Event {
        var eventID: UInt16
        var start: [UInt8]
        /// 長さ（時・分）
        var hours: Int
        var minutes: Int
        var title: [UInt8]?
        /// コンテント記述子の本体（2 バイトずつ）。nil なら付けない
        var content: [UInt8]? = nil
        /// 拡張形式イベント記述子の項目（名前と中身。ARIB の符号）。空なら付けない
        var extendedItems: [(label: [UInt8], value: [UInt8])] = []
        /// 分かれた拡張形式イベント記述子（1 つが 1 つの記述子。descriptor_number は並びの順）。`extendedItems` の後ろに付ける
        var extendedDescriptors: [[(label: [UInt8], value: [UInt8])]] = []
    }

    /// 「番組名」（拡張形式イベント記述子の項目の名前）
    static let extendedTitleLabel: [UInt8] = [0x48, 0x56, 0x41, 0x48, 0x4C, 0x3E]

    /// EIT のセクション
    static func eit(tableID: UInt8, serviceID: UInt16, version: UInt8, sectionNumber: UInt8, events: [Event]) -> [UInt8] {
        var body: [UInt8] = [UInt8(serviceID >> 8), UInt8(serviceID & 0xFF), 0xC1 | version << 1, sectionNumber, sectionNumber,
                             UInt8(transportStreamID >> 8), UInt8(transportStreamID & 0xFF),
                             UInt8(originalNetworkID >> 8), UInt8(originalNetworkID & 0xFF), sectionNumber, tableID]
        for event in events {
            var descriptors: [UInt8] = []
            if let title = event.title {
                // 短形式イベント記述子：言語「jpn」・番組名・概要（空）
                let content: [UInt8] = [0x6A, 0x70, 0x6E, UInt8(title.count)] + title + [0]
                descriptors = [0x4D, UInt8(content.count)] + content
            }
            if let content = event.content {
                descriptors += [0x54, UInt8(content.count)] + content
            }
            let extended = (event.extendedItems.isEmpty ? [] : [event.extendedItems]) + event.extendedDescriptors
            for (number, entries) in extended.enumerated() {
                // 拡張形式イベント記述子：番号・最後の番号・言語「jpn」・項目の並び・本文（空）
                let items = entries.flatMap { [UInt8($0.label.count)] + $0.label + [UInt8($0.value.count)] + $0.value }
                let content: [UInt8] = [UInt8(number << 4 | (extended.count - 1)), 0x6A, 0x70, 0x6E, UInt8(items.count)] + items + [0]
                descriptors += [0x4E, UInt8(content.count)] + content
            }
            func bcd(_ value: Int) -> UInt8 { UInt8((value / 10) << 4 | value % 10) }
            body += [UInt8(event.eventID >> 8), UInt8(event.eventID & 0xFF)] + event.start
                + [bcd(event.hours), bcd(event.minutes), 0x00]
                + [0x80 | UInt8(descriptors.count >> 8), UInt8(descriptors.count & 0xFF)] + descriptors
        }
        return section(tableID: tableID, body: body)
    }

    /// セクションを TS パケットに分ける
    static func packets(pid: UInt16, section: [UInt8], continuity: inout UInt8) -> Data {
        var data = Data()
        var remaining = [0] + section   // pointer_field
        var first = true
        while !remaining.isEmpty {
            let payload = Array(remaining.prefix(184))
            remaining.removeFirst(payload.count)
            var packet: [UInt8] = [0x47, (first ? 0x40 : 0) | UInt8(pid >> 8), UInt8(pid & 0xFF), 0x10 | continuity]
            packet += payload + Array(repeating: 0xFF, count: 184 - payload.count)
            continuity = (continuity + 1) & 0x0F
            data.append(contentsOf: packet)
            first = false
        }
        return data
    }
}

@Suite("ProgramDisplay（オーバーレイの番組の文字）")
struct ProgramDisplayTests {
    private func event(start: Date?, duration: Int?) -> BroadcastEvent {
        BroadcastEvent(tableID: 0x4E, serviceID: 1024, eventID: 1, start: start, duration: duration, title: "番組", text: "", lossless: true)
    }

    @Test("終わった・予約できる・検索に出すの判定と、終わりの分からない番組の扱い")
    func timeJudgements() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(1800)
        let program = event(start: start, duration: 1800)
        #expect(!program.hasEnded(at: end.addingTimeInterval(-1)) && program.hasEnded(at: end))
        #expect(program.isReservable(at: end.addingTimeInterval(-1)) && !program.isReservable(at: end))
        #expect(program.isOnAirOrUpcoming(at: start) && !program.isOnAirOrUpcoming(at: end))
        // 終わりが分からない番組：終わったことにしない・予約できない・始まる前だけ検索に出す
        let open = event(start: start, duration: nil)
        #expect(!open.hasEnded(at: end) && !open.isReservable(at: start))
        #expect(open.isOnAirOrUpcoming(at: start.addingTimeInterval(-1)) && !open.isOnAirOrUpcoming(at: start))
    }

    @Test("開始と終了を日本時間の「時:分」で出す")
    func timeRange() {
        #expect(ProgramDisplay.timeRange(event(start: SISample.date(2026, 11, 4, 21, 0), duration: 3600)) == "21:00〜22:00")
        #expect(ProgramDisplay.timeRange(event(start: SISample.date(2026, 11, 4, 23, 45), duration: 1800)) == "23:45〜0:15")
        #expect(ProgramDisplay.timeRange(event(start: SISample.date(2026, 11, 4, 21, 0), duration: nil)) == "21:00〜")
        #expect(ProgramDisplay.timeRange(event(start: nil, duration: nil)) == "時間未定")
    }
}
