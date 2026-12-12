import Foundation
import Security

/// Keychain の汎用パスワードの項目の読み書き（登録した nasne の秘密と、DTCP-IP の資格情報で共通。
/// 前は 2 つの保存先に属性まで同じ写しがあった。2026-12-12 にまとめた）。
///
/// macOS では従来のログインキーチェーンを使う（データ保護キーチェーンは entitlement が要る）。
/// entitlement の無いアプリでは同期の属性を付けた削除・追加が拒まれるので、同期しないことを必ず明示する
struct KeychainGenericPassword: Sendable {
    /// 失敗した操作と OSStatus（呼ぶ側が自分の誤りの型に直す）
    struct Failure: Error {
        let status: OSStatus
        let operation: String
    }

    let service: String

    private func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
         kSecUseDataProtectionKeychain: false, kSecAttrSynchronizable: false]
    }

    /// 読む。無ければ nil
    func read(account: String) throws(Failure) -> Data? {
        var query = query(account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status, operation: "read") }
        return data
    }

    /// 足す（この端末だけ・ロックを解いている間だけ読める）。同じ項目があれば失敗するので、置き換えるときは先に消す
    func add(_ data: Data, account: String) throws(Failure) {
        var query = query(account)
        query[kSecValueData] = data
        query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status, operation: "write") }
    }

    /// 消す（無くてもよい）
    func delete(account: String) throws(Failure) {
        let status = SecItemDelete(query(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status, operation: "delete") }
    }
}
