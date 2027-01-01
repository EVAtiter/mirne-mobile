import Foundation
import Synchronization
import Testing

// 録画中の番組を止める。頼みの形（宛先・本文・トークン）・録画から予約を探す決まり・止められないときの文言。値は架空

/// xsrs の予約（局と時刻だけ。番組名は入れない）
private func schedule(id: String, start: Date, duration: Int = 1800, serviceID: Int = 0x41f0) throws -> RecordSchedule {
    let item = XSRSItem(id: id, fields: [
        "scheduledStartDateTime": NasneDateTime.format(start), "scheduledDuration": String(duration),
        "scheduledChannelID": String(format: "0x%04x", serviceID)],
        attributes: ["scheduledChannelID": ["broadcastingType": "2", "channelType": "2"]])
    return try RecordSchedule(item: item, source: "test")
}

/// 架空の録画（録画中かどうかと局だけ）
private func title(id: String = "9", recording: Bool, serviceID: Int? = 0x41f0) throws -> RecordedTitle {
    var fields = ["title": "架空番組", "recordingFlag": recording ? "1" : "0"]
    var attributes: [String: [String: String]] = [:]
    if let serviceID {
        fields["scheduledChannelID"] = String(format: "0x%04x", serviceID)
        attributes["scheduledChannelID"] = ["broadcastingType": "2", "channelType": "2"]
    }
    return try RecordedTitle(item: XSRSItem(id: id, fields: fields, attributes: attributes), source: "test")
}

/// 架空の番組（番組表の番組。地上の局 0x41f0）
private func event(start: Date, minutes: Int = 30, serviceID: Int = 0x41f0) -> BroadcastEvent {
    BroadcastEvent(tableID: 0x4E, serviceID: UInt16(serviceID), eventID: 1, start: start, duration: minutes * 60,
                   title: "架空番組", text: "", lossless: true)
}

/// 架空の局（地上・テレビ）
private func station(serviceID: Int = 0x41f0) -> Channel {
    Channel(broadcastingType: BroadcastingType.terrestrial, networkID: 0x7FE0, transportStreamID: 1, serviceID: serviceID,
            serviceType: Channel.televisionServiceType, channelNumber: 1, serviceName: "架空局", remoteControlKeyID: 1)
}

/// 決まった予約の一覧を返す（読めないこともある）。書き込みは呼ばれない前提
private final class ListedSchedules: ScheduleService, Sendable {
    private let list: [RecordSchedule]
    private let fails: Bool
    init(_ list: [RecordSchedule], fails: Bool = false) { self.list = list; self.fails = fails }
    func schedules() async throws -> [RecordSchedule] {
        if fails { throw NasneError.unreachable("test", cause: URLError(.timedOut)) }
        return list
    }
    func conflicts(for schedule: NewRecordSchedule) async throws -> [RecordSchedule] { Issue.record("呼ばれない"); return [] }
    func create(_ schedule: NewRecordSchedule) async throws -> String { Issue.record("呼ばれない"); return "" }
    func update(_ update: ScheduleUpdate) async throws { Issue.record("呼ばれない") }
    func delete(id: String) async throws { Issue.record("呼ばれない") }
}

/// 予約の一覧を返し、読んだ回数を数える。`clearsAfter` 回読んだ後は空を返す（止めた予約が少し遅れて消える nasne）
private final class DelayedRemoval: ScheduleService, Sendable {
    private let list: [RecordSchedule]
    private let clearsAfter: Int
    private let reads = Mutex(0)
    init(_ list: [RecordSchedule], clearsAfter: Int) { self.list = list; self.clearsAfter = clearsAfter }
    var readCount: Int { reads.withLock { $0 } }
    func schedules() async throws -> [RecordSchedule] {
        let count = reads.withLock { $0 += 1; return $0 }
        return count > clearsAfter ? [] : list
    }
    func conflicts(for schedule: NewRecordSchedule) async throws -> [RecordSchedule] { [] }
    func create(_ schedule: NewRecordSchedule) async throws -> String { "" }
    func update(_ update: ScheduleUpdate) async throws {}
    func delete(id: String) async throws {}
}

