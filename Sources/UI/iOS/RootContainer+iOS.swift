import SwiftUI

/// 最初の画面の器（iOS 版：ナビゲーションの器に入れる）
struct RootContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack { content() }
    }
}

extension View {
    /// 主画面の飾り（iOS 版：題を帯の中に小さく）
    func rootMainScreenStyle() -> some View { navigationBarTitleDisplayMode(.inline) }
    /// 登録の画面の飾り（iOS 版：アプリの名前を題に）
    func rootSetupStyle() -> some View { navigationTitle("mirne mobile") }
}
