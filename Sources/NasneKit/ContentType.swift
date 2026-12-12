// 出典: torne mobile HB（MIT、© mar1mo-41414）の lib/core/dtcp/dtcp_proxy.dart の DtcpMediaFetcher._parseContentType。

import Foundation

/// Content-Type の形（`media type; 名前=値; …`）の読み方。
/// 配信の HEAD の応答の Content-Type（AKE の相手）と、DIDL の res の protocolInfo の 3 番目のフィールドで共通（2026-12-12 にまとめた）
public enum ContentType {
    /// media type（小文字）とパラメータ（名前は小文字・値の引用符は外す）に分ける
    public static func parse(_ value: String) -> (mediaType: String, parameters: [String: String]) {
        let parts = value.split(separator: ";", omittingEmptySubsequences: false)
        let mediaType = (parts.first.map(String.init) ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        var parameters: [String: String] = [:]
        for part in parts.dropFirst() {
            guard let equals = part.firstIndex(of: "=") else { continue }
            let name = part[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            var value = part[part.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            parameters[name] = value
        }
        return (mediaType, parameters)
    }
}
