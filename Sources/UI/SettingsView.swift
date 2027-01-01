import SwiftUI

/// 設定のシート（主ウィンドウの中で開く。iPad と同じ形にするため）
struct SettingsSheet: View {
    let services: NasneServices
    let credentials: CredentialsModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // 閉じる：iPad は左上の ×（題は同じ段の真ん中）、macOS は下の「閉じる」（題は上に置く）
            if SheetCloseLayout.closesAtTop {
                SheetTopCloseBar(title: SettingsSheetLayout.title, close: close)
            } else {
                Text(SettingsSheetLayout.title)
                    .scaledFont(.headline)
                    .padding(.top, SettingsSheetLayout.barPadding)
            }
            SettingsView(services: services, credentials: credentials)
            if !SheetCloseLayout.closesAtTop { SheetBottomCloseBar(close: close) }
        }
        // Mac のシートの窓の大きさ（iOS はシートの大きさを OS が決める）
        .sheetResizableSize(minimum: SettingsSheetLayout.minimumSize, ideal: SettingsSheetLayout.idealSize)
    }
}

/// シートの下に置く「閉じる」（macOS。区切りの線と右下のボタン）。Esc でも閉じる。
/// 設定・nasne の追加・許諾文のシートで共通（`SheetCloseLayout.closesAtTop` が偽のとき）
struct SheetBottomCloseBar: View {
    let close: () -> Void

    var body: some View {
        Divider()
        HStack {
            Spacer()
            Button("閉じる", action: close)
                .keyboardShortcut(.cancelAction)
        }
        .padding(SettingsSheetLayout.barPadding)
    }
}

/// 左上の × の大きさ・余白（両 OS で同じ。体感の値。画面で見て決める）
enum SheetTopCloseBarLayout {
    static let buttonSize: CGFloat = 28
    static let horizontalPadding: CGFloat = 16
    static let topPadding: CGFloat = 16
}

/// シートの上に置く「閉じる」（左上の ×。iPad の閉じる操作は左上の × に揃える）。Esc でも閉じる
struct SheetTopCloseBar: View {
    /// 段の真ん中に出す題（無ければ出さない）
    var title: String?
    let close: () -> Void

    var body: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: SheetTopCloseBarLayout.buttonSize, height: SheetTopCloseBarLayout.buttonSize)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("閉じる")
            Spacer()
        }
        .overlay {
            if let title {
                Text(title).scaledFont(.headline).accessibilityAddTraits(.isHeader)
            }
        }
        .padding(.horizontal, SheetTopCloseBarLayout.horizontalPadding)
        .padding(.top, SheetTopCloseBarLayout.topPadding)
    }
}

