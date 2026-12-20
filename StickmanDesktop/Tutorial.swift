import SwiftUI

/// 記錄哪些說明已經出現過、教學做完了沒。
///
/// 教學和大部分說明在整個 App 裡只出現一次，所以要存在裝置上。
/// 測試時可以不給 UserDefaults，紀錄就只留在記憶體裡。
final class TipStore {
    /// 整個 App 只出現一次的說明
    enum Tip: String, CaseIterable {
        case sword, gun, fists, shield, brokenWeapon, pause

        var text: String {
            switch self {
            case .sword: return "畫長線擋住紅色虛線，或畫短線當劍抓起來打它"
            case .gun: return "它會邊跑邊往上開槍，在它頭上畫長線擋子彈"
            case .fists: return "它空手時用腳踢，一個 icon 要踢兩下才會破"
            case .shield: return "藍色護盾消失前，打它沒有用"
            case .brokenWeapon: return "武器用幾次就會壞，槍的子彈也會用完"
            case .pause: return "按「暫停」可以停住時間，畫一把更強的武器"
            }
        }
    }

    private let defaults: UserDefaults?
    private var seen: Set<String>
    private(set) var isTutorialDone: Bool
    /// 第一次打開時的歡迎畫面已經看過
    private(set) var isWelcomeDone: Bool

    private static let seenKey = "seenTips"
    private static let tutorialKey = "tutorialDone"
    private static let welcomeKey = "welcomeDone"

    /// - Parameters:
    ///   - defaults: 存在哪裡。nil 表示只留在記憶體。
    ///   - allSeen: true 表示當作教學和所有說明都已經看過（只在 defaults 為 nil 時有意義）。
    ///   - tutorialDone: true 表示當作教學已經做完（只在 defaults 為 nil 時有意義）。
    ///   - showWelcome: true 表示當作還沒看過歡迎畫面（只在 defaults 為 nil 時有意義，預設當作看過）。
    init(defaults: UserDefaults? = .standard, allSeen: Bool = false, tutorialDone: Bool = false, showWelcome: Bool = false) {
        self.defaults = defaults
        if let defaults {
            seen = Set(defaults.stringArray(forKey: Self.seenKey) ?? [])
            isTutorialDone = defaults.bool(forKey: Self.tutorialKey)
            isWelcomeDone = defaults.bool(forKey: Self.welcomeKey)
        } else {
            seen = allSeen ? Set(Tip.allCases.map(\.rawValue)) : []
            isTutorialDone = allSeen || tutorialDone
            isWelcomeDone = !showWelcome
        }
    }

    func finishWelcome() {
        isWelcomeDone = true
        defaults?.set(true, forKey: Self.welcomeKey)
    }

    /// 這個說明還沒出現過的話記成已出現，回傳 true；已經出現過回傳 false。
    func claim(_ tip: Tip) -> Bool {
        guard seen.insert(tip.rawValue).inserted else { return false }
        defaults?.set(Array(seen), forKey: Self.seenKey)
        return true
    }

    func finishTutorial() {
        isTutorialDone = true
        defaults?.set(true, forKey: Self.tutorialKey)
    }

    /// 重看教學：教學和所有說明都當作沒看過
    func reset() {
        seen = []
        isTutorialDone = false
        defaults?.removeObject(forKey: Self.seenKey)
        defaults?.removeObject(forKey: Self.tutorialKey)
    }
}

/// 從螢幕上方滑下來的通知，一次顯示一則
struct Banner {
    var text: String
    var start: Date

    static let duration: TimeInterval = 3.2
    /// 滑進來和收回去各花幾秒
    static let slide: TimeInterval = 0.25
}

/// 往外擴大、逐漸變淡的圓圈。墨水用盡時出現在電池和手指的位置。
struct Ripple {
    var center: CGPoint
    var start: Date
    /// 擴大到的半徑
    var reach: CGFloat
    /// true 是紅色（墨水不夠），false 是墨水色（只是請玩家看這裡）
    var isWarning: Bool

    static let duration: TimeInterval = 0.6
}
