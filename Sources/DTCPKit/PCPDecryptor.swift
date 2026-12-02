// PCP（Protected Content Packet）の逐次復号。
//
// 出典: torne mobile HB（MIT、© mar1mo-41414）の lib/core/dtcp/pcp.dart。
// その元は pydtcpip（MIT、© tsukumijima）の dtcp/pcp.py。
// PCP は 14 バイトのヘッダと、16 バイトの倍数に詰めた AES-128-CBC の暗号文。ヘッダの長さが平文の長さ。
//
// 逐次復号（torne mobile HB の計画書 §30）：実機のパケットは 1 MiB。遅い経路ではパケットが揃うまで
// 何秒もかかり、その間何も渡さないと再生器が諦めた。CBC の復号は直前の暗号文のブロックだけで足りるので、
// 届いた 16 バイトのブロックから順に復号して渡す。持ち越すのはヘッダと 16 バイトに満たない端だけ。

import Foundation

struct PCPHeader: Sendable, Equatable {
    /// E-EMI（コンテンツの暗号化モード）。ヘッダの 1 バイト目の下位 4 ビット
    let encryptionMode: UInt8
    /// 交換鍵のラベル。2 バイト目
    let exchangeKeyLabel: UInt8
    /// 8 バイトの nonce。3〜10 バイト目
    let nonce: [UInt8]
    /// 平文のバイト数。11〜14 バイト目（ビッグエンディアン）
    let contentLength: Int

    static let size = 14
    /// 暗号化していないことを表す E-EMI（コピーの制限の無い放送。CS の無料の局の録画で、nasne がこの値で送ってきた。
    /// 2026-12-01。暗号を解かずにそのまま渡す）
    static let copyFreeMode: UInt8 = 0x0
    /// 次のヘッダの見分けに使う、知っている E-EMI（暗号化していない 0 と、鍵を導けるもの）
    static var knownModes: Set<UInt8> { DTCPContentKey.supportedModes.union([copyFreeMode]) }
    private static let nonceRange = 2..<10
    private static let lengthRange = 10..<14

    static func parse(_ bytes: some Collection<UInt8>) throws -> PCPHeader {
        let data = Array(bytes.prefix(size))
        guard data.count == size else { throw DTCPError.parse("dtcp:pcp", "PCP header is too short") }
        // 上位 2 ビット（パケットの種類）と次の 2 ビット（暗号の種類）は 0 だけを扱う
        guard data[0] >> 6 == 0, (data[0] >> 4) & 0x3 == 0 else {
            throw DTCPError.parse("dtcp:pcp", "unsupported PCP packet type or cipher")
        }
        return PCPHeader(encryptionMode: data[0] & 0x0F, exchangeKeyLabel: data[1],
                         nonce: Array(data[nonceRange]),
                         contentLength: Int(DTCPBytes.uint64(data[lengthRange])))
    }
}

/// PCP の content_length の上限（DTCP-IP の仕様、参照実装の値）。これより大きい値は、流れがずれたか
/// 壊れているので、待ち続けずに誤りにする（torne mobile HB の計画書 §29）
let pcpMaximumContentLength = 128 * 1024 * 1024

/// 暗号化していない PCP（E-EMI 0）について、診断に出すこと（値は鍵ではない）
enum PCPCleartextEvent: Sendable, Equatable {
    /// 暗号化していない PCP を初めて受け取った
    case firstPacket
    /// 中身の長さが 16 の倍数でないパケットの後ろに、詰め物があったか（初めて分かったときに 1 回）
    case padding(Bool)
}

/// PCP のヘッダのうち、診断に出してよい部分（nonce と鍵は含めない）
struct PCPHeaderSummary: Sendable, Equatable {
    let encryptionMode: UInt8
    let exchangeKeyLabel: UInt8
    let contentLength: Int
}