/// 設定のシートの大きさ（Mac のシートの窓）
enum SettingsSheetLayout {
    /// シートの題
    static let title = "設定"
    static let minimumSize = CGSize(width: 480, height: 400)
    static let idealSize = CGSize(width: 560, height: 600)
    static let barPadding: CGFloat = 12
}

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    let services: NasneServices
    let credentials: CredentialsModel
    @State private var error: ErrorPresentation?
    @State private var confirming = false
    /// nasne を足す（登録の画面をシートで出す）
    @State private var adding = false
    /// 印の付いた nasne の呼び名を変える（入力のシートを出す）
    @State private var renaming = false
    @AppStorage(GuideSettingsKey.showsSubchannels) private var showsSubchannels = GuideSettingsKey.defaultShowsSubchannels
    @AppStorage(ViewerSettingsKey.captionsByDefault) private var captionsByDefault = ViewerSettingsKey.defaultCaptionsByDefault
    /// 止めた位置を nasne へ書き戻すか（既定は書き戻す）
    @AppStorage(ViewingSettingsKey.writesResumePosition) private var writesResumePosition = ViewingSettingsKey.defaultWritesResumePosition
    /// ライブを始めるときの画質（既定は DR）
    @AppStorage(LiveSettingsKey.defaultQuality) private var liveDefaultQuality = LiveQuality.initial.rawValue
    /// 主ウインドウの文字の大きさ
    @AppStorage(MainWindowSettingsKey.textSize) private var textSize = MainTextSize.initial.rawValue

    var body: some View {
        Form {
            Section("表示") {
                Picker("文字の大きさ", selection: Binding(get: { MainTextSize.saved(textSize) }, set: { textSize = $0.rawValue })) {
                    ForEach(MainTextSize.allCases) { size in Text(size.label).tag(size) }
                }
                SettingsNote("\(DeviceWording.mainScreen)の文字の大きさです。", details: ["\(DeviceWording.viewerScreen)と字幕は変わりません。"])
            }
            // 登録した nasne の一覧（印の付いた台を見る。押すと切り替わる）と、足す・外す（外すのは印の付いた台）、
            // 印の付いた台の登録の日時と nasne HOME を 1 つの節にまとめる（2026-11-25 に決めた）。
            // 足す・外すの置き方は OS ごと（`SettingsActionLayout`）
            Section("nasne") {
                NasneRegistrationList(registrations: environment.registrations, current: services.registration.storageKey) { key in
                    Task { await environment.selectNasne(key: key) }
                }
                if SettingsActionLayout.usesRows {
                    Button("nasne を追加…") { adding = true }
                    Button("名前を変える…", action: startRenaming)
                } else {
                    HStack {
                        Spacer()
                        Button("名前を変える…", action: startRenaming)
                        Button("登録を外す…", role: .destructive) { confirming = true }
                        Button("nasne を追加…") { adding = true }
                    }
                }
                SettingsNote("印の付いた nasne を見ます。行を押すと切り替わります。",
                             details: ["番組表・予約・録画・メディア・情報は、印の付いた nasne のものを出します。",
                                       "切り替えると、再生は止まります。",
                                       "「名前を変える…」は、印の付いた nasne をこのアプリで呼ぶ名前を変えます。空にすると本体名に戻ります。",
                                       "nasne HOME で本体名を変えると、次につながったときにこのアプリにも出ます。",
                                       "「登録を外す…」は、印の付いた nasne の登録を外します。"])
                if let date = services.registration.registeredAt {
                    LabeledContent("登録した日時", value: date.formatted(date: .abbreviated, time: .shortened))
                }
                LabeledContent("nasne HOME") {
                    Link("ブラウザで開く", destination: services.nasneHomeURL)
                }
                SettingsNote("印の付いた nasne の設定画面を Web ブラウザで開きます。",
                             details: ["nasne と同じネットワークにいるときに開けます。"])
                if SettingsActionLayout.usesRows {
                    Button("登録を外す…", role: .destructive) { confirming = true }
                }
            }
            Section("番組表") {
                Toggle("サブチャンネルも表示する", isOn: $showsSubchannels)
                SettingsNote("同じ局の 2 つ目以降のテレビのサービスです。",
                             details: ["ふだんは本チャンネルと同じ番組なので、既定では出しません。"])
            }
            Section("再生") {
                Toggle("起動したときに字幕を表示する", isOn: $captionsByDefault)
                SettingsNote("再生中は C キーか操作部のボタンで出し入れできます。",
                             details: ["選んだ状態は、アプリを終えるまで次の録画にも引き継ぎます。"])
                Toggle("続きの位置を nasne に保存する", isOn: $writesResumePosition)
                SettingsNote("録画を止めた位置を nasne に書き込み、ほかの端末や torne と続きを共有します。",
                             details: ["見終わった録画は、nasne の続きの位置を消します。",
                                       "切っても、\(DeviceWording.thisDevice)の中の続きの位置は残ります。",
                                       "録画中の録画は書き込みません。"])
            }
            Section("ライブ") {
                Picker("始めるときの画質", selection: Binding(get: { LiveQuality.saved(liveDefaultQuality) },
                                                        set: { liveDefaultQuality = $0.rawValue })) {
                    ForEach(LiveQuality.allCases, id: \.self) { quality in Text(quality.label).tag(quality) }
                }
                SettingsNote("ライブを始めるときの画質です。",
                             details: ["\(DeviceWording.viewerScreen)で切り替えた画質は、\(DeviceWording.viewerScreenShort)を閉じるまで局を替えても引き継ぎます。"])
            }
            CredentialsSection(model: credentials)
            if let error { Section { ErrorBanner(error: error) } }
            DiagnosticsSection()
            // 名前・版・権利と、使っている部品の許諾文（iOS には Mac の「について」の画面が無いので、どの OS でも最後に）
            AboutSection()
        }
        .formStyle(.grouped)
        .settingsScrollerMargins()
        .navigationTitle("設定")
        // 確かめはアラート（録画・予約の削除と同じ形。確かめの選択肢の形は iPad でボタンの吹き出しになった。2026-11-25）
        .alert("「\(currentName)」の登録を外しますか？", isPresented: $confirming) {
            Button("キャンセル", role: .cancel) {}
            Button("登録を外す", role: .destructive) {
                let key = services.registration.storageKey
                Task {
                    do {
                        try await environment.unregister(key: key)
                    } catch {
                        self.error = ErrorText.present(error)
                    }
                }
            }
        } message: {
            Text("保存した登録と、\(DeviceWording.thisDevice) に保存したこの nasne の番組表・録画一覧を消します。\(DeviceWording.thisDevice) の視聴の記録（見終わった・途中まで見た位置）も消えます。nasne の録画や予約は消えません。")
        }
        // 呼び名の入力（空にすると本体名に戻す。nasne の設定は変えない）。
        // アラートの入力欄にしないのは、Mac で全部を選んで消した直後に Return を押すと、空になったことが届く前に閉じ、
        // 前の呼び名が残ったため（2026-11-27。シートの入力欄は打つたびに中身が届く）
        .sheet(isPresented: $renaming) {
            RenameNasneSheet(name: currentEntry?.customName ?? "", boxName: currentBoxName) { name in
                renaming = false
                do {
                    try environment.renameNasne(key: services.registration.storageKey, to: name)
                } catch {
                    self.error = ErrorText.present(error)
                }
            } close: {
                renaming = false
            }
        }
        .sheet(isPresented: $adding) {
            // 登録が通ったら閉じる（設定のシートは開いたまま、足した台に印が付く）
            AddNasneSheet(model: environment.makeSetupModel { adding = false }) { adding = false }
        }
    }

    /// 選んでいる nasne の呼び名
    private var currentName: String {
        environment.currentNasneName ?? services.registration.friendlyName
    }

    /// 選んでいる nasne の登録（呼び名・本体名を読む）
    private var currentEntry: StoredNasne? {
        environment.registrations.entries.first { $0.key == services.registration.storageKey }
    }

    /// 選んでいる nasne の本体名（呼び名の入力欄の薄い字に出す）
    private var currentBoxName: String? {
        currentEntry.flatMap(NasneDisplayName.boxName(of:))
    }

    /// 「名前を変える…」：今の呼び名（付けていなければ空）を入れた入力のシートを出す
    private func startRenaming() {
        renaming = true
    }
}

