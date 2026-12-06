import os
import SwiftUI
import UniformTypeIdentifiers

/// 設定の資格情報の区画。
///
/// 出すのは「取り込み済みか」・機器 ID・証明書のフィンガープリント（SHA-1）だけ。ペアの値は出さない。
/// 取り込みは、利用者が選んだファイルをアプリが読み、DTCPKit の関門を通ったものだけを Keychain に入れる
struct CredentialsSection: View {
    let model: CredentialsModel
    /// どちらの取り込みか。選ぶ画面を閉じても、結果を受け取るまで残す
    @State private var importer: ImportKind?
    /// 選ぶ画面を出しているか。SwiftUI は選び終えたときに先にこれを false にしてから結果を渡すので、
    /// 種類（`importer`）とは別に持つ（一緒にしていたら、結果を受け取る時点で種類が消えていて何もしなかった。2026-11-19）
    @State private var showsImporter = false
    @State private var confirmingDelete = false
    private let logger = Logger(subsystem: AppLog.subsystem, category: "ui")

    enum ImportKind: Identifiable {
        case files
        case dotEnv
        var id: Self { self }
        /// ログに書く種類の名前
        var logName: String {
            switch self {
            case .files: "2 つのファイル"
            case .dotEnv: "env ファイル"
            }
        }
    }

    var body: some View {
        Section {
            switch model.summary {
            case .idle, .loading:
                HStack { ProgressView().controlSize(.small); Text("読み込んでいます…").foregroundStyle(.secondary) }
            case .failed(let error):
                ErrorBanner(error: error)
            case .loaded(let summary?):
                LabeledContent("状態", value: "取り込み済み")
                LabeledContent("機器 ID", value: summary.deviceIDHex).textSelection(.enabled)
                // 文字の大きさと書体はほかの項目（機器 ID など）と同じにする（前は等幅で、ラベルまで等幅になっていた）
                LabeledContent("証明書のフィンガープリント（SHA-1）", value: summary.certificateSHA1Hex)
                    .textSelection(.enabled)
            case .loaded(nil):
                LabeledContent("状態", value: "まだ取り込んでいません")
                SettingsNote("録画を見るには、資格情報を取り込みます。",
                             details: ["利用者が自分の機器から得た自分の資格情報（証明書と秘密鍵）です。"])
            }
            // 取り込む・削除の段（Mac は右寄せで、削除を左・取り込みを右。iPad・iPhone は今までの並び。`SettingsActionLayout`）
            HStack {
                if SettingsActionLayout.usesRows {
                    importButtons
                    Spacer()
                    deleteButton
                } else {
                    Spacer()
                    deleteButton
                    importButtons
                }
            }
            .disabled(model.isWorking)
            if model.isWorking {
                HStack { ProgressView().controlSize(.small); Text("処理しています…").foregroundStyle(.secondary) }
            }
            if let error = model.error { ErrorBanner(error: error) }
        } header: {
            Text("資格情報（DTCP-IP）")
        } footer: {
            SettingsNote("資格情報は\(DeviceWording.thisDevice) のキーチェーンにだけ保存します。",
                         details: ["iCloud には同期しません。元のファイルは消しません。"])
        }
        .task { if model.summary == .idle { await model.load() } }
        .fileImporter(isPresented: $showsImporter,
                      allowedContentTypes: [.data, .text, .item],
                      allowsMultipleSelection: importer == .files) { result in
            let kind = importer
            importer = nil
            guard let kind else { return }
            switch result {
            case .failure(let error):
                // 選ぶ画面の失敗も黙らずに出す（パスは書かない。分類とコードだけ）
                logger.error("資格情報のファイルを選べなかった: \(kind.logName, privacy: .public)・\(CredentialFileReader.summary(error), privacy: .public)")
                model.reportFileFailure(.selection)
            case .success(let urls):
                Task { await importSelected(urls, kind: kind) }
            }
        }
        // 確かめはアラート（nasne の登録を外す・録画と予約の削除と同じ形。確かめの選択肢の形は iPad でボタンの吹き出しになる。2026-11-25）
        .alert("資格情報を削除しますか？", isPresented: $confirmingDelete) {
            Button("キャンセル", role: .cancel) {}
            Button("削除", role: .destructive) { Task { await model.delete() } }
        } message: {
            Text("キーチェーンから消します。録画を見るには、もう一度取り込む必要があります。")
        }
    }

    /// 取り込みのボタン（2 つのファイル・credentials.env）
    @ViewBuilder private var importButtons: some View {
        Button(model.summary.value.flatMap { $0 } == nil ? "ファイルから取り込む…" : "取り込み直す…") {
            importer = .files
            showsImporter = true
        }
        .help("証明書と秘密鍵の 2 つのファイルを一緒に選びます（バイナリ・16 進・base64）")
        Button("credentials.env から取り込む…") {
            importer = .dotEnv
            showsImporter = true
        }
    }

    /// 削除のボタン（取り込み済みのときだけ）
    @ViewBuilder private var deleteButton: some View {
        if model.summary.value.flatMap({ $0 }) != nil {
            Button("削除…", role: .destructive) { confirmingDelete = true }
        }
    }

    /// 選んだファイルを読んで取り込む（パスと中身は画面にもログにも出さない）。
    /// 1 つでも読めなければ取り込みへ渡さず、読めなかったことを出す（今の資格情報はそのまま）
    private func importSelected(_ urls: [URL], kind: ImportKind) async {
        let outcomes = await CredentialFileReader.read(urls)
        let contents = outcomes.compactMap(\.data)
        let failures = outcomes.compactMap { outcome -> String? in
            guard case .failed(let stage, let reason) = outcome else { return nil }
            return "\(stage.rawValue)（\(reason)）"
        }
        // パスと中身は書かない（種類と数、読めなかった段と誤りの分類・コードだけ）
        logger.info("資格情報のファイルを選んだ: \(kind.logName, privacy: .public)・選んだ \(urls.count, privacy: .public)・読めた \(contents.count, privacy: .public)\(failures.isEmpty ? "" : "・読めなかった段 " + failures.joined(separator: "・"), privacy: .public)")
        guard failures.isEmpty, !contents.isEmpty else {
            model.reportFileFailure(.reading)
            return
        }
        switch kind {
        case .files: await model.importFiles(contents)
        case .dotEnv: await model.importDotEnv(contents[0])
        }
    }
}
