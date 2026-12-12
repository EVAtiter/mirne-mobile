import SwiftUI

// Mac と iPad のメニューで共通の項目（前は 2 つのメニューにそれぞれ写しがあった。2026-12-12 にまとめた）。
// 違うのは押した最初に主画面を前へ出すか（Mac は主ウインドウを開く・iPad は何もしない）だけで、`reveal` で渡す

/// 主画面へ頼む項目（主画面を前に出し、要るなら画面を切り替えてから `MainCommandCenter` に頼む）
struct MainCommandMenuButton: View {
    let environment: AppEnvironment
    let title: String
    let request: MainRequest
    /// 切り替える画面（nil なら切り替えない）
    let section: MainSection?
    /// 主画面を前に出す（Mac は主ウインドウを開く）
    var reveal: () -> Void = {}
    @AppStorage(MainWindowSettingsKey.section) private var selection: MainSection = MainWindowSettingsKey.defaultSection

    var body: some View {
        Button(title) {
            reveal()
            if let section { selection = section }
            environment.mainCommands.request(request)
        }
        .disabled(environment.services == nil)
    }
}

/// 画面の切り替え（中央の切り替えと同じ。⌘1〜）
struct MainSectionMenuItems: View {
    let environment: AppEnvironment
    /// 主画面を前に出す（Mac は主ウインドウを開く）
    var reveal: () -> Void = {}
    @AppStorage(MainWindowSettingsKey.section) private var selection: MainSection = MainWindowSettingsKey.defaultSection

    var body: some View {
        ForEach(Array(MainSection.allCases.enumerated()), id: \.element) { index, section in
            Button(section.title) {
                reveal()
                selection = section
            }
            .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
            .disabled(environment.services == nil)
        }
    }
}
