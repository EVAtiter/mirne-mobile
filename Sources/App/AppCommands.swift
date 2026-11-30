import SwiftUI

// メニュー（構成は 2026-11-20 に決めた）。
//
// SwiftUI の `.commands` で、mirne mobile・ファイル・編集・コントロール・表示・ウインドウ・ヘルプの 7 つを作る。
// 主ウインドウの操作（設定・マニュアル予約・削除・検索・更新・番組表の「現在」）は `MainCommandCenter` に頼みを置き、
// 画面がそれを受け取って行う（画面を開いていなければ、切り替えてから受け取る）。
// 文字だけのキー（スペース・Q・S・A・C・M・T・F）の項目は、視聴ウインドウが前にあるときだけ有効にする
// （主ウインドウの検索欄に打った文字をメニューが横取りしないため。視聴ウインドウは `FocusedValues.viewerIsKey` を置く）

/// アプリのメニュー
struct AppCommands: Commands {
    let environment: AppEnvironment
    let windowList: WindowListModel

    var body: some Commands {
        // mirne mobile：設定…（⌘,。ツールバーの「設定」と同じく主ウインドウのシート）
        CommandGroup(replacing: .appSettings) {
            MainCommandButton(environment: environment, title: "設定…", request: .settings, section: nil)
                .keyboardShortcut(",", modifiers: .command)
        }
        // ファイル
        CommandGroup(replacing: .newItem) {
            FileMenuItems(environment: environment)
        }
        // 編集：検索（⌘F。録画の検索欄へ移る）
        CommandGroup(after: .textEditing) {
            MainCommandButton(environment: environment, title: "検索", request: .searchRecordings, section: .recordings)
                .keyboardShortcut("f", modifiers: .command)
        }
        // コントロール：見始める項目（ライブで見る・選んだ録画の再生。主ウインドウから使う）と、
        // 視聴の操作（mirne の「チャンネル」と「音声」を 1 つにまとめた。視聴ウインドウが前にあるときだけ）
        CommandMenu("コントロール") {
            PlaybackStartMenuItems(environment: environment)
            Divider()
            ControlMenuItems(environment: environment)
        }
        // 表示：画面の切り替え・更新・番組表の「現在」・録画一覧の並べ方・文字の大きさ
        CommandGroup(before: .toolbar) {
            ViewMenuItems(environment: environment)
        }
        // ウインドウ：macOS のウインドウのメニューは外し（SystemWindowsMenuRemover）、このアプリに関わる項目だけの
        // メニューを代わりに置く。しまう・標準の大きさに戻す・常に最前面（視聴ウインドウ）・窓の一覧。
        // SwiftUI の項目（しまう・拡大/縮小・すべてを手前に移動・窓の一覧）は外すメニューの中にあるが、⌘M が重ならないよう空にする
        CommandGroup(replacing: .windowSize) {}
        CommandGroup(replacing: .windowArrangement) {}
        CommandGroup(replacing: .windowList) {}
        CommandMenu(WindowMenuWording.title) {
            WindowMenuItems(environment: environment, windowList: windowList)
        }
        // ヘルプ：ヘルプの本は無いので項目を外す（macOS の検索の欄は残る）
        CommandGroup(replacing: .help) {}
    }
}

/// 主ウインドウへ頼む項目（主ウインドウを前に出し、要るなら画面を切り替えてから頼む）
private struct MainCommandButton: View {
    let environment: AppEnvironment
    let title: String
    let request: MainRequest
    /// 切り替える画面（nil なら切り替えない）
    let section: MainSection?
    @Environment(\.openWindow) private var openWindow
    @AppStorage(MainWindowSettingsKey.section) private var selection: MainSection = .info

    var body: some View {
        Button(title) {
            openWindow(id: MainWindowID.main)
            if let section { selection = section }
            environment.mainCommands.request(request)
        }
        .disabled(environment.services == nil)
    }
}

// MARK: - ファイル

