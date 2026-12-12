import Foundation

// 予約・録画の局と、局の一覧の局を照らす決まり（録画の停止・予約の局名・録画の局名・録画中の局で共通。2026-12-12 にまとめた）

extension ScheduleChannel {
    /// 同じ局か。放送の種類と serviceID で照らす（`channelType` は比べない。予約と録画で値が食い違っても同じ局とみなす）
    public func isSameService(as channel: Channel) -> Bool {
        broadcastingType == channel.broadcastingType && serviceID == channel.serviceID
    }

    public func isSameService(as other: ScheduleChannel) -> Bool {
        broadcastingType == other.broadcastingType && serviceID == other.serviceID
    }
}

/// 予約・録画の局の局名を、局の一覧から引く
public enum ServiceName {
    /// 同じ局（`isSameService`）で名前の空でない項目の、最後のものの名前。引けなければ nil。
    /// `channels` は放送の種類をまたいでよい（地上・BS・CS の一覧をつないだもの）
    public static func lookup(_ channel: ScheduleChannel, in channels: [Channel]) -> String? {
        channels.last { channel.isSameService(as: $0) && !$0.serviceName.isEmpty }?.serviceName
    }
}
