import SwiftUI

// 視聴の画面の操作部で選ぶもの（速さ・画質・ライブの局）

/// 操作部の一覧の 1 項目（速さ・画質・二重音声・局）
struct ViewerChoice: Identifiable {
    let id: String
    let title: String
    let isSelected: Bool
    var isDisabled = false
    /// 節の見出し（続く選択肢で同じなら 1 つの節。nil なら節に分けない）
    var section: String? = nil
    let action: () -> Void

    /// 続く選択肢を節ごとにまとめる（見出しの出てきた順）
    static func sections(_ choices: [ViewerChoice]) -> [(title: String?, choices: [ViewerChoice])] {
        var result: [(title: String?, choices: [ViewerChoice])] = []
        for choice in choices {
            if let last = result.last, last.title == choice.section {
                result[result.count - 1].choices.append(choice)
            } else {
                result.append((choice.section, [choice]))
            }
        }
        return result
    }
}

/// 速さのメニュー（操作部。録画だけ。等速のときはメーターの絵、ほかの速さのときは今の速さを出す。2026-11-23）
struct RateMenu: View {
    let rate: Double
    /// 替えられるか（録画中の録画は等速だけ）
    let canChange: Bool
    let select: (Double) -> Void

    var body: some View {
        ViewerChoiceMenu(choices: PlaybackRatePolicy.rates.map { choice in
            ViewerChoice(id: PlaybackRatePolicy.label(choice), title: PlaybackRatePolicy.label(choice), isSelected: choice == rate) { select(choice) }
        }) {
            if rate == PlaybackRatePolicy.normal {
                Image(systemName: ViewerControlsSymbol.rate)
            } else {
                Text(PlaybackRatePolicy.label(rate))
            }
        }
        .accessibilityLabel(rate == PlaybackRatePolicy.normal ? "速度" : "速度 \(PlaybackRatePolicy.label(rate))")
        .disabled(!canChange)
        .help(canChange ? "再生速度を切り替える（S）" : "録画中の録画は等速で再生します")
    }
}

/// 画質のメニュー（操作部。今の画質の名前を出し、押すと選べる画質の一覧。2026-11-20 に決めた）
struct QualityMenu: View {
    let choices: [TitleResource]
    let current: TitleResource?
    let select: (TitleResource) -> Void

    var body: some View {
        ViewerChoiceMenu(choices: choices.map { resource in
            ViewerChoice(id: resource.url, title: RecordingFormat.resourceQuality(resource.quality),
                         isSelected: resource.quality == current?.quality) { select(resource) }
        }) {
            Text(RecordingFormat.resourceQuality(current?.quality))
        }
        .help("画質を切り替える（Q）")
    }
}

/// ライブの局のメニュー（操作部の左。押すと局の一覧：リモコンキー・局名・放送中の番組名。2026-11-20 に決めた）
struct LiveStationMenu: View {
    let live: LiveModel
    let current: LiveStationKey?
    let showsSubchannels: Bool
    /// 見出しの局名を 1 行で切るか（狭い画面。切らなければ局名の幅いっぱいに出す）
    var truncatesTitle = false
    let select: (LiveStation) -> Void
    /// 画面の幅が狭いときは、一覧を局名だけにする（放送中の番組名を添えると、狭い一覧では局名まで切れた。2026-11-23）
    @Environment(\.viewerIsNarrow) private var narrow

    var body: some View {
        let currentStation = current.flatMap { live.station($0) }
        let stations = Self.items(live.stations(showsSubchannels: showsSubchannels), current: currentStation)
        // 放送の種類が 2 つ以上なら「地上」「BS」の節に分ける
        let sectioned = Set(stations.map(\.channel.broadcastingType)).count > 1
        ViewerChoiceMenu(choices: stations.map { station in
            ViewerChoice(id: "\(station.key)", title: Self.itemText(station, program: narrow ? nil : live.programs[station.key]),
                         isSelected: station.key == current, isDisabled: station.unavailableReason != nil,
                         section: sectioned ? GuideBands.label(station.channel.broadcastingType) : nil) { select(station) }
        }, truncatesLabel: truncatesTitle) {
            Text(currentStation.map(Self.title) ?? "局を選ぶ")
        }
        .help("局を選ぶ（↑↓・数字キー）")
        // 操作部を出すたびに放送中の番組名を引き直す（番組の境目で古くならないように）
        .task { await live.refreshPrograms() }
    }

    /// 一覧に並べる局（番組表から隠したサブチャンネルを見ているときは、それも同じ放送の種類の最後に入れる）
    static func items(_ stations: [LiveStation], current: LiveStation?) -> [LiveStation] {
        guard let current, !stations.contains(where: { $0.key == current.key }) else { return stations }
        let band = current.channel.broadcastingType
        let end = (stations.lastIndex { $0.channel.broadcastingType == band }).map { $0 + 1 } ?? stations.endIndex
        var items = stations
        items.insert(current, at: end)
        return items
    }

    /// メニューの見出し（地上はリモコンキー、BS はチャンネル番号と局名）
    static func title(_ station: LiveStation) -> String {
        ChannelMenuLabel.text(station.channel)
    }

    /// 一覧の 1 行（見られない局は理由を添える）
    static func itemText(_ station: LiveStation, program: String?) -> String {
        var text = title(station)
        if let program { text += "　\(program)" }
        if let reason = station.unavailableReason { text += "（\(reason)）" }
        return text
    }
}
