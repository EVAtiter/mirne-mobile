import SwiftUI

/// 録画一覧。選んだ録画の情報と再生・削除のボタンは、一覧の右寄りに選んだ行の高さで重ねるカードに出す（`SelectionCardOverlay`）。
/// 行のダブルクリック・Return（iPad はダブルタップ）でカードの最初の再生のボタンと同じ再生
struct RecordingsView: View {
    @State var model: RecordingsModel
    /// 視聴の画面を開く（OS ごとに違うので、作る側が渡す）。無ければ再生のボタンを出さず、行のダブルクリックでも再生しない
    let openViewer: (() -> Void)?
    @Environment(AppEnvironment.self) private var environment
    /// nasne に届くか（つながっていない間は録画を止めるボタンを押せなくする）
    @Environment(\.nasneLink) private var link
    /// 行の背景の濃さをライトとダークで変える
    @Environment(\.colorScheme) private var colorScheme
    /// 開いているまとめ（まとめの名前）
    @State private var expandedGroups: Set<String> = []
    /// 最後にまとめを開け閉めしたとき（ダブルクリックの 2 回目を数えないため）
    @State private var lastGroupToggle: (id: String, at: Date)?
    /// 消す前の確かめを出している録画
    @State private var pendingDeletion: RecordedTitle?
    /// 録画を止める前の確かめを出している録画（録画中の録画）
    @State private var pendingStop: RecordedTitle?
    /// 見えている行の枠（カードを選んだ行の高さに置くため）
    @State private var rowFrames = ListRowFrames<RecordedTitle.ID>()
    /// 狭い幅の形（カードはシート）
    @Environment(\.usesCompactLayout) private var compact
    /// カードのシートを閉じ終えてからすること（再生の画面は、シートを出している間は出せない）
    @State private var afterCardSheet: (() -> Void)?

    var body: some View {
        // 消す前の確かめ。カードのシートを出しているときは、シートの側で出す（下の画面からはシートの上に出せない）
        stopAlert(deletionAlert(screen, isPresented: pendingDeletion != nil && !showsCardSheet),
                  isPresented: pendingStop != nil && !showsCardSheet)
    }

    private var screen: some View {
        // 上の帯（番組表と同じ位置）に検索・絞り込み・並べ替えと件数。帯の下の横線で、左右の仕切りの縦線を止める
        // （仕切りの縦線がツールバーまで突き抜けていた。2026-11-20）
        VStack(spacing: 0) {
            ScreenActionBar(status: listStatus) {
                RecordingsFilterBar(model: model)
            }
            // 一覧は窓の幅いっぱい。選んだ録画の情報は一覧に重ねるカードに出す（2026-11-22。前は右に区切った情報の欄）
            list
                .overlay {
                    if !compact { SelectionCardOverlay(id: model.selectedID, rows: rowFrames) { _ in card } }
                }
        }
        .navigationTitle(MainSection.recordings.title)
        // 狭い幅では、選んだ録画のカードを下からのシートで出す
        .selectionCardSheet(isPresented: showsCardSheet, close: { model.selectedID = nil }, onDismiss: runAfterCardSheet) {
            stopAlert(deletionAlert(card, isPresented: pendingDeletion != nil), isPresented: pendingStop != nil)
        }
        // 検索・視聴の状態・まとめる・並べ替えは上の帯（ツールバーから一覧の上へ、のちに画面の上の帯へ移した）
        .task { if model.titles == .idle { await model.reload() } }
        // メニュー：録画を削除…（⌘⌫。選んだ録画で確かめを出す）・再生（⌘O など。カードの再生のボタンと同じ処理）
        .onChange(of: environment.mainCommands.pending, initial: true) {
            let center = environment.mainCommands
            if center.consume(.deleteRecording), let title = model.selectedTitle, model.deletionBlocker(title) == nil {
                pendingDeletion = title
            }
            if let action = center.consumePlayRecording(), let title = model.selectedTitle { play(title, action) }
        }
    }

    /// カードをシートで出すか（狭い幅で、録画を選んでいるとき）
    private var showsCardSheet: Bool { compact && model.selectedTitle != nil }

    /// カードのシートを閉じ終えたら、預けていた操作をする
    private func runAfterCardSheet() {
        let action = afterCardSheet
        afterCardSheet = nil
        action?()
    }