private struct FileMenuItems: View {
    let environment: AppEnvironment
    @AppStorage(MainWindowSettingsKey.section) private var selection: MainSection = .info

    var body: some View {
        // 局の一覧は予約の画面が開いたときに読むので、ここでは登録していれば押せる（読めなければ画面がシートを出さない）
        if ManualScheduleLabel.isOffered {
            MainCommandButton(environment: environment, title: ManualScheduleLabel.title + "…", request: .newSchedule, section: .schedules)
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!environment.isNasneOnline)

            Divider()
        }
        // 録画を削除…・予約を削除…（⌘⌫。選んでいる画面の項目に効く）
        switch selection {
        case .recordings:
            Button("録画を削除…") { environment.mainCommands.request(.deleteRecording) }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!canDeleteRecording)
        case .schedules:
            Button("予約を削除…") { environment.mainCommands.request(.deleteSchedule) }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(environment.mainCommands.schedules?.selectedSchedule == nil || !environment.isNasneOnline)
        default:
            Button("削除…") {}
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(true)
        }
    }

    private var canDeleteRecording: Bool {
        guard !environment.mainCommands.isSearchFieldFocused,
              let model = environment.mainCommands.recordings, let title = model.selectedTitle else { return false }
        return model.deletionBlocker(title) == nil
    }
}

// MARK: - コントロール

/// 見始める項目（コントロールの頭。主ウインドウから使うので、視聴ウインドウが前になくても押せる）
private struct PlaybackStartMenuItems: View {
    let environment: AppEnvironment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("ライブで見る") {
            openWindow(id: ViewerWindowID.main)
            Task { await environment.startLive() }
        }
        .keyboardShortcut("l", modifiers: .command)
        .disabled(environment.live == nil || !environment.isNasneOnline)

        // 選んだ録画の再生（名前は一覧の下の欄のボタンと同じ）
        let actions = playActions
        if actions.isEmpty {
            Button("再生") {}
                .keyboardShortcut("o", modifiers: .command)
                .disabled(true)
        } else {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                if index == 0 {
                    Button(action.label) { play(action) }.keyboardShortcut("o", modifiers: .command)
                } else {
                    Button(action.label) { play(action) }
                }
            }
        }
    }

    /// 選んだ録画の再生のボタン（一覧の下の欄と同じ。押せなければ空）
    private var playActions: [RecordingPlayAction] {
        guard let model = environment.mainCommands.recordings, let title = model.selectedTitle else { return [] }
        let panel = RecordingPlayPanel.make(title: title, state: model.viewingState(of: title), canPlay: model.canPlay,
                                            isStarting: environment.playback.state.isStarting, isRefreshing: model.isRefreshing,
                                            isOffline: model.isOffline)
        guard case .actions(let actions, let fromStart) = panel else { return [] }
        return actions + (fromStart.map { [$0] } ?? [])
    }

    private func play(_ action: RecordingPlayAction) {
        guard let model = environment.mainCommands.recordings, let title = model.selectedTitle,
              model.canPlay, !environment.playback.state.isStarting else { return }
        environment.playFromList(title, action)
        openWindow(id: ViewerWindowID.main)
    }
}

/// 視聴の操作（視聴ウインドウが前にあるときだけ）
private struct ControlMenuItems: View {
    let environment: AppEnvironment
    @FocusedValue(\.viewerIsKey) private var viewerIsKey