/// バイトの流れから PCP を復号し、暗号文のブロックが届くたびに平文を返す。
///
/// 使うのは 1 つの読み手だけ（`add` を並行に呼ばない）。鍵はヘッダのラベルで `keyForLabel` から引く
actor PCPDecryptor {
    private let keyForLabel: @Sendable (UInt8) async throws -> [UInt8]

    /// まだ使っていない受信データ。いつもヘッダ 1 つか 16 バイトに満たない端の分しか残らない
    private var pending = Data()
    private var packet: PacketState?

    /// 暗号文を使い切ったパケットの数
    private(set) var packetsDecrypted = 0
    /// これまでに渡した平文のバイト数
    private(set) var plaintextBytes = 0
    /// いま持ち越している暗号文のバイト数（診断用）
    var bufferedBytes: Int { pending.count }

    /// ヘッダを読むたびに呼ぶ（計測用。nonce は渡さない）
    private let onHeader: (@Sendable (PCPHeaderSummary) -> Void)?
    /// 暗号化していない PCP について分かったことを知らせる（診断用）
    private let onCleartext: (@Sendable (PCPCleartextEvent) -> Void)?
    private var reportedCleartext = false
    private var reportedPadding: Set<Bool> = []

    init(keyForLabel: @escaping @Sendable (UInt8) async throws -> [UInt8],
         onHeader: (@Sendable (PCPHeaderSummary) -> Void)? = nil,
         onCleartext: (@Sendable (PCPCleartextEvent) -> Void)? = nil) {
        self.keyForLabel = keyForLabel
        self.onHeader = onHeader
        self.onCleartext = onCleartext
    }

    /// 暗号文を受け取り、この入力で使えるようになった平文の断片を返す（パケットの途中の断片のことも、
    /// まだ何も無いこともある）。返した断片を順につなぐと平文の流れになる
    func add(_ data: Data) async throws -> [Data] {
        pending.append(data)
        var out = [Data]()
        var cursor = pending.startIndex
        defer {
            // 使った分を捨てる（残りは小さいので複製してよい）
            pending = cursor < pending.endIndex ? Data(pending[cursor...]) : Data()
        }
        while true {
            let available = pending.endIndex - cursor
            guard var current = packet else {
                guard available >= PCPHeader.size else { break }
                let header = try PCPHeader.parse(pending[cursor..<(cursor + PCPHeader.size)])
                guard header.contentLength <= pcpMaximumContentLength else {
                    throw DTCPError.parse("dtcp:pcp", "the PCP content length exceeds the limit (\(header.contentLength) bytes)")
                }
                cursor += PCPHeader.size
                onHeader?(PCPHeaderSummary(encryptionMode: header.encryptionMode,
                                           exchangeKeyLabel: header.exchangeKeyLabel, contentLength: header.contentLength))
                let paddedLength = (header.contentLength + DTCPAES.blockSize - 1) / DTCPAES.blockSize * DTCPAES.blockSize
                if paddedLength == 0 {
                    packetsDecrypted += 1
                    continue
                }
                if header.encryptionMode == PCPHeader.copyFreeMode {
                    if !reportedCleartext {
                        reportedCleartext = true
                        onCleartext?(.firstPacket)
                    }
                    packet = PacketState(decryptor: nil, cipherRemaining: header.contentLength,
                                         plainRemaining: header.contentLength,
                                         paddingToResolve: paddedLength - header.contentLength,
                                         label: header.exchangeKeyLabel, nonce: header.nonce)
                    continue
                }
                let exchangeKey = try await keyForLabel(header.exchangeKeyLabel)
                let derived = try DTCPContentKey.derive(exchangeKey: exchangeKey, encryptionMode: header.encryptionMode,
                                                        nonce: header.nonce)
                packet = PacketState(decryptor: try AESCBCDecryptor(key: derived.key, iv: derived.iv),
                                     cipherRemaining: paddedLength, plainRemaining: header.contentLength)
                continue
            }
            if current.decryptor == nil {
                // 暗号化していないパケット：中身は届いた分をそのまま渡す
                if current.plainRemaining > 0 {
                    let emit = min(available, current.plainRemaining)
                    guard emit > 0 else { break }
                    out.append(Data(pending[cursor..<(cursor + emit)]))
                    cursor += emit
                    plaintextBytes += emit
                    current.plainRemaining -= emit
                    current.cipherRemaining -= emit
                    packet = current
                    if current.plainRemaining > 0 { break }
                }
                // 中身の後ろ：16 の倍数でない長さのとき、詰め物があるかは測れていないので、次のヘッダの在りかで決める
                if let padding = current.paddingToResolve, padding > 0 {
                    guard pending.endIndex - cursor >= padding + PCPHeader.size else { break }
                    let withoutPadding = pending[cursor..<(cursor + PCPHeader.size)]
                    let withPadding = pending[(cursor + padding)..<(cursor + padding + PCPHeader.size)]
                    guard let padded = Self.resolvePadding(withoutPadding: withoutPadding, withPadding: withPadding,
                                                           label: current.label, nonce: current.nonce) else {
                        throw DTCPError(.parse, "dtcp:pcp", "the next PCP header was not found after a cleartext packet",
                                        code: "E-EMI 0x0・詰め物 不明")
                    }
                    if padded { cursor += padding }
                    if reportedPadding.insert(padded).inserted { onCleartext?(.padding(padded)) }
                }
                packet = nil
                packetsDecrypted += 1
                continue
            }
            // パケットの中：手元にある 16 バイトの区切りまでを復号する。最後のブロックも同じように復号し、
            // 詰め物の端は平文の残りの数で切る（パケットごとに長さで切る参照実装と同じ結果）
            let blocks = min(available, current.cipherRemaining) / DTCPAES.blockSize * DTCPAES.blockSize
            guard blocks > 0 else { break }
            let plain = try current.decryptor!.decrypt(pending, range: cursor..<(cursor + blocks))
            cursor += blocks
            current.cipherRemaining -= blocks
            let emit = min(blocks, current.plainRemaining)
            current.plainRemaining -= emit
            if emit > 0 {
                out.append(emit == plain.count ? plain : plain.prefix(emit))
                plaintextBytes += emit
            }
            if current.cipherRemaining == 0 {
                packet = nil
                packetsDecrypted += 1
            } else {
                packet = current
            }
        }
        return out
    }

    /// 暗号化していないパケットの後ろに詰め物があるかを、次のヘッダの在りかで決める（決められなければ nil）。
    ///
    /// まず、ヘッダとして読めて（パケットの種類と暗号の種類が 0・E-EMI が知っている値・長さが上限以内）、
    /// 鍵のラベルと nonce が今のパケットと同じものを探す（続くパケットは、ふつう同じラベルと nonce で来る）。
    /// 0 で埋めた詰め物は、詰め物の頭から読むとヘッダの形に見えてしまうので、ヘッダの形だけでは決めない。
    /// 片方だけがそうなら、それに決める。どちらも当たらなければ、ヘッダの形だけで片方に決まるときに限って決める
    static func resolvePadding(withoutPadding: Data, withPadding: Data, label: UInt8, nonce: [UInt8]) -> Bool? {
        func header(_ bytes: Data) -> PCPHeader? {
            guard let header = try? PCPHeader.parse(bytes), PCPHeader.knownModes.contains(header.encryptionMode),
                  header.contentLength <= pcpMaximumContentLength else { return nil }
            return header
        }
        let candidates = [header(withoutPadding), header(withPadding)]
        let continuing = candidates.map { $0.map { $0.exchangeKeyLabel == label && $0.nonce == nonce } ?? false }
        if continuing[0] != continuing[1] { return continuing[1] }
        let shaped = candidates.map { $0 != nil }
        if !continuing[0], shaped[0] != shaped[1] { return shaped[1] }
        return nil
    }

    /// 復号中のパケットの状態
    private struct PacketState {
        /// CBC の状態。暗号化していないパケット（E-EMI 0）は nil
        let decryptor: AESCBCDecryptor?
        /// このパケットのまだ使っていない暗号文のバイト数（詰め物を含む）
        var cipherRemaining: Int
        /// このパケットのまだ渡していない平文のバイト数（詰め物を除く）
        var plainRemaining: Int
        /// 暗号化していないパケットで、中身の後ろの詰め物があるかをまだ決めていない長さ（16 の倍数なら 0）
        var paddingToResolve: Int? = nil
        /// 暗号化していないパケットの鍵のラベルと nonce（次のヘッダの見分けに使う）
        var label: UInt8 = 0
        var nonce: [UInt8] = []
    }
}
