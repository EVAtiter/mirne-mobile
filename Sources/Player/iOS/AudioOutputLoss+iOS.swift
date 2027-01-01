import AVFAudio

/// イヤホンを抜いた（つながりが切れた）かの見分け。抜くと音の出口がスピーカーへ移り、そのままでは周りに音が出る
enum AudioOutputLoss {
    /// イヤホンとして扱う音の出口（有線・Bluetooth・USB）。Bluetooth のスピーカーは区別できないので、同じに扱う。
    /// HDMI・AirPlay は入れない（テレビへつないでいたもので、イヤホンではない）
    static let earphonePorts: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio]

    /// 音の出口の変化の知らせが、イヤホンが無くなったことによるものか。
    /// 別のイヤホンへ移ったとき（新しくつないだ）は、理由が `.newDeviceAvailable` なので当たらない
    static func isEarphoneRemoved(reason: AVAudioSession.RouteChangeReason?, previousOutputs: [AVAudioSession.Port]) -> Bool {
        reason == .oldDeviceUnavailable && previousOutputs.contains(where: earphonePorts.contains)
    }
}
