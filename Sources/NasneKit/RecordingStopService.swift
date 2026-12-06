import Foundation

/// 録画中の番組を止める（`schedule/reservedInfoDelete`。ポート 64220・トークン付き）。
///
/// 録画中の予約を消すと録画が止まり、止めるまでに録れた分は録画として残る。公式の torne® mobile の「録画を停止する」と
/// 同じ頼み（2026-12-06・Buffalo 製で観測）。自動で再試行しない
public struct WebAPIRecordingStopService: Sendable {
    private let transport: WebAPITransport

    /// トークンを付けて送るので、トークンを持った transport を渡す
    public init(transport: WebAPITransport) {
        self.transport = transport
    }

    /// 録画中の予約を止める。ID は予約の一覧の item id
    public func stopRecording(scheduleID: String) async throws {
        let endpoints = transport.endpoints
        let names = endpoints.parameters
        _ = try await transport.postJSON(endpoints.reservedInfoDelete,
                                         form: [names.scheduleID: scheduleID, names.forceFlag: endpoints.recordingStopForceFlag])
    }
}