    var body: some View {
        let playback = environment.playback
        let viewer = viewerIsKey == true
        // メディアは OS の標準の再生画面が操作を受け持つので、録画・ライブのときだけ
        let playing = environment.isPlayingBroadcast
        let live = playback.kind == .live
        let recording = playing && !live

        Button(playback.state == .paused ? "再生" : "一時停止") {
            playback.state == .paused ? playback.resume() : playback.pause()
        }
        .keyboardShortcut(.space, modifiers: [])
        .disabled(!viewer || !playing)

        Button("10 秒戻る") { playback.skip(by: -SeekPolicy.skipSeconds) }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(!viewer || !recording || !playback.canSeek)
        Button("10 秒進む") { playback.skip(by: SeekPolicy.skipSeconds) }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(!viewer || !recording || !playback.canSeek)

        Button("画質を切り替える") { environment.cycleQuality() }
            .keyboardShortcut("q", modifiers: [])
            .disabled(!viewer || environment.qualityChoices.count < 2 || playback.state.isStarting)
        Button(recording && playback.playbackRate != PlaybackRatePolicy.normal
               ? "再生速度を切り替える（いま \(PlaybackRatePolicy.label(playback.playbackRate))）" : "再生速度を切り替える") {
            playback.cycleRate()
        }
        .keyboardShortcut("s", modifiers: [])
        .disabled(!viewer || !recording || !playback.canChangeRate)

        Divider()
        // ライブの局。↑ で次（並びの後ろ）、↓ で前（テレビのリモコンのチャンネルの ▲ ▼ と同じ向き。2026-11-22 に逆から直した）
        Button("次の局") { environment.stepLive(1) }
            .keyboardShortcut(.upArrow, modifiers: [])
            .disabled(!viewer || !live)
        Button("前の局") { environment.stepLive(-1) }
            .keyboardShortcut(.downArrow, modifiers: [])
            .disabled(!viewer || !live)
        Menu("局を選ぶ") {
            ForEach(LiveRemoteKeys.keys, id: \.number) { key in
                Button(stationTitle(key.number)) { environment.selectLive(remoteKey: key.number) }
                    .keyboardShortcut(KeyEquivalent(key.character), modifiers: [])
                    .disabled(!viewer || !live || !hasStation(key.number))
            }
        }
        .disabled(!viewer || !live)

        Divider()
        let audio = playback.engine.audioStatus
        Button("音声を切り替える") { playback.cycleAudio() }
            .keyboardShortcut("a", modifiers: [])
            .disabled(!viewer || audio.tracks.count < 2 || playback.state.isStarting)
        Menu("二重音声") {
            ForEach(DualMonoChannel.allCases, id: \.self) { channel in
                Toggle(DualMonoLabel.text(channel), isOn: Binding(get: { playback.dualMonoChannel == channel },
                                                                  set: { _ in playback.selectDualMono(channel) }))
            }
        }
        .disabled(!viewer || audio.layout != .dualMono)
        Toggle("字幕", isOn: Binding(get: { environment.captions.isEnabled }, set: { environment.captions.isEnabled = $0 }))
            .keyboardShortcut("c", modifiers: [])
            .disabled(!viewer)

        Divider()
        Toggle("ミュート", isOn: Binding(get: { playback.isMuted }, set: { playback.isMuted = $0 }))
            .keyboardShortcut("m", modifiers: [])
            .disabled(!viewer)
        Button("音量を上げる") { playback.volume = min(1, playback.volume + ViewerVolumeStep.increment) }
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(!viewer)
        Button("音量を下げる") { playback.volume = max(0, playback.volume - ViewerVolumeStep.increment) }
            .keyboardShortcut(.downArrow, modifiers: .command)
            .disabled(!viewer)
    }

    /// リモコンキーの項目の名前（「1　局名」。局が無ければキーだけ）
    private func stationTitle(_ number: Int) -> String {
        guard let live = environment.live,
              let station = LiveLineup.station(remoteKey: number, in: live.stations(showsSubchannels: AppEnvironment.showsSubchannels))
        else { return "\(number)" }
        return "\(number)　\(station.channel.serviceName)"
    }

    private func hasStation(_ number: Int) -> Bool {
        guard let live = environment.live else { return false }
        return LiveLineup.station(remoteKey: number, in: live.stations(showsSubchannels: AppEnvironment.showsSubchannels)) != nil
    }
}

// MARK: - 表示