/// 登録した nasne の一覧（行を押すと、その台を見る）。選んでいる台に印を付ける
private struct NasneRegistrationList: View {
    let registrations: RegistrationList
    let current: String
    let select: (String) -> Void

    var body: some View {
        let names = NasneDisplayName.names(for: registrations.entries)
        ForEach(registrations.entries, id: \.key) { entry in
            Button { select(entry.key) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: NasneRegistrationListLayout.rowSpacing) {
                        Text(names[entry.key] ?? entry.registration.friendlyName)
                        if let caption = Self.caption(entry) {
                            Text(caption).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if entry.key == current {
                        Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            .accessibilityLabel("選んでいる")
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

extension NasneRegistrationList {
    /// 行の下の小さな字：作り手と、呼び名を付けた台は本体名（「Buffalo・本体名 nasne」）
    static func caption(_ entry: StoredNasne) -> String? {
        var parts: [String] = []
        if let maker = NasneDisplayName.maker(of: entry.device) { parts.append(maker) }
        if entry.customName != nil, let box = NasneDisplayName.boxName(of: entry) { parts.append("本体名 \(box)") }
        return parts.isEmpty ? nil : parts.joined(separator: "・")
    }
}

private enum NasneRegistrationListLayout {
    /// 行の中の名前と作り手の間
    static let rowSpacing: CGFloat = 2
}

/// 呼び名を変えるシート（予約のシートと同じ器。Mac は下の帯に「キャンセル」「変える」、iOS は上の帯）。
/// 入力欄の薄い字は本体名。Return でも「変える」と同じ
private struct RenameNasneSheet: View {
    @State var name: String
    let boxName: String?
    let save: (String) -> Void
    let close: () -> Void

    var body: some View {
        ScheduleSheetFrame(title: "名前を変える",
                           confirm: ScheduleSheetConfirm(title: "変える", disabled: false) { save(name) },
                           cancelTitle: "キャンセル", cancel: close) {
            Section {
                TextField("名前", text: $name, prompt: Text(boxName ?? "nasne"))
                    .onSubmit { save(name) }
            } footer: {
                Text("このアプリで呼ぶ名前です。nasne の本体名は変わりません。空にすると本体名に戻ります。")
                    .scaledFont(.caption).foregroundStyle(.secondary)
            }
        }
        .sheetContentWidth(ScheduleSheetLayout.width)
        .scheduleSheetSizing()
    }
}

/// nasne を足すシート（登録の画面を使い回す。登録が通ると足した台へ切り替わり、このシートを閉じる）
private struct AddNasneSheet: View {
    let model: DeviceSetupModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if SheetCloseLayout.closesAtTop { SheetTopCloseBar(close: close) }
            SetupView(model: model)
            if !SheetCloseLayout.closesAtTop { SheetBottomCloseBar(close: close) }
        }
        .sheetResizableSize(minimum: SettingsSheetLayout.minimumSize, ideal: SettingsSheetLayout.idealSize)
    }
}
