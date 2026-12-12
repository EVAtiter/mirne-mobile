import Foundation

/// TS パケットの寸法。
public enum TSPacket {
    public static let size = 188
    public static let syncByte: UInt8 = 0x47
    /// スタッフィング（ヌルパケット）の PID
    public static let nullPID: UInt16 = 0x1FFF
    /// 同期を取り直すとき、同期バイトが続けて並んでいることを確かめるパケット数
    static let resyncConfirmations = 3
}
