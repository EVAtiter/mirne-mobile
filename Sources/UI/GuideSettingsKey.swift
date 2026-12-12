import Foundation

// 番組表の設定の鍵（UserDefaults。macOS と iPad の番組表で共通）

/// 番組表の設定の鍵（UserDefaults）
enum GuideSettingsKey {
    /// サブチャンネルも並べるか（既定は `defaultShowsSubchannels`）
    static let showsSubchannels = "guideShowsSubchannels"
    /// サブチャンネルを並べるかの既定（設定の画面・番組表・視聴の画面の局のメニューで共通）
    static let defaultShowsSubchannels = false

    /// 保存したサブチャンネルの設定（未設定なら既定）
    static var savedShowsSubchannels: Bool {
        UserDefaults.standard.object(forKey: showsSubchannels) as? Bool ?? defaultShowsSubchannels
    }
}
