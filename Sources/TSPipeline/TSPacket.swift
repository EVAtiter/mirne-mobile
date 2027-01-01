import Foundation

/// TS パケットの寸法。
public enum TSPacket {
    public static let size = 188
    public static let syncByte: UInt8 = 0x47
    /// スタッフィング（ヌルパケット）の PID
    public static let nullPID: UInt16 = 0x1FFF
}