private struct ViewMenuItems: View {
    let environment: AppEnvironment
    @Environment(\.openWindow) private var openWindow
    @AppStorage(MainWindowSettingsKey.section) private var selection: MainSection = .info
    @AppStorage(MainWindowSettingsKey.textSize) private var textSize = MainTextSize.initial.rawValue
    @FocusedValue(\.viewerIsKey) private var viewerIsKey

    var body: some View {
        let registered = environment.services != nil
        // 中央の切り替えと同じ
        ForEach(Array(MainSection.allCases.enumerated()), id: \.element) { index, section in
            Button(section.title) {
                openWindow(id: MainWindowID.main)
                selection = section
            }
            .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            .disabled(!registered)
        }
        Divider()
        MainCommandButton(environment: environment, title: "番組表の「現在」へ", request: .guideNow, section: .guide)
        Divider()
        // 録画一覧の並べ方（ツールバーの帯の操作をキーボードからも）
        if let recordings = environment.mainCommands.recordings {
            @Bindable var model = recordings
            Picker("録画の並べ替え", selection: $model.sortOrder) {
                ForEach(RecordingsModel.SortOrder.allCases, id: \.self) { Text(RecordingSortLabel.text($0)).tag($0) }
            }
            Picker("録画の視聴の状態", selection: $model.viewingFilter) {
                ForEach(RecordingsModel.ViewingFilter.allCases, id: \.self) { Text(RecordingViewingFilterLabel.text($0)).tag($0) }
            }
            Toggle("録画を番組名でまとめる", isOn: $model.groupsByName)
        }
        Divider()
        // 文字の大きさ（標準と大きいの 2 つ）
        Button("文字を大きくする") { textSize = MainTextSize.large.rawValue }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(!registered || textSize == MainTextSize.large.rawValue)
        Button("文字を標準にする") { textSize = MainTextSize.standard.rawValue }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(!registered || textSize == MainTextSize.standard.rawValue)
        Divider()
        // 全画面（F。視聴ウインドウが前にあるときだけ）。macOS が自動で足す「フルスクリーンにする」は外し
        // （AppDelegate の FullScreenMenuDefaults）、代わりにこの項目を置く
        let window = environment.viewerWindow
        Button(window.isFullScreen ? "フルスクリーンを解除" : "フルスクリーンにする") { window.toggleFullScreen() }
            .keyboardShortcut(KeyEquivalent(Character(ViewerKeys.fullScreen)), modifiers: [])
            .disabled(viewerIsKey != true)
    }
}

// MARK: - ウインドウ

private struct WindowMenuItems: View {
    let environment: AppEnvironment
    let windowList: WindowListModel
    @FocusedValue(\.viewerIsKey) private var viewerIsKey

    var body: some View {
        let window = environment.viewerWindow
        Button("しまう") { windowList.miniaturizeKeyWindow() }
            .keyboardShortcut("m", modifiers: .command)
        Divider()
        Button("標準の大きさに戻す") { window.resetSize() }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(viewerIsKey != true || !window.canResetSize)
        Toggle("常に最前面", isOn: Binding(get: { window.isAlwaysOnTop }, set: { _ in window.toggleAlwaysOnTop() }))
            .keyboardShortcut("t", modifiers: [])
            .disabled(viewerIsKey != true || window.isFullScreen)
        // 窓の一覧（前にある窓に印。押すと前に出す）
        if !windowList.entries.isEmpty {
            Divider()
            ForEach(windowList.entries) { entry in
                Toggle(entry.title, isOn: Binding(get: { entry.isKey }, set: { _ in windowList.bringToFront(entry) }))
            }
        }
    }
}

/// 自前のウインドウのメニューの言葉
enum WindowMenuWording {
    static let title = "ウインドウ"
    /// 視聴ウインドウの名前（場面の名前と同じ）
    static let viewer = "再生"
}

/// 主ウインドウの場面の ID
enum MainWindowID {
    static let main = "main"
}