    /// 消す前の確かめ（文は予約の削除〔2026-11-19 に〕に揃えた）。閉じたときの Binding の set では何もしない
    private func deletionAlert<Content: View>(_ content: Content, isPresented: Bool) -> some View {
        content.alert("この録画を削除しますか？", isPresented: Binding(get: { isPresented }, set: { _ in })) {
            Button("削除", role: .destructive) {
                guard let title = pendingDeletion else { return }
                pendingDeletion = nil
                environment.stopIfPlaying(titleID: title.id)
                // 消せなかったときは知らせの帯に出す（前はアラート）
                Task {
                    if let error = await model.delete(title) {
                        environment.notices.post(.error(id: "recordings.deletion", error, prefix: "録画の削除"))
                    }
                }
            }
            Button("キャンセル", role: .cancel) { pendingDeletion = nil }
        } message: {
            if let title = pendingDeletion {
                Text((title.displayStart.map { NasneDateText.dateTime($0) + "　" } ?? "")
                     + ProgramTitleText.display(title.title) + "\nnasne から録画が消えます。取り消せません。")
            }
        }
    }

    /// 録画を止める前の確かめ（予約の画面と同じ文）。閉じたときの Binding の set では何もしない
    private func stopAlert<Content: View>(_ content: Content, isPresented: Bool) -> some View {
        content.alert(RecordingStop.confirmTitle, isPresented: Binding(get: { isPresented }, set: { _ in })) {
            Button(RecordingStop.confirmButton, role: .destructive) {
                guard let title = pendingStop else { return }
                pendingStop = nil
                Task { await environment.stopRecording(.recording(title)) }
            }
            Button("キャンセル", role: .cancel) { pendingStop = nil }
        } message: {
            if let title = pendingStop {
                Text(RecordingStop.confirmBody(time: title.displayStart.map(NasneDateText.dateTime) ?? "",
                                               title: title.title))
            }
        }
    }

    /// 録画を止められるか（録画中の録画で、止める頼みがあるとき）
    private func canStop(_ title: RecordedTitle) -> Bool {
        title.isRecording && environment.recordingStopper != nil
    }

    @ViewBuilder
    private var list: some View {
        switch model.titles {
        case .idle, .loading, .failed:
            // 読み込み中・読み込めなかったことは知らせの帯に出す
            Color.clear
        case .loaded(let all):
            let visible = model.visibleTitles
            List(selection: $model.selectedID) {
                if model.groupsByName {
                    ForEach(model.visibleGroups) { group in
                        if group.titles.count == 1, let title = group.titles.first {
                            titleRow(title)
                        } else {
                            // まとめの行は自前の行にし、開いているときは中の録画の行をすぐ下に並べる（2026-11-22。前は DisclosureGroup で、
                            // macOS は開閉の印が左・ダブルクリックで開閉、iPad は印が右・1 回のタップで開閉と分かれていた。iPad の形にそろえた）。
                            // 1 回のクリック（タップ）で開け閉めし、開閉の印は行の左端（録画の行の局のロゴの場所）。選べない行なので一覧の primaryAction には来ない
                            GroupRow(group: group, isExpanded: expandedGroups.contains(group.id),
                                     playbackMark: playbackStatus?.mark(forGroupWith: group.titles.map(\.id),
                                                                        isExpanded: expandedGroups.contains(group.id)))
                                .contentShape(Rectangle())
                                .onTapGesture { toggleGroup(group.id) }
                                .listRowBackground(RecordingRowTint.groupBackground(scheme: colorScheme))
                            if expandedGroups.contains(group.id) {
                                // まとめの中は元の番組名で出し、一段下げる（誤ってまとめたときに分かるように）
                                ForEach(group.titles) { title in titleRow(title, indented: true) }
                            }
                        }
                    }
                } else {
                    ForEach(visible) { title in titleRow(title) }
                }
            }
            .compactListTopMargin()
            // 一覧を送り始めたら検索のキーボードを閉じる（iPhone のキーボードには閉じるボタンが無い。Mac には効かない。2026-11-24）
            .scrollDismissesKeyboard(.immediately)
            // 行のダブルクリック・Return（iPad は行のダブルタップ）で、カードの最初の再生のボタンと同じ再生。まとめの行は 1 回のクリック（タップ）で開閉する（上）。
            // 右クリックのメニューは「保護」（保護した録画は「解除」）と「削除…」（1 件ずつ。押せないときは理由を添える）。
            // 長押しのメニュー（iPad）も同じ。視聴の画面を開けないときは、行のダブルクリックで再生しない
            .contextMenu(forSelectionType: RecordedTitle.ID.self, menu: { ids in
                if ids.count == 1, let id = ids.first, let title = all.first(where: { $0.id == id }) {
                    let protectionBlocker = model.protectionBlocker(title)
                    Button { toggleProtection(title) } label: { RecordingProtectionLabel(isProtected: title.isProtected) }
                        .disabled(protectionBlocker != nil)
                    if let protectionBlocker { Text(protectionBlocker.text) }
                    Divider()
                    // 録画中の録画は、削除の代わりに録画を止める
                    if canStop(title) {
                        Button(RecordingStop.actionTitle, role: .destructive) { pendingStop = title }
                            .disabled(link != .online)
                    }
                    let blocker = model.deletionBlocker(title)
                    Button("削除…", role: .destructive) { pendingDeletion = title }
                        .disabled(blocker != nil)
                    if let blocker { Text(blocker.text) }
                }
            }, primaryAction: ListRowInteraction.usesPrimaryAction ? primaryAction(all) : nil)
            .overlay {
                if visible.isEmpty {
                    ContentUnavailableView(all.isEmpty ? "録画はありません" : "当てはまる録画はありません",
                                           systemImage: "film.stack")
                }
            }
            // カードの外を押したら閉じる（行を押したときは、カードがその行へ移る）。esc でも閉じる（どちらも選択を外す）
            // 狭い幅ではカードはシートなので見張らない（シートの中を押しても閉じてしまう）
            .closesSelectionCardOnOutsideTap(rows: rowFrames, isOpen: model.selectedID != nil && !compact) { model.selectedID = nil }
            .onKeyPress(.escape) {
                guard model.selectedID != nil else { return .ignored }
                model.selectedID = nil
                return .handled
            }
        }
    }