/// 止めた予約の ID を控える（誤りを返すこともできる）
private final class RecordedStops: RecordingStopService, Sendable {
    private let stopped = Mutex<[String]>([])
    private let error: NasneError?
    init(error: NasneError? = nil) { self.error = error }
    var ids: [String] { stopped.withLock { $0 } }
    func stopRecording(scheduleID: String) async throws {
        stopped.withLock { $0.append(scheduleID) }
        if let error { throw error }
    }
}

@Suite("録画を止める")
struct RecordingStopTests {
    @Test("確かめの文は、番組名が空なら（番組名なし）")
    func confirmBodyForUntitled() {
        #expect(RecordingStop.confirmBody(time: "20:00", title: "架空番組").contains("架空番組"))
        #expect(RecordingStop.confirmBody(time: "20:00", title: "").contains("（番組名なし）"))
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("reservedInfoDelete に予約の ID と forceFlag=0 をトークン付きで送る（書き込み用の口へ・再試行しない）")
    func sendsStopRequest() async throws {
        let http = MockHTTP()
        http.reply("/schedule/reservedInfoDelete", method: "POST", body: Data(#"{"errorcode": 0}"#.utf8))
        let transport = WebAPITransport(host: NasneFixture.host, client: http, tokens: TokenProvider(pin: "334455"))
        try await WebAPIRecordingStopService(transport: transport).stopRecording(scheduleID: "12345678901234567890")
        let request = try #require(http.sentRequests.first)
        #expect(http.sentRequests.count == 1)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/schedule/reservedInfoDelete")
        #expect(request.url?.port == NasneProfiles.standard.ports.recordingWrite)
        #expect(request.value(forHTTPHeaderField: "X-DTVToken") != nil)
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        #expect(body.split(separator: "&").sorted() == ["forceFlag=0", "id=12345678901234567890"])
    }

    @Test("nasne が errorcode を返したら誤りにする")
    func rejectsErrorCode() async throws {
        let http = MockHTTP()
        http.reply("/schedule/reservedInfoDelete", method: "POST", body: Data(#"{"errorcode": 1}"#.utf8))
        let transport = WebAPITransport(host: NasneFixture.host, client: http, tokens: TokenProvider(pin: "334455"))
        await #expect(throws: NasneError.self) {
            try await WebAPIRecordingStopService(transport: transport).stopRecording(scheduleID: "1")
        }
        #expect(http.sentRequests.count == 1)
    }

    @Test("録画中の録画に当たる予約は、同じ局で今が予約の時間の中にあるもの")
    func matchesRecordingSchedule() throws {
        let current = try schedule(id: "1", start: now.addingTimeInterval(-600))
        let later = try schedule(id: "2", start: now.addingTimeInterval(3600))
        let otherChannel = try schedule(id: "3", start: now.addingTimeInterval(-600), serviceID: 0x0400)
        let found = RecordingStop.schedule(recording: try title(recording: true), in: [later, otherChannel, current], now: now)
        #expect(found?.id == "1")
    }

    @Test("録画中でない・局が無い・当たる予約が無いか 2 つ以上なら探さない（別の予約を消さない）")
    func refusesAmbiguousMatch() throws {
        let current = try schedule(id: "1", start: now.addingTimeInterval(-600))
        let overlapping = try schedule(id: "2", start: now.addingTimeInterval(-300))
        #expect(RecordingStop.schedule(recording: try title(recording: false), in: [current], now: now) == nil)
        #expect(RecordingStop.schedule(recording: try title(recording: true, serviceID: nil), in: [current], now: now) == nil)
        #expect(RecordingStop.schedule(recording: try title(recording: true), in: [], now: now) == nil)
        #expect(RecordingStop.schedule(recording: try title(recording: true), in: [current, overlapping], now: now) == nil)
    }

    @Test("録画の画面から止めると、予約の一覧を読み直して当たる予約を止める")
    func stopsFromTitle() async throws {
        let stops = RecordedStops()
        let list = [try schedule(id: "7", start: now.addingTimeInterval(-600))]
        let stopper = RecordingStopper(schedules: ListedSchedules(list), service: stops, now: { [now] in now }, sleep: { _ in })
        #expect(await stopper.stop(recordingOf: try title(recording: true)) == nil)
        #expect(stops.ids == ["7"])
    }

    @Test("当たる予約が無ければ止めずに文言を返す")
    func reportsMissingSchedule() async throws {
        let stops = RecordedStops()
        let stopper = RecordingStopper(schedules: ListedSchedules([]), service: stops, now: { [now] in now }, sleep: { _ in })
        #expect(await stopper.stop(recordingOf: try title(recording: true)) == ErrorText.recordingStopScheduleNotFound)
        #expect(stops.ids.isEmpty)
    }

    @Test("予約の一覧が読めない・止める頼みが断られたら、誤りの文言を返す")
    func reportsFailures() async throws {
        let unreadable = RecordingStopper(schedules: ListedSchedules([], fails: true), service: RecordedStops(), now: { [now] in now }, sleep: { _ in })
        #expect(await unreadable.stop(recordingOf: try title(recording: true)) != nil)
        let refused = RecordedStops(error: NasneError.unreachable("test", cause: URLError(.timedOut)))
        let stopper = RecordingStopper(schedules: ListedSchedules([]), service: refused, now: { [now] in now }, sleep: { _ in })
        #expect(await stopper.stop(try schedule(id: "5", start: now)) != nil)
        #expect(refused.ids == ["5"])
    }

    @Test("番組表の番組に当たる予約は、番組が放送中で、同じ局で録画中のもの。放送中でない・別の局・2 つ以上なら探さない")
    func matchesGuideProgram() throws {
        let current = try schedule(id: "1", start: now.addingTimeInterval(-600))
        let otherChannel = try schedule(id: "3", start: now.addingTimeInterval(-600), serviceID: 0x0400)
        let onAir = event(start: now.addingTimeInterval(-600))
        #expect(RecordingStop.schedule(recording: onAir, on: station(), in: [otherChannel, current], now: now)?.id == "1")
        // 放送中でない番組（次の番組）には出さない
        #expect(RecordingStop.schedule(recording: event(start: now.addingTimeInterval(1200)), on: station(), in: [current], now: now) == nil)
        // 別の局の番組
        #expect(RecordingStop.schedule(recording: onAir, on: station(serviceID: 0x0408), in: [current], now: now) == nil)
        // 同じ局で録画中の予約が 2 つ
        let overlapping = try schedule(id: "2", start: now.addingTimeInterval(-300))
        #expect(RecordingStop.schedule(recording: onAir, on: station(), in: [current, overlapping], now: now) == nil)
    }

    @Test("番組表から止めると、予約の一覧を読み直して当たる予約を止める")
    func stopsFromGuide() async throws {
        let stops = RecordedStops()
        let list = [try schedule(id: "8", start: now.addingTimeInterval(-600))]
        let stopper = RecordingStopper(schedules: ListedSchedules(list), service: stops, now: { [now] in now }, sleep: { _ in })
        #expect(await stopper.stop(recordingOf: event(start: now.addingTimeInterval(-600)), on: station()) == nil)
        #expect(stops.ids == ["8"])
    }

    @Test("止めた後、予約の一覧から消えるまで間を置いて読み直す（上限で打ち切り、待った間隔を控える）")
    func waitsUntilRemoved() async throws {
        let target = try schedule(id: "4", start: now.addingTimeInterval(-600))
        let waits = Mutex<[Duration]>([])
        let delayed = DelayedRemoval([target], clearsAfter: 2)
        let stopper = RecordingStopper(schedules: delayed, service: RecordedStops(), now: { [now] in now },
                                       sleep: { duration in waits.withLock { $0.append(duration) } })
        #expect(await stopper.stop(target) == nil)
        // 1・2 回目はまだ載っていて、3 回目で消えた
        #expect(delayed.readCount == 3)
        #expect(waits.withLock { $0 } == Array(repeating: RecordingStopTiming.removalCheckInterval, count: 3))

        let stuck = DelayedRemoval([target], clearsAfter: .max)
        let limited = RecordingStopper(schedules: stuck, service: RecordedStops(), now: { [now] in now }, sleep: { _ in })
        #expect(await limited.stop(target) == nil)
        #expect(stuck.readCount == RecordingStopTiming.removalCheckLimit)
    }
}
