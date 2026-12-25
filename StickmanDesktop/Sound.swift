import Foundation

/// App 裡會出聲的事件。rawValue 是音檔的檔名（不含 .wav），換音檔不用改程式。
enum Sound: String, CaseIterable {
    /// 畫完的一筆變成東西
    case stroke
    /// icon 的面板打開、關閉
    case panelOpen, panelClose
    /// 長按選取、刪除選取的東西
    case select, erase
    /// 開場描完第 1 到第 6 段
    case trace1, trace2, trace3, trace4, trace5, trace6
    /// 開場的火柴人張開眼睛
    case awake
    /// icon 受傷但還在、icon 被打掉
    case iconHit, iconBreak
    /// 玩家打中火柴人
    case stickmanHit
    /// 火柴人或玩家開槍
    case gunshot
    /// 擋板擋下一次攻擊：跳起來撞到、在地上踢斷、擋掉一發子彈
    case block
    /// 免疫時間內打在護盾上
    case shieldBounce
    /// 玩家的武器、火柴人撿來的劍用壞了
    case weaponBreak
    /// 炸彈爆炸
    case explosion
    /// 時間暫停開始、結束
    case pauseStart, pauseEnd
    /// 暫停結束時配成進階武器
    case assemble
    /// 墨水用完，畫到一半的一筆被截斷
    case inkEmpty
    /// 方框困住火柴人
    case trap
    /// 火柴人撿起地上的武器
    case weaponPickUp
    /// 對抗結束：沒有破紀錄、破紀錄
    case gameOver, newRecord

    /// 開場的六段，照描的順序
    static let traces: [Sound] = [.trace1, .trace2, .trace3, .trace4, .trace5, .trace6]
}

/// 音效的開關，存在裝置上。
///
/// 測試時可以不給 UserDefaults，設定就只留在記憶體裡。
final class SoundSettings {
    private let defaults: UserDefaults?
    /// 音效開著。沒有存過設定時是開的。
    private(set) var isOn: Bool
    /// 音量滑桿的位置，0（最小聲）到 1（最大聲，音檔原本的音量）。沒有存過設定時是 1。
    private(set) var volume: Double

    private static let key = "soundOn"
    private static let volumeKey = "soundVolume"

    /// - Parameter defaults: 存在哪裡。nil 表示只留在記憶體。
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        // 沒存過時 bool(forKey:) 會回傳 false，所以先看有沒有值
        isOn = defaults?.object(forKey: Self.key) == nil || defaults?.bool(forKey: Self.key) == true
        volume = (defaults?.object(forKey: Self.volumeKey) as? Double).map { min(max($0, 0), 1) } ?? 1
    }

    /// 播放時乘在音檔上的倍率。
    ///
    /// 滑桿在最左邊也留一點聲音，要完全沒聲音用開關。用平方是因為音量減半聽起來只小一點，
    /// 照比例減的話滑桿的左半段幾乎沒有差別。
    var gain: Double { 0.08 + 0.92 * volume * volume }

    /// 改音量，只留在記憶體。拖的時候每格都會呼叫。
    func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
    }

    /// 把現在的音量存起來。放手時呼叫一次。
    func saveVolume() {
        defaults?.set(volume, forKey: Self.volumeKey)
    }

    func toggle() {
        isOn.toggle()
        defaults?.set(isOn, forKey: Self.key)
    }
}