    /// 行のダブルクリック・Return の再生（カードの最初の再生のボタンと同じ）。視聴の画面を開けなければ無い
    private func primaryAction(_ all: [RecordedTitle]) -> ((Set<RecordedTitle.ID>) -> Void)? {
        guard openViewer != nil else { return nil }
        return { ids in
            guard let id = ids.first, let title = all.first(where: { $0.id == id }) else { return }
            if let action = panel(for: title).primary { play(title, action) }
        }
    }

    /// 選んだ録画の再生のボタンか、押せない理由（行のダブルクリック・Return の再生にも使う）
    private func panel(for title: RecordedTitle?) -> RecordingPlayPanel {
        model.playPanel(for: title, isStarting: environment.playback.state.isStarting)
    }

    /// カードに出す再生のボタンと、押せないときの理由。押せないとき（一覧の取り直しの途中・再生を始めている途中など）も
    /// ボタンは隠さず、灰色にして理由を説明に出す（2026-11-22。前は隠していて、カードに何も出ず不具合のように見えた）。
    /// 再生できる画質が無い録画と、視聴の画面を開けないときはボタンを出さない
    private func cardButtons(for title: RecordedTitle) -> (panel: RecordingPlayPanel?, disabledReason: String?) {
        guard openViewer != nil else { return (nil, nil) }
        let actual = panel(for: title)
        guard case .blocked(let reason) = actual else { return (actual, nil) }
        // 押せるときに出るはずのボタン（並びと名前を同じにするため、押せる条件にして作る）
        let preview = RecordingPlayPanel.make(title: title, state: model.viewingState(of: title), canPlay: true, isStarting: false)
        guard case .actions = preview else { return (nil, nil) }
        return (preview, reason)
    }

    /// 再生して視聴ウィンドウを開く（前の録画の位置は AppEnvironment が記録する）。
    /// 視聴ウィンドウで再生している録画なら、別の画質のボタンは画質の切り替え・同じ画質は窓を前に出すだけ
    private func play(_ title: RecordedTitle, _ action: RecordingPlayAction) {
        guard let openViewer, model.canPlay, !environment.playback.state.isStarting else { return }
        // カードのシートから押したときは、シートを閉じ終えてから再生の画面を出す
        if showsCardSheet {
            afterCardSheet = { [environment] in
                environment.playFromList(title, action)
                openViewer()
            }
            model.selectedID = nil
            return
        }
        environment.playFromList(title, action)
        openViewer()
        // 一覧に重ねたカードも閉じる（行のダブルクリック・Return・カードの再生のボタンのどれでも。2026-11-24）
        model.selectedID = nil
    }

    /// 録画の保護を切り替える（確かめは出さない。元に戻せるため）。切り替えられなかったときは知らせの帯に出す
    private func toggleProtection(_ title: RecordedTitle) {
        Task {
            if let error = await model.setProtection(title, protect: !title.isProtected) {
                environment.notices.post(.error(id: "recordings.protection", error, prefix: "録画の保護"))
            }
        }
    }

