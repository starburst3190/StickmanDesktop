#if canImport(UIKit)
import AVFoundation
import os

/// 播放音效。音檔是 Sounds 裡的 <Sound 的 rawValue>.wav，缺檔的音效不出聲。
///
/// 載入和播放都在自己的佇列上做，不佔用畫面更新的時間。
final class SoundPlayer {
    /// 每個音效準備幾個播放器，同一個音效才能重疊播放
    private static let voices = 3

    private let queue = DispatchQueue(label: "StickmanDesktop.sound", qos: .userInteractive)
    private let logger = Logger(subsystem: "StickmanDesktop", category: "sound")
    // 以下只在 queue 上讀寫
    private var players: [Sound: [AVAudioPlayer]] = [:]
    /// 下一次先試第幾個播放器
    private var nextVoice: [Sound: Int] = [:]
    /// 上一次播放的時間（開機後秒數）
    private var lastPlayed: [Sound: TimeInterval] = [:]

    init() {
        queue.async { self.load() }
    }

    /// - Parameter gain: 音量的倍率，0 到 1
    func play(_ sound: Sound, gain: Double) {
        let time = ProcessInfo.processInfo.systemUptime
        queue.async { self.start(sound, at: time, gain: Float(gain)) }
    }

    /// 同一個音效至少隔多久才再播一次，連續發生時不會疊成噪音
    private static func minimumInterval(_ sound: Sound) -> TimeInterval {
        switch sound {
        case .gunshot, .iconHit, .block: return 0.06
        default: return 0.03
        }
    }

    private func load() {
        // ambient：手機切到靜音時不出聲，也不會中斷使用者正在聽的音樂
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient)
        } catch {
            logger.error("audio session: \(error.localizedDescription, privacy: .public)")
        }
        for sound in Sound.allCases {
            let name = sound.rawValue
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav")
                    ?? Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Sounds") else {
                logger.info("missing \(name, privacy: .public).wav")
                continue
            }
            do {
                let data = try Data(contentsOf: url)
                players[sound] = try (0..<Self.voices).map { _ in
                    let player = try AVAudioPlayer(data: data)
                    player.prepareToPlay()
                    return player
                }
            } catch {
                logger.error("cannot load \(name, privacy: .public).wav: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func start(_ sound: Sound, at time: TimeInterval, gain: Float) {
        guard let voices = players[sound], !voices.isEmpty else { return }
        if let last = lastPlayed[sound], time - last < Self.minimumInterval(sound) { return }
        lastPlayed[sound] = time
        // 輪流用；全部都在播時，最早開始的那個從頭播
        let index = nextVoice[sound] ?? 0
        nextVoice[sound] = (index + 1) % voices.count
        let player = voices[index]
        player.currentTime = 0
        player.volume = gain
        player.play()
    }
}
#endif
