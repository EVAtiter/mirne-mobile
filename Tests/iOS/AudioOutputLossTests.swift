import AVFAudio
import Testing

@Suite("イヤホンが外れたかの見分け")
struct AudioOutputLossTests {
    @Test("有線・Bluetooth・USB のイヤホンが無くなったときだけ当たる")
    func detectsRemoval() {
        for port in [AVAudioSession.Port.headphones, .bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .usbAudio] {
            #expect(AudioOutputLoss.isEarphoneRemoved(reason: .oldDeviceUnavailable, previousOutputs: [port]))
        }
        #expect(!AudioOutputLoss.isEarphoneRemoved(reason: .oldDeviceUnavailable, previousOutputs: [.HDMI]))
        #expect(!AudioOutputLoss.isEarphoneRemoved(reason: .oldDeviceUnavailable, previousOutputs: [.airPlay]))
        #expect(!AudioOutputLoss.isEarphoneRemoved(reason: .oldDeviceUnavailable, previousOutputs: []))
    }

    @Test("つないだとき・設定が変わったときは当たらない")
    func ignoresOtherReasons() {
        #expect(!AudioOutputLoss.isEarphoneRemoved(reason: .newDeviceAvailable, previousOutputs: [.builtInSpeaker]))
        #expect(!AudioOutputLoss.isEarphoneRemoved(reason: .newDeviceAvailable, previousOutputs: [.headphones]))
        #expect(!AudioOutputLoss.isEarphoneRemoved(reason: .categoryChange, previousOutputs: [.headphones]))
        #expect(!AudioOutputLoss.isEarphoneRemoved(reason: nil, previousOutputs: [.headphones]))
    }
}
