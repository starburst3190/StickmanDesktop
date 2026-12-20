import Foundation

/// 玩家和火柴人相處的紀錄：對抗玩了幾場、總共撐了多久、畫了幾筆、從哪一天開始。
///
/// 最高紀錄由 ChallengeGame 自己存，這裡不重複。
/// 測試時不給 UserDefaults，紀錄就只留在記憶體裡。
final class StatsStore {
    /// 對抗打到結束的場數（教學關不算）
    private(set) var games: Int
    /// 每一場撐的秒數加起來
    private(set) var secondsSurvived: Int
    /// 畫過的筆畫數，沙盒和對抗都算
    private(set) var strokes: Int
    /// 第一次打開 App 的時間（這個紀錄加入之後的第一次）
    let firstOpen: Date
    /// 最近一次確定 App 還開著的時間：離開 App 時寫一次，開著的時候每隔幾秒寫一次。
    /// 下次打開時用它算離開了多久。從來沒寫過是 nil（第一次打開）。
    private(set) var lastSeen: Date?

    private let defaults: UserDefaults?

    private static let gamesKey = "statsGames"
    private static let secondsKey = "statsSeconds"
    private static let strokesKey = "statsStrokes"
    private static let firstOpenKey = "statsFirstOpen"
    private static let lastSeenKey = "statsLastSeen"

    /// 命令列的測試程式沒有 bundle，這時不存檔，才不會寫到使用者的設定裡
    static var standard: UserDefaults? {
        Bundle.main.bundleIdentifier == nil ? nil : .standard
    }

    init(defaults: UserDefaults? = StatsStore.standard, now: Date = .now) {
        self.defaults = defaults
        games = defaults?.integer(forKey: Self.gamesKey) ?? 0
        secondsSurvived = defaults?.integer(forKey: Self.secondsKey) ?? 0
        strokes = defaults?.integer(forKey: Self.strokesKey) ?? 0
        if let saved = defaults?.object(forKey: Self.firstOpenKey) as? Date {
            firstOpen = saved
        } else {
            firstOpen = now
            defaults?.set(now, forKey: Self.firstOpenKey)
        }
        lastSeen = defaults?.object(forKey: Self.lastSeenKey) as? Date
    }

    func recordSeen(_ date: Date) {
        lastSeen = date
        defaults?.set(date, forKey: Self.lastSeenKey)
    }

    func recordStroke() {
        strokes += 1
        defaults?.set(strokes, forKey: Self.strokesKey)
    }

    func recordGame(seconds: Int) {
        games += 1
        secondsSurvived += max(0, seconds)
        defaults?.set(games, forKey: Self.gamesKey)
        defaults?.set(secondsSurvived, forKey: Self.secondsKey)
    }

    /// 今天是認識它的第幾天。第一次打開那天是第 1 天，照日曆的日期算。
    func dayNumber(now: Date = .now, calendar: Calendar = .current) -> Int {
        let from = calendar.startOfDay(for: firstOpen), to = calendar.startOfDay(for: now)
        return max(1, (calendar.dateComponents([.day], from: from, to: to).day ?? 0) + 1)
    }
}
