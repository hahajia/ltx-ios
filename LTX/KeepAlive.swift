import Foundation
import AVFoundation

/// 后台保活：播放静音音频，让 App 切到别的 App 后仍保持运行
/// （iOS 只有在有"正在播放的音频"时才允许后台持续运行；本项目是自用 sideload，用这个方式保证下载不中断）
final class KeepAlive {
    static let shared = KeepAlive()
    private var player: AVAudioPlayer?
    private(set) var active = false

    private init() {}

    func start() {
        guard !active else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            guard let url = Bundle.main.url(forResource: "silent", withExtension: "wav") else {
                return
            }
            let p = try AVAudioPlayer(contentsOf: url)
            p.numberOfLoops = -1
            p.volume = 0
            p.prepareToPlay()
            p.play()
            player = p
            active = true
        } catch {
            active = false
        }
    }

    func stop() {
        player?.stop()
        player = nil
        active = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}