    /// 一覧の状態：件数だけ。上の帯の右に出す。
    /// 前は一覧の下の欄に上限・まとめの行数も出していた（2026-11-21 で件数と取得日時だけにし、2026-11-24 に取得日時も外した。
    /// 一覧は世代の見回りで自分で読み直すので、いつ取ったかを見せる意味が薄い）。
    /// 絞り込んでいるときは「出している件数 / 全部の件数」
    private var listStatus: String? {
        guard case .loaded(let all) = model.titles else { return nil }
        let visible = model.visibleTitles.count
        return visible == all.count ? "\(all.count) 件" : "\(visible) / \(all.count) 件"
    }

    /// まとめの行を開く・閉じる（1 回のクリック・タップ）。ダブルクリック（ダブルタップ）の 2 回目は数えない
    /// （数えると開いてすぐ閉じ、元に戻って見えた）
    private func toggleGroup(_ id: String) {
        let now = Date()
        if let last = lastGroupToggle, last.id == id, now.timeIntervalSince(last.at) < GroupToggleTiming.repeatGuard { return }
        lastGroupToggle = (id, now)
        withAnimation {
            if expandedGroups.contains(id) { expandedGroups.remove(id) } else { expandedGroups.insert(id) }
        }
    }

    /// いま再生している録画と印（録画を再生していなければ nil）
    private var playbackStatus: RecordingPlaybackStatus? {
        guard case .recording(let titleID) = environment.nowPlaying,
              let mark = RecordingPlaybackMark(environment.playback.state) else { return nil }
        return RecordingPlaybackStatus(titleID: titleID, mark: mark)
    }

    /// 一覧の 1 行（行の枠をカードに知らせる。iPad はダブルタップで再生）
    private func titleRow(_ title: RecordedTitle, indented: Bool = false) -> some View {
        // tag は一番外に付ける（内側に付けると一覧の選択が録画に結び付かず、選んでもカードが出なかった）
        TitleRow(title: title, state: model.viewingState(of: title), isDeleting: model.deletingID == title.id,
                 isChangingProtection: model.protectingID == title.id,
                 playbackMark: playbackStatus?.mark(forTitle: title.id),
                 playbackProgress: { [playback = environment.playback] in
                     RecordingPlaybackProgress.values(position: playback.displaySeconds, duration: playback.durationSeconds)
                 })
            .padding(.leading, indented ? GroupToggleTiming.childIndent : 0)
            .reportsRowFrame(title.id, into: rowFrames)
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                if let action = panel(for: title).primary { play(title, action) }
            }, including: ListRowInteraction.playsOnRowDoubleTap ? .all : .subviews)
            .tag(title.id)
            // 行の背景も一番外に付ける（tag と同じく、内側に付けると一覧の行に効かない）。
            // 選んだ行は塗らない（塗ると iPad で選んだ印の灰色が消えた）
            .listRowBackground(model.selectedID == title.id ? nil
                               : RecordingRowTint.background(for: model.viewingState(of: title), scheme: colorScheme))
    }

    /// 選んだ録画のカード
    @ViewBuilder
    private var card: some View {
        if let title = model.selectedTitle {
            let buttons = cardButtons(for: title)
            TitleCard(title: title, state: model.viewingState(of: title),
                      panel: buttons.panel, playDisabledReason: buttons.disabledReason,
                      resume: model.viewingState(of: title).resumeSeconds,
                      play: { play(title, $0) },
                      protectionBlocker: model.protectionBlocker(title),
                      isChangingProtection: model.protectingID == title.id,
                      toggleProtection: { toggleProtection(title) },
                      deletionBlocker: model.deletionBlocker(title),
                      delete: { pendingDeletion = title },
                      stopRecording: canStop(title) ? { pendingStop = title } : nil,
                      close: { model.selectedID = nil })
        }
    }
}

/// まとめの行の開け閉め（体感の値）
enum GroupToggleTiming {
    /// これより短い間の 2 回目のクリック（タップ）は数えない（ダブルクリックでも 1 回だけ開け閉めする）
    static let repeatGuard: TimeInterval = 0.5
    /// 開いたまとめの中の録画の行を下げる幅
    static let childIndent: CGFloat = 16
}

/// 録画の画面の設定の鍵（UserDefaults）
enum RecordingsSettingsKey {
    /// カードの「情報」の区画を開いているか（未設定なら開く。鍵の名前は情報の欄だったときのまま）
    static let detailInfoExpanded = "recordingDetailInfoExpanded"
    /// カードの「詳細」（長い説明）を開いているか（未設定なら開く。鍵の名前は情報の欄だったときのまま）
    static let detailLongExpanded = "recordingDetailLongExpanded"
}
