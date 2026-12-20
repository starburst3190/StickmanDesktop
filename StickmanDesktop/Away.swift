import SwiftUI

/// App 離開多久之後再打開，火柴人有哪一種反應
enum AwayBracket: Equatable {
    /// 不到 sitAfter：什麼都不變
    case none
    /// sitAfter 到 sleepAfter：被發現坐著，過一下站起來揮手
    case sitting
    /// sleepAfter 以上：在 dock 上睡著，碰一下或過幾秒醒來
    case asleep

    /// 離開這麼久才有反應。切出去回個訊息再回來不算離開。
    static let sitAfter: TimeInterval = 5 * 60
    static let sleepAfter: TimeInterval = 24 * 3600
    /// 離開這麼久，火柴人會在桌布上畫記號算天數
    static let tallyAfter: TimeInterval = 3 * 24 * 3600

    init(away: TimeInterval) {
        if away >= Self.sleepAfter {
            self = .asleep
        } else if away >= Self.sitAfter {
            self = .sitting
        } else {
            self = .none
        }
    }
}

/// 時鐘面板上「假裝離開了多久」的選項。只留在記憶體裡，不會寫進紀錄。
enum PretendAway: CaseIterable, Equatable {
    case real, hour, day, week

    var title: String {
        switch self {
        case .real: return "實際"
        case .hour: return "1 小時"
        case .day: return "1 天"
        case .week: return "7 天"
        }
    }

    /// 假裝的秒數；「實際」是 nil，用真正離開的時間
    var seconds: TimeInterval? {
        switch self {
        case .real: return nil
        case .hour: return 3600
        case .day: return 24 * 3600
        case .week: return 7 * 24 * 3600
        }
    }
}

/// 火柴人在 dock 左上方的桌布上畫的記號：離開了幾天就畫幾筆，五筆一組（四直一斜）。
/// 它們是火柴人畫的，不是玩家的筆畫：不算路線、不存檔、「清空」不會清掉。
enum TallyMarks {
    static let maxCount = 30
    /// 一筆直線的高度和相鄰直線的距離
    private static let markHeight: CGFloat = 26
    private static let markSpacing: CGFloat = 6
    /// 兩組之間、兩排之間的空隙
    private static let groupGap: CGFloat = 16
    private static let rowGap: CGFloat = 14
    /// 最下面一排離地面多高：火柴人躺著的時候不會整個蓋住
    private static let groundClearance: CGFloat = 18
    /// 離模式切換按鈕和最下面一排 icon 名稱至少這麼遠
    private static let buttonClearance: CGFloat = 12
    private static let labelClearance: CGFloat = 26

    /// 離開 away 秒要畫幾筆：滿一天一筆，三天以上才畫，最多 maxCount 筆
    static func count(away: TimeInterval) -> Int {
        guard away >= AwayBracket.tallyAfter else { return 0 }
        return min(maxCount, Int(away / (24 * 3600)))
    }

    /// count 筆記號的每一筆（螢幕座標）。由左到右排，一排放不下就往上再開一排。
    /// 每一筆的歪斜由編號決定，所以每一格畫出來都一樣。
    static func strokes(count: Int, layout: DeskLayout) -> [[CGPoint]] {
        guard count > 0 else { return [] }
        let left = layout.dockFrame.minX + 14
        let right = layout.pageDotsFrame.minX - buttonClearance
        let bottom = layout.groundY - groundClearance
        let top = layout.iconFrame(slot: AppIcon.grid.count - 1).maxY + labelClearance
        let groups = (count + 4) / 5

        // 放不下時整組縮小，直到排得進去
        var scale: CGFloat = 1
        var perRow = 1
        for _ in 0..<6 {
            let pitch = (3 * markSpacing + groupGap) * scale
            perRow = max(1, Int((right - left + groupGap * scale) / pitch))
            let rows = (groups + perRow - 1) / perRow
            let height = CGFloat(rows) * markHeight * scale + CGFloat(rows - 1) * rowGap * scale
            if height <= bottom - top { break }
            scale *= 0.85
        }

        let height = markHeight * scale, spacing = markSpacing * scale
        let groupPitch = (3 * markSpacing + groupGap) * scale
        let rowPitch = (markHeight + rowGap) * scale
        var result: [[CGPoint]] = []
        for mark in 0..<count {
            let group = mark / 5, within = mark % 5
            let rowBottom = bottom - CGFloat(group / perRow) * rowPitch
            let groupLeft = left + CGFloat(group % perRow) * groupPitch
            var random = Wobble(seed: UInt64(mark) &* 0x9E37_79B9_7F4A_7C15 &+ 0x2545_F491)
            if within < 4 {
                // 直的一筆：上下端點各偏一點，中間微微彎
                let x = groupLeft + CGFloat(within) * spacing
                let from = CGPoint(x: x + random.next(1.2), y: rowBottom + random.next(1.5))
                let to = CGPoint(x: x + random.next(1.6), y: rowBottom - height + random.next(1.8))
                result.append(bowed(from, to, by: random.next(0.9)))
            } else {
                // 斜的一筆：從左下劃到右上，超出四筆的兩端一點
                let from = CGPoint(x: groupLeft - 4 * scale + random.next(1.2), y: rowBottom - 4 * scale + random.next(1.5))
                let to = CGPoint(x: groupLeft + 3 * spacing + 4 * scale + random.next(1.2),
                                 y: rowBottom - height + 5 * scale + random.next(1.5))
                result.append(bowed(from, to, by: random.next(1.2)))
            }
        }
        return result
    }

    /// from 到 to 的線，中間往側邊彎 bow 點，看起來像手畫的
    private static func bowed(_ from: CGPoint, _ to: CGPoint, by bow: CGFloat) -> [CGPoint] {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = max(hypot(dx, dy), 0.001)
        let normal = CGPoint(x: -dy / length, y: dx / length)
        return (0...6).map { step in
            let t = CGFloat(step) / 6
            let bend = bow * 4 * t * (1 - t)
            return CGPoint(x: from.x + dx * t + normal.x * bend, y: from.y + dy * t + normal.y * bend)
        }
    }

    /// 固定種子的亂數（xorshift）：同一個編號每次得到一樣的偏移
    private struct Wobble {
        var state: UInt64

        init(seed: UInt64) { state = seed | 1 }

        /// -range...range 之間的數
        mutating func next(_ range: CGFloat) -> CGFloat {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return (CGFloat(state % 10_000) / 10_000 * 2 - 1) * range
        }
    }
}

/// 時鐘面板上的時間文字
enum AwayText {
    /// 「3 天 4 小時」這種說法，只留最大的兩個單位
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let minutes = total / 60, hours = total / 3600, days = total / 86400
        if minutes < 1 { return "不到 1 分鐘" }
        if hours < 1 { return "\(minutes) 分鐘" }
        if days < 1 { return minutes % 60 == 0 ? "\(hours) 小時" : "\(hours) 小時 \(minutes % 60) 分" }
        return hours % 24 == 0 ? "\(days) 天" : "\(days) 天 \(hours % 24) 小時"
    }

    /// 「今天 14:05」「昨天 23:10」「12 月 3 日 09:30」
    static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        if calendar.isDate(date, inSameDayAs: now) { return "今天 \(time)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 \(time)"
        }
        return "\(parts.month ?? 0) 月 \(parts.day ?? 0) 日 \(time)"
    }
}
