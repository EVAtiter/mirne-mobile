import Foundation
import Observation
import os

// 番組表に並べる局。
//
// 局は nasne のチャンネル一覧（`status/channelListGet`。地上と BS）から作る。一覧はほかの画面と共通の `ChannelCatalog` が持つ。テレビのサービスだけを並べ、
// サブチャンネル（地上は同じ TS の中の、本チャンネルでないテレビのサービス。BS は補助のサービスの一覧。`Channel.subchannelServiceIDs`）は既定で隠す。
// 局のロゴは画面に共通の置き場（`ChannelLogoModel`）から、見ている放送の種類の分を引く。取れなくても番組表は出す
// （ロゴの無い局名だけになる。torne mobile HB と同じ）。
// AppKit・SwiftUI に依存させない。

/// 番組表に並べる局の一覧のモデル
@MainActor
@Observable
public final class GuideLineupModel {
    /// 見ている放送の種類の局の一覧（共通の `ChannelCatalog` のもの）
    public var channels: Loadable<[Channel]> { catalog.channels }
    /// サブチャンネルも並べるか（既定は隠す）
    public var showsSubchannels: Bool
    /// 見ている放送の種類（地上・BS。BS の局の一覧が無ければ地上だけ）
    public var broadcastingType = BroadcastingType.terrestrial
    /// 見ている放送の種類の局のロゴ（serviceID → PNG）。読めるまでと、読めなかったときは空
    public var logos: [Int: Data] { logoModel?.logos(for: catalog.broadcastingType) ?? [:] }

    /// 放送の種類ごとの局の一覧（地上は必ずある）
    private let catalogs: [Int: ChannelCatalog]
    /// 見ている放送の種類の局の一覧（無い種類なら地上）
    private var catalog: ChannelCatalog { catalogs[broadcastingType] ?? catalogs[BroadcastingType.terrestrial]! }
    /// 局のロゴの共通の置き場（無ければロゴを出さない）
    private let logoModel: ChannelLogoModel?
    private static let logger = Logger(subsystem: AppLog.subsystem, category: "epg")

    public init(channels: ChannelCatalog, bsChannels: ChannelCatalog? = nil, csChannels: ChannelCatalog? = nil,
                logos: ChannelLogoModel? = nil, showsSubchannels: Bool = false) {
        var catalogs = [BroadcastingType.terrestrial: channels]
        catalogs[BroadcastingType.bs] = bsChannels
        catalogs[BroadcastingType.cs] = csChannels
        self.catalogs = catalogs
        logoModel = logos
        self.showsSubchannels = showsSubchannels
    }

    /// 並べる局（地上はリモコンキーの順・サブチャンネルは同じ局の本チャンネルのすぐ右・キーの無い局は後ろ。BS はチャンネル番号の順）
    public var lineup: [Channel] {
        guard let channels = channels.value else { return [] }
        return Self.lineup(channels, broadcastingType: catalog.broadcastingType, showsSubchannels: showsSubchannels)
    }

    /// 読み込む（読み込み済みなら読み直さない。失敗していたら読み直す）
    public func load() async {
        await catalog.load()
    }

    /// 局のロゴを読む。起動したときに共通の置き場が読むので、まだ読めていないときと、`reload`（手動の更新）のときだけ読み直す。
    /// 失敗しても誤りは出さず、前に読めたロゴを残す（ロゴは番組表の飾りなので、番組表を止めない）
    public func loadLogos(reload: Bool = false) async {
        guard let logoModel, reload || !logoModel.fetched else { return }
        await logoModel.refresh()
    }

    /// 放送の種類に合わせてテレビのサービスを並べる（地上は `lineup(_:showsSubchannels:)`、衛星〔BS・CS〕は 3 桁のチャンネル番号の順）
    nonisolated static func lineup(_ channels: [Channel], broadcastingType: Int, showsSubchannels: Bool) -> [Channel] {
        guard broadcastingType != BroadcastingType.terrestrial else { return lineup(channels, showsSubchannels: showsSubchannels) }
        let subchannels = Channel.subchannelServiceIDs(channels, broadcastingType: broadcastingType)
        return channels
            .filter { $0.serviceType == Channel.televisionServiceType }
            .filter { showsSubchannels || !subchannels.contains($0.serviceID) }
            .sorted { ($0.channelNumber, $0.serviceID) < ($1.channelNumber, $1.serviceID) }
    }

    /// 地上のテレビのサービスを並べる。サブチャンネルは `showsSubchannels` のときだけ。
    ///
    /// 並びは局（同じネットワーク・TS）ごとに、その局のリモコンキーの順。局の中は本チャンネル、サブチャンネルの順（serviceID の順）。
    /// nasne はサブチャンネルのリモコンキーを 0 で返すので、0 はキーが無いものとして扱い、局のキーは本チャンネルのものを使う
    /// （0 をそのまま並べると、サブチャンネルが左端にまとまり、番組の無い列ばかりが見えた。2026-11-19 実機）
    nonisolated static func lineup(_ channels: [Channel], showsSubchannels: Bool) -> [Channel] {
        let subchannels = Channel.subchannelServiceIDs(channels)
        let television = channels
            .filter { $0.serviceType == Channel.televisionServiceType }
            .filter { showsSubchannels || !subchannels.contains($0.serviceID) }
        // 局ごとのリモコンキー（その局のテレビのサービスの、0 でない最小のキー）
        var stationKeys: [[Int]: Int] = [:]
        for channel in channels where channel.serviceType == Channel.televisionServiceType {
            guard let key = channel.remoteControlKey else { continue }
            let station = [channel.networkID, channel.transportStreamID]
            stationKeys[station] = min(stationKeys[station] ?? key, key)
        }
        func sortKey(_ channel: Channel) -> (Int, Int, Int, Int) {
            let stationKey = stationKeys[[channel.networkID, channel.transportStreamID]]
            // キーのある局が先（キーの順）、無い局は後ろ（TS の順）。局の中は本チャンネルが先、その後は serviceID の順
            return (stationKey == nil ? 1 : 0, stationKey ?? channel.transportStreamID,
                    subchannels.contains(channel.serviceID) ? 1 : 0, channel.serviceID)
        }
        return television.sorted { sortKey($0) < sortKey($1) }
    }
}

/// 番組表の放送の種類の切り替え（地上・BS・CS。BS・CS は受信している台だけ出す）
public enum GuideBands {
    /// 切り替えに出す名前
    public static func label(_ broadcastingType: Int) -> String {
        switch broadcastingType {
        case BroadcastingType.terrestrial: "地上"
        case BroadcastingType.bs: "BS"
        case BroadcastingType.cs: "CS"
        default: "\(broadcastingType)"
        }
    }

    /// 選べる放送の種類（BS・CS の番組表を受信していると分かったときだけ足す。分からない間は地上だけ）
    public static func available(bsReceives: Bool, csReceives: Bool = false) -> [Int] {
        [BroadcastingType.terrestrial] + (bsReceives ? [BroadcastingType.bs] : []) + (csReceives ? [BroadcastingType.cs] : [])
    }
}
