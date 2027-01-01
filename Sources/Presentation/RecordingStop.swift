import Foundation

/// 録画を止めた後、予約の一覧から消えるのを待つ間隔と回数。
/// nasne は止める頼みに応えた直後の一覧にはまだその予約を載せていて、0.5 秒後には消えていた（2026-12-07 の実測）。
/// 待たずに読み直すと、止めた予約が画面に残って見える。体感に関わるので、変えるときは実機で確かめる
public enum RecordingStopTiming {
    /// 読み直す前に待つ時間
    public static let removalCheckInterval: Duration = .milliseconds(500)
    /// 読み直す回数の上限（消えなくても、これだけ待ったら戻る。止める頼みは受け付けられているので誤りにはしない）
    public static let removalCheckLimit = 6
}

/// 録画中の番組を止める（予約の画面の録画中の予約と、録画の画面の録画中の録画から）。
///
/// 録画中の予約を消すと録画が止まり、止めるまでに録れた分は録画として残る（公式の torne® mobile の「録画を停止する」と同じ頼み）。
/// 録画の画面と番組表からは、その録画（番組）と同じ局で今録画している予約を予約の一覧から探して止める
public struct RecordingStopper: Sendable {
    private let schedules: any ScheduleService
    private let service: any RecordingStopService
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async -> Void

    public init(schedules: any ScheduleService, service: any RecordingStopService, now: @escaping @Sendable () -> Date = { Date() },
                sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        self.schedules = schedules
        self.service = service
        self.now = now
        self.sleep = sleep
    }

    /// 録画中の予約を止める。止められなければ誤りを返す（自動で再試行しない）。
    /// 止めたら、予約の一覧からその予約が消えるまで待ってから戻る（呼び出し元はその後に一覧を読み直す）
    public func stop(_ schedule: RecordSchedule) async -> ErrorPresentation? {
        do {
            try await service.stopRecording(scheduleID: schedule.id)
        } catch {
            return ErrorText.present(error)
        }
        await waitUntilRemoved(id: schedule.id)
        return nil
    }

    /// 予約の一覧からその予約が消えるまで、間を置いて読み直す（読めないとき・上限まで消えないときもそのまま戻る）
    private func waitUntilRemoved(id: String) async {
        for _ in 0..<RecordingStopTiming.removalCheckLimit {
            await sleep(RecordingStopTiming.removalCheckInterval)
            guard let list = try? await schedules.schedules() else { return }
            if !list.contains(where: { $0.id == id }) { return }
        }
    }

    /// 録画中の録画を止める。予約の一覧を読み直し、同じ局で今録画している予約を止める
    public func stop(recordingOf title: RecordedTitle) async -> ErrorPresentation? {
        let list: [RecordSchedule]
        do {
            list = try await schedules.schedules()
        } catch {
            return ErrorText.present(error)
        }
        guard let schedule = RecordingStop.schedule(recording: title, in: list, now: now()) else {
            return ErrorText.recordingStopScheduleNotFound
        }
        return await stop(schedule)
    }

    /// 何を止めるかで振り分ける（画面の 3 つの入口は、どれも `AppEnvironment.stopRecording` からこれを呼ぶ）
    public func stop(_ target: RecordingStopTarget) async -> ErrorPresentation? {
        switch target {
        case .schedule(let schedule): await stop(schedule)
        case .recording(let title): await stop(recordingOf: title)
        case .program(let event, let channel): await stop(recordingOf: event, on: channel)
        }
    }

    /// 番組表の放送中の番組の録画を止める。予約の一覧を読み直し、同じ局で今録画している予約を止める
    public func stop(recordingOf event: BroadcastEvent, on channel: Channel) async -> ErrorPresentation? {
        let list: [RecordSchedule]
        do {
            list = try await schedules.schedules()
        } catch {
            return ErrorText.present(error)
        }
        guard let schedule = RecordingStop.schedule(recording: event, on: channel, in: list, now: now()) else {
            return ErrorText.recordingStopScheduleNotFound
        }
        return await stop(schedule)
    }
}

/// 止める録画（入口ごとに持っているもの）
public enum RecordingStopTarget: Sendable {
    /// 予約の画面：録画中の予約
    case schedule(RecordSchedule)
    /// 録画の画面：録画中の録画（当たる予約を探して止める）
    case recording(RecordedTitle)
    /// 番組表：放送中の番組と局（当たる予約を探して止める）
    case program(BroadcastEvent, Channel)
}

/// 録画を止めるときの決まりと文言（画面と試験で同じものを使う）
public enum RecordingStop {
    /// 操作の名前（公式の torne® mobile と同じ）
    public static let actionTitle = "録画を停止する…"
    /// 確かめの題（公式の確認画面の「この番組の録画を停止してよろしいですか?」を、このアプリの確かめの形に合わせた）
    public static let confirmTitle = "この番組の録画を停止しますか？"
    /// 確かめの本文
    public static let confirmMessage = "ここまで録画した分は、録画として残ります。"
    /// 確かめの本文の全体（1 行目に時刻と番組名、2 行目に `confirmMessage`。3 つの入口で同じ形。番組名が空なら「（番組名なし）」）
    public static func confirmBody(time: String, title: String) -> String {
        "\(time)　\(ProgramTitleText.display(title))\n\(confirmMessage)"
    }
    /// 停止のボタンの説明（マウスを重ねたとき）
    public static let buttonHelp = "この番組の録画を停止する（ここまで録画した分は残ります）"
    /// 止められなかったときの知らせの前置き
    public static let noticePrefix = "録画の停止"
    /// 確かめの実行のボタン
    public static let confirmButton = "停止"
    /// 操作の絵（SF Symbols）
    public static let symbol = "stop.fill"

    /// 録画中の録画に当たる予約：同じ局で、今が予約の時間の中にあるもの。ちょうど 1 つのときだけ返す（取り違えて別の予約を消さないため）
    public static func schedule(recording title: RecordedTitle, in schedules: [RecordSchedule], now: Date) -> RecordSchedule? {
        guard title.isRecording, let channel = title.channel else { return nil }
        let matches = schedules.filter { $0.channel.isSameService(as: channel) && ScheduleTiming($0, now: now) == .recording }
        return matches.count == 1 ? matches[0] : nil
    }

    /// 番組表の番組に当たる録画中の予約：番組が今放送中で、同じ局（放送の種類と serviceID）で今が予約の時間の中にあるもの。
    /// ちょうど 1 つのときだけ返す。放送中でない番組には停止を出さない（公式の torne® mobile も、録画中の番組にだけ出す）
    public static func schedule(recording event: BroadcastEvent, on channel: Channel, in schedules: [RecordSchedule], now: Date) -> RecordSchedule? {
        guard event.isOnAir(at: now) else { return nil }
        let matches = schedules.filter {
            $0.channel.isSameService(as: channel) && ScheduleTiming($0, now: now) == .recording
        }
        return matches.count == 1 ? matches[0] : nil
    }
}
