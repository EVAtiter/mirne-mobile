import Foundation

// 番組表（EPGStore）を引く鍵を、ネットワーク・TS・サービスの三つ組を持つ型から組む式。
// 前は番組表の画面・番組表のモデル・ライブの並び・組み立て・版数表の読み方に写しがあった（2026-12-12 にここへ集めた）

/// ネットワーク・TS・サービスの三つ組で局を指す型（nasne の局・ライブの局の鍵・版数表のレコード）
public protocol BroadcastServiceTriple {
    var networkID: Int { get }
    var transportStreamID: Int { get }
    var serviceID: Int { get }
}

extension BroadcastServiceTriple {
    /// 番組表（EPGStore）を引く鍵
    public var guideServiceKey: EPGStore.ServiceKey {
        EPGStore.ServiceKey(networkID: networkID, transportStreamID: transportStreamID, serviceID: serviceID)
    }
}

extension Channel: BroadcastServiceTriple {}
extension LiveStationKey: BroadcastServiceTriple {}
extension EPGServiceRef: BroadcastServiceTriple {}
