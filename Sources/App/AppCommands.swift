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

/// 主ウインドウへ頼む項目（主ウインドウを前に出してから、iPad と共通の `MainCommandMenuButton` で頼む）
private struct MainCommandButton: View {
    let environment: AppEnvironment
    let title: String
    let request: MainRequest
    /// 切り替える画面（nil なら切り替えない）
    let section: MainSection?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MainCommandMenuButton(environment: environment, title: title, request: request, section: section,
                              reveal: { openWindow(id: MainWindowID.main) })
    }
}

// MARK: - ファイル

private struct FileMenuItems: View {
    let environment: AppEnvironment
    @AppStorage(MainWindowSettingsKey.section) private var selection: MainSection = MainWindowSettingsKey.defaultSection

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
                .disabled(!canDeleteSchedule)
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

    /// 予約を削除できるか（予約のシートの削除のボタンと同じ決まり）
    private var canDeleteSchedule: Bool {
        guard let schedule = environment.mainCommands.schedules?.selectedSchedule else { return false }
        return ScheduleDeletion.isAllowed(timing: ScheduleTiming(schedule, now: Date()),
                                          edit: environment.mainCommands.scheduleEdit?.phase, isOnline: environment.isNasneOnline)
    }
}

// MARK: - コントロール

/// 見始める項目（コントロールの頭。主ウインドウから使うので、視聴ウインドウが前になくても押せる）
private struct PlaybackStartMenuItems: View {
    let environment: AppEnvironment
    @Environment(\.openWindow) private var openWindow
    @AppStorage(MainWindowSettingsKey.section) private var selection: MainSection = MainWindowSettingsKey.defaultSection

    var body: some View {
        Button("ライブで見る") {
            openWindow(id: ViewerWindowID.main)
            Task { await environment.startLive() }
        }
        .keyboardShortcut("l", modifiers: .command)
        .disabled(!environment.canWatchLive)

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

    /// 選んだ録画の再生のボタン（一覧の下の欄と同じ。押せなければ空）。録画の画面を開いているときだけ
    /// （頼みを受けるのが録画の画面なので。録画を削除…と同じ）
    private var playActions: [RecordingPlayAction] {
        guard selection == .recordings, let model = environment.mainCommands.recordings, let title = model.selectedTitle,
              case .actions(let actions, let fromStart) = model.playPanel(for: title, isStarting: environment.playback.state.isStarting)
        else { return [] }
        return actions + (fromStart.map { [$0] } ?? [])
    }

    /// 録画の画面へ頼む（再生・窓を開く・カードを閉じるは、カードの再生のボタンと同じ処理が受け持つ）
    private func play(_ action: RecordingPlayAction) {
        environment.mainCommands.request(.playRecording(action))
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
        // `kind` は止めた後も前の値のまま残るので、再生している間だけ見る（ライブの後にメディアを出したときなど）
        let live = playing && playback.kind == .live
        let recording = playing && !live
        // 字幕・ミュート・音量は録画・ライブの再生系のもので、メディアには効かない（見えない所で設定だけが変わる）
        let media = environment.mediaPlayback != nil

        Button(playback.state == .paused ? "再生" : "一時停止") { environment.togglePause() }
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
            .disabled(!viewer || !environment.canChangeQuality)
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
                    .disabled(!viewer || !live || environment.liveStation(remoteKey: key.number) == nil)
            }
        }
        .disabled(!viewer || !live)

        Divider()
        Button("音声を切り替える") { playback.cycleAudio() }
            .keyboardShortcut("a", modifiers: [])
            .disabled(!viewer || !playback.canChangeAudio)
        Menu("二重音声") {
            ForEach(DualMonoChannel.allCases, id: \.self) { channel in
                Toggle(DualMonoLabel.text(channel), isOn: Binding(get: { playback.dualMonoChannel == channel },
                                                                  set: { _ in playback.selectDualMono(channel) }))
            }
        }
        .disabled(!viewer || !playback.canChangeDualMono)
        Toggle("字幕", isOn: Binding(get: { environment.captions.isEnabled }, set: { environment.captions.isEnabled = $0 }))
            .keyboardShortcut("c", modifiers: [])
            .disabled(!viewer || media)

        Divider()
        Toggle("ミュート", isOn: Binding(get: { playback.isMuted }, set: { playback.isMuted = $0 }))
            .keyboardShortcut("m", modifiers: [])
            .disabled(!viewer || media)
        Button("音量を上げる") { environment.stepVolume(up: true) }
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(!viewer || media)
        Button("音量を下げる") { environment.stepVolume(up: false) }
            .keyboardShortcut(.downArrow, modifiers: .command)
            .disabled(!viewer || media)
    }

    /// リモコンキーの項目の名前（「1　局名」。替わる先の局が無ければ〔BS・CS を見ているときも〕キーだけ）
    private func stationTitle(_ number: Int) -> String {
        guard let station = environment.liveStation(remoteKey: number) else { return "\(number)" }
        return "\(number)　\(station.channel.serviceName)"
    }
}

// MARK: - 表示

private struct ViewMenuItems: View {
    let environment: AppEnvironment
    @Environment(\.openWindow) private var openWindow
    @AppStorage(MainWindowSettingsKey.textSize) private var textSize = MainTextSize.initial.rawValue
    @FocusedValue(\.viewerIsKey) private var viewerIsKey

    var body: some View {
        let registered = environment.services != nil
        // 中央の切り替えと同じ（iPad のメニューと共通）
        MainSectionMenuItems(environment: environment, reveal: { openWindow(id: MainWindowID.main) })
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
