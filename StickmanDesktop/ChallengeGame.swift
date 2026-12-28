import SwiftUI
import os

/// 對抗模式裡一個 icon 的狀態
struct IconState: Identifiable {
    let icon: AppIcon
    /// 在格線上的位置（由左到右、由上到下）
    let slot: Int
    /// false 表示已經被打爆
    var isAlive = true
    /// 被子彈打中的次數
    var hits = 0
    /// 彈孔的位置，以 icon 左上角為原點、邊長為 1
    var holes: [CGPoint] = []
    /// 被腳踢出來的裂痕
    var cracks: [Crack] = []
    /// 被打中後晃動的幅度，逐漸回到 0
    var shakeAmount: CGFloat = 0
    /// 這一格左右晃動的位移
    var shake: CGFloat = 0

    var id: Int { icon.id }
}

/// icon 被踢到之後留下的裂痕：從踢到的那一點往外裂開的幾條折線。
/// 形狀由 seed 決定，所以每一格畫出來都一樣，不會閃動。
struct Crack {
    /// 踢到的位置，以 icon 左上角為原點、邊長為 1
    var origin: CGPoint
    var seed: UInt64

    /// 裂痕的每一條折線，座標同樣以邊長為 1
    var branches: [[CGPoint]] {
        var state = seed | 1
        func next() -> CGFloat {
            // xorshift：只需要看起來不規則，而且每次結果一樣
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return CGFloat(state % 10_000) / 10_000
        }
        // 往 icon 中心的方向裂開，左右各散開一些
        let toward = atan2(0.5 - origin.y, 0.5 - origin.x)
        var result: [[CGPoint]] = []
        for index in 0..<5 {
            var angle = toward + (CGFloat(index) - 2) * 0.55 + (next() - 0.5) * 0.3
            var point = origin
            var line = [point]
            let segments = 3 + Int(next() * 3)
            for segment in 0..<segments {
                let length = 0.12 + next() * 0.16
                angle += (next() - 0.5) * 0.9
                point = CGPoint(x: point.x + cos(angle) * length, y: point.y + sin(angle) * length)
                line.append(point)
                // 中途分岔出一小段
                if segment == 1, next() < 0.6 {
                    let fork = angle + (next() < 0.5 ? 0.9 : -0.9)
                    let reach = 0.1 + next() * 0.1
                    result.append([point, CGPoint(x: point.x + cos(fork) * reach, y: point.y + sin(fork) * reach)])
                }
            }
            result.append(line)
        }
        return result
    }
}

struct Bullet {
    var position: CGPoint
    var velocity: CGVector
    /// 是第幾次進攻射出來的
    let attack: Int
}

/// icon 被打爆後飛散的碎片
struct Fragment {
    static let lifetime: CGFloat = 0.9

    var position: CGPoint
    var velocity: CGVector
    var rotation: CGFloat
    let spin: CGFloat
    let size: CGFloat
    let color: Color
    var age: CGFloat = 0
}

/// 對抗模式的規則和火柴人的行動。
///
/// 火柴人的目標是把格線上的 icon 全部打爆。它每次從 dock 出發做一次進攻，
/// 進攻前隨機選一種武器，並先停下來預告：
/// - 劍：選一個 icon，跑到螢幕邊緣、蹬牆往上、撲過去把它砍爆，再落回 dock。
///   預告時目標 icon 會被框起來，要走的路線畫成紅色虛線。
/// - 槍：跑到 dock 的一端，再邊跑邊往正上方開槍到另一端。icon 中 4 發會爆。
///   預告時彈道畫成紅色直虛線。
///
/// 玩家用畫的阻擋，每畫一筆都消耗墨水：
/// - 直線是擋板，只擋一次。擋到拿劍的火柴人，它會掉回 dock；
///   擋到子彈，這一輪掃射的子彈都過不去，掃射結束後擋板消失。
/// - 圓和方框會落下，砸中火柴人會打斷這次進攻。
/// - 方框畫的時候框住火柴人，會把它困住 2 秒。
///
/// 難度隨時間上升：每撐過 levelInterval 秒升一級，每一級火柴人的動作更快、跳得更高。
/// 被玩家擋下或打中會累積怒氣，怒氣也讓它暫時變快。
/// 激烈程度（intensity，0...1）是等級和怒氣合起來的值，只用來決定它的表情。
///
/// 火柴人被打中後有一段固定的免疫時間，這段時間玩家的武器對它無效，畫面上它身上會有一層護盾。
///
/// 教學關（lesson 不是 nil）：第一次進對抗時先跑一段不計時的引導，一步一步教擋、墨水、打和護盾。
/// 這段期間 phase 仍然是 playing，所以畫線、擊退和護盾照常運作；
/// 不同的是秒數不前進、不升級、沒有時間暫停、icon 被砍會復原、不會進結束畫面。
/// 每一步都會在一段時間後自動通過，玩家不會卡在教學裡。
///
/// 其他說明（槍、空手、護盾、武器會壞、暫停）在整個 App 裡各出現一次，由 TipStore 記錄。
@Observable
final class ChallengeGame {
    enum Phase { case idle, playing, over }
    /// 教學關的步驟
    enum Lesson {
        /// 畫長線擋下它的進攻
        case block
        /// 說明電池是墨水
        case ink
        /// 畫短線當劍打中它
        case strike
        /// 說明護盾
        case shield
        /// 說明目標，倒數後開始正式對局
        case ready
    }
    /// 要請 DeskWorld 顯示的東西
    enum Notice {
        /// 一則通知
        case tip(String)
        /// 電池的位置出現一圈漣漪，請玩家看那裡
        case batteryPulse
    }
    /// 一次進攻用的武器。fists 是空手用腳踢。
    enum Weapon: String { case sword, gun, fists }
    /// 火柴人手上有什麼
    enum Armament: Equatable {
        /// 它原本的武器，種類看 weapon
        case own
        /// 從地上撿來的東西
        case item(UUID)
        case unarmed
    }

    /// 哪些說明已經出現過
    let tips: TipStore

    init(tips: TipStore = TipStore()) {
        self.tips = tips
    }

    private(set) var phase: Phase = .idle
    /// 已經撐過的秒數
    private(set) var elapsed: CGFloat = 0
    /// 剩餘墨水，0...1
    private(set) var ink: CGFloat = 1
    private(set) var intensity: CGFloat = 0
    private(set) var icons: [IconState] = ChallengeGame.freshIcons()
    private(set) var bestScore = UserDefaults.standard.integer(forKey: "bestScore")
    private(set) var lastScore = 0
    /// 最近一場有沒有超過之前的最佳紀錄
    private(set) var isNewRecord = false
    /// 結束畫面已經顯示多久（秒）。超過 0.8 秒才接受「點一下再來一次」。
    private(set) var overTime: CGFloat = 0

    /// 這次進攻用的武器
    private(set) var weapon: Weapon = .sword
    private(set) var armament: Armament = .own
    private(set) var bullets: [Bullet] = []
    private(set) var fragments: [Fragment] = []
    /// 剛開槍時大於 0，畫面用它畫槍口的火光
    private(set) var muzzleFlash: CGFloat = 0
    /// 這是這一場的第幾次進攻
    private(set) var attackCount = 0
    /// 還能用幾次時間暫停。開局 1 次，之後每撐過 chargeInterval 秒多 1 次。
    private(set) var pauseCharges = 1
    /// 目前的等級，從 0 開始
    private(set) var level = 0
    /// 免疫時間內被打到時為 1，之後逐漸回到 0，畫面用它讓護盾閃一下
    private(set) var shieldFlash: CGFloat = 0
    /// 教學關目前的步驟；nil 表示不在教學關
    private(set) var lesson: Lesson?
    /// 要顯示的通知和漣漪。DeskWorld 每格取走。
    var notices: [Notice] = []
    /// 這一格發生的音效。DeskWorld 每格取走。
    var sounds: [Sound] = []

    // 進攻的預告。畫面只在有說明的那一次進攻（isTutorialAttack）畫出來。
    /// 拿劍時要砍的 icon
    private(set) var targetSlot: Int?
    /// 拿劍時身體中心接下來要經過的路線
    private(set) var routeHint: [CGPoint] = []
    /// 拿槍時接下來會往上開槍的 x 範圍
    private(set) var gunLanes: ClosedRange<CGFloat>?

    /// 被打斷或消失的筆跡。DeskWorld 每格取走，畫成淡出效果。
    var brokenStrokes: [[CGPoint]] = []
    /// 測試用：設定後每次進攻都用這種武器
    var forcedWeapon: Weapon?

    // MARK: 可以調整的數值

    /// 墨水全滿可以畫的總長度（點）
    private let inkCapacity: CGFloat = 900
    /// 每秒回充的墨水比例
    private let inkRecharge: CGFloat = 0.04
    /// 第 0 級、沒有怒氣時的跑步速度（點/秒）
    private let runSpeed: CGFloat = 90
    /// 怒氣全滿時所有動作再快多少：加上（這個值 − 1）倍
    private let maxSpeedBoost: CGFloat = 1.5
    /// 每撐過幾秒升一級
    private let levelInterval: CGFloat = 60
    /// 每升一級，所有動作再快多少（倍率直接相加，沒有上限，所以再好的玩家最後也會輸）
    private let speedPerLevel: CGFloat = 0.7
    /// 每升一級，第一跳和每次蹬牆多上升幾點。加到 maxJumpLevel 級為止。
    private let jumpPerLevel: CGFloat = 24
    private let maxJumpLevel = 5
    /// 進攻前停下來預告的秒數。不會隨速度縮短。
    private let windUpTime: CGFloat = 1.0
    /// 這次進攻有說明文字時，預告停久一點讓玩家看完
    private let firstWindUpTime: CGFloat = 2.5
    /// 教學關裡火柴人的速度倍率
    private let lessonSpeed: CGFloat = 0.85
    /// 「擋」這一步被砍掉幾個 icon 就自動通過；一直沒擋到也沒被砍（例如玩家都用打的）則過這麼多秒通過
    private let lessonMaxFailures = 3
    private let blockTimeLimit: CGFloat = 40
    /// 「墨水」和「目標」這兩步各顯示幾秒
    private let lessonReadTime: CGFloat = 3
    /// 「打」這一步：前幾秒它在 dock 上來回走，之後站著不動，再過同樣的時間自動通過
    private let strikePacingTime: CGFloat = 15

    /// 每次蹬牆上升的高度
    private let wallStep: CGFloat = 96
    /// icon 中幾發子彈會爆
    private let iconToughness = 4
    /// 掃射時在每欄 icon 寬度的哪些位置開槍。槍口走不到的位置跳過，所以最外面兩欄通常只有 2 發。
    private let shotFractions: [CGFloat] = [0.2, 0.5, 0.8]
    private let bulletSpeed: CGFloat = 620
    private let fallGravity: CGFloat = 1400
    /// 被方框困住的秒數
    private let trapDuration: CGFloat = 2
    /// 被玩家打中後，幾秒內不會再被打斷。固定不變，畫面上用護盾表示。
    static let knockImmunity: CGFloat = 2.5
    /// 護盾的音效至少隔幾秒
    private let shieldSoundInterval: CGFloat = 0.25
    /// 空手踢一下相當於幾發子彈
    private let kickDamage = 2
    /// 玩家的武器在地上放多久之後，拿著原本武器的火柴人才會考慮去換
    private let swapDelay: CGFloat = 1.5
    /// 每撐過幾秒多一次時間暫停
    private let chargeInterval: CGFloat = 120
    /// 一次時間暫停的長度（秒，真實時間）
    static let pauseDuration: CGFloat = 10
    /// 每次被擋增加的怒氣，以及怒氣每秒消退的量
    private let rageFromBlock: CGFloat = 0.06
    private let rageDecay: CGFloat = 0.03

    // MARK: 內部狀態

    /// 一段弧線移動：從 from 到 to，中間往上抬 lift、往旁邊凸出 bulge
    private struct Arc {
        var from: CGPoint
        var to: CGPoint
        var lift: CGFloat = 0
        var bulge: CGFloat = 0
        var duration: CGFloat
        var facing: CGFloat
        var name: String
        /// true 表示自由落下：越掉越快，而且不會被擋板擋住
        var falls = false
        /// 這段弧線結束時砍或踢的 icon
        var slashSlot: Int?
        /// true 表示空手用腳踢，只造成傷害，不會直接打爆
        var isKick = false

        func point(at t: CGFloat) -> CGPoint {
            let curve = 4 * t * (1 - t)
            let vertical = falls ? t * t : t
            return CGPoint(x: from.x + (to.x - from.x) * t + bulge * curve,
                           y: from.y + (to.y - from.y) * vertical - lift * curve)
        }
    }

    private enum Step {
        /// 停在原地預告
        case windUp(duration: CGFloat)
        case run(toX: CGFloat)
        case arc(Arc)
        /// 邊跑邊往上開槍
        case strafe(toX: CGFloat)
        /// 撿起腳邊的武器
        case pickUp(UUID)
    }

    private enum Condition {
        /// 照著步驟移動
        case moving
        /// 在地上踢擋板
        case hitting(item: UUID, progress: CGFloat, didHit: Bool)
        /// 被打下來，正在往下掉
        case falling(velocity: CGVector)
        /// 落地後暫時不能動
        case stunned(remaining: CGFloat)
        /// 被方框困住
        case trapped(remaining: CGFloat, box: UUID)
    }

    private var rage: CGFloat = 0
    /// 火柴人腳底的螢幕座標
    private var feet: CGPoint = .zero
    private var steps: [Step] = []
    /// 目前這個步驟的進度，0...1
    private var progress: CGFloat = 0
    private var condition: Condition = .moving
    private var clock: CGFloat = 0
    private var knockCooldown: CGFloat = 0
    /// 上一次護盾出聲的時間（clock）。武器停在身上時每格都會打到護盾，隔一段時間才再出聲。
    private var lastShieldSound: CGFloat = -.infinity
    /// 被打下來落地之後要暈幾秒
    private var stunOnLanding: CGFloat = 0.8
    /// 這次暈眩用真實秒數倒數（進階武器打的），不隨等級加速變短
    private var stunRealTime = false
    /// 落地後的暈眩用真實秒數
    private var landingRealTime = false
    /// 已經因為存活時間拿到幾次時間暫停
    private var chargesEarned = 0
    /// 被打中後武器要掉下來。值是武器飛出去的方向。
    private var pendingDrop: CGFloat?
    /// 撿來的武器是哪一種
    private var itemKind: Weapon = .sword
    /// 變成空手之後已經去撿過武器、已經踢過幾次
    private var triedFetch = false
    private var kicksWhileUnarmed = 0
    /// 換拿玩家的武器時，原本的武器收著沒丟。撿來的用壞了直接拿回原本的，不用跑回去撿。
    private var ownStowed = false
    private var strafeDirection: CGFloat = 1
    /// 這一輪掃射還沒開的槍的位置（槍口的 x），依掃射方向排好
    private var strafeShots: [CGFloat] = []
    /// 這一輪掃射開始了沒。開始時先丟掉槍口已經走過的位置。
    private var strafeStarted = false
    /// 擋過子彈的擋板，以及是哪一次進攻的子彈。那一輪掃射結束後消失。
    private var spentBarriers: [UUID: Int] = [:]
    /// 同一種武器已經連續用了幾次
    private var weaponStreak = 0
    /// 有說明文字、要畫出預告的那一次進攻
    private var introAttack: Int?
    /// 教學關這一步已經過了幾秒
    private var lessonTime: CGFloat = 0
    /// 「擋」這一步已經被砍掉幾個 icon
    private var lessonFailures = 0
    /// 教學關裡玩家有沒有真的打中過
    private var struckInLesson = false
    /// 「墨水」這一步已經請玩家看電池幾次
    private var batteryPulses = 0
    /// 教學關裡對玩家剛才那一筆的回應（例如畫太短），顯示到 noteUntil 為止
    private var note: String?
    private var noteUntil: CGFloat = 0

    private let logger = Logger(subsystem: "StickmanDesktop", category: "challenge")

    private static func freshIcons() -> [IconState] {
        AppIcon.grid.enumerated().map { IconState(icon: $1, slot: $0) }
    }

    /// 這次進攻要不要畫出目標框、路線和彈道範圍，並且預告久一點。
    /// 教學關「擋」那一步的每次進攻，以及每種武器在整個 App 裡第一次出現的那次進攻為 true。
    var isTutorialAttack: Bool {
        guard phase == .playing, !isFetching, introAttack == attackCount else { return false }
        return lesson == nil || lesson == .block
    }

    var isTutorial: Bool { lesson != nil }

    /// 教學關這一步的說明
    var lessonText: String? {
        guard phase == .playing, let lesson else { return nil }
        switch lesson {
        case .block:
            return lessonFailures == 0 ? "畫一條長線，擋住紅色虛線" : "在紅色虛線經過的地方畫一條長線"
        case .ink:
            return "畫線會用掉右上角的電池，用掉的會自己充回來"
        case .strike:
            return lessonTime < strikePacingTime ? "畫一條短線當劍，抓起來用力往它身上揮"
                                                 : "它停住了，抓起劍快速揮過它"
        case .shield:
            return "打中了！藍色護盾消失前，再打它也沒用"
        case .ready:
            return "icon 全被打爆就結束，撐越久越好"
        }
    }

    /// 教學關裡對玩家剛才那一筆的回應
    var lessonNote: String? {
        phase == .playing && lesson != nil && clock < noteUntil ? note : nil
    }

    /// 正式對局開始前的倒數
    var lessonCountdown: Int? {
        guard phase == .playing, lesson == .ready else { return nil }
        return max(1, Int((lessonReadTime - lessonTime).rounded(.up)))
    }

    /// 畫面要不要畫出火柴人原本的武器
    var holdsOwnWeapon: Bool { armament == .own }

    /// 正要去撿地上的武器
    private var isFetching: Bool {
        steps.contains { if case .pickUp = $0 { return true } else { return false } }
    }

    // MARK: 開始和結束

    func start(feet: CGPoint) {
        phase = .playing
        elapsed = 0
        ink = 1
        rage = 0
        intensity = 0
        overTime = 0
        icons = Self.freshIcons()
        brokenStrokes = []
        bullets = []
        fragments = []
        spentBarriers = [:]
        attackCount = 0
        weaponStreak = 0
        knockCooldown = 0
        stunRealTime = false
        landingRealTime = false
        level = 0
        shieldFlash = 0
        lastShieldSound = -.infinity
        stunOnLanding = 0.8
        pauseCharges = 1
        chargesEarned = 0
        introAttack = nil
        lesson = nil
        lessonTime = 0
        lessonFailures = 0
        struckInLesson = false
        batteryPulses = 0
        note = nil
        noteUntil = 0
        weapon = .sword
        armament = .own
        pendingDrop = nil
        triedFetch = false
        kicksWhileUnarmed = 0
        ownStowed = false
        self.feet = feet
        interrupt()
        condition = .moving
        logger.info("start")
    }

    /// 開始教學關。和正式對局一樣從 dock 開始，只是先走一遍教學的步驟。
    func startTutorial(feet: CGPoint) {
        start(feet: feet)
        lesson = .block
        logger.info("tutorial start")
    }

    /// 略過教學，直接開始正式對局。沒教到的說明之後照常在第一次遇到時出現。
    func skipTutorial(groundY: CGFloat) {
        guard lesson != nil else { return }
        tips.finishTutorial()
        logger.info("tutorial skipped")
        start(feet: CGPoint(x: feet.x, y: groundY))
    }

    /// 沙盒裡每格呼叫：對抗沒有在進行，只讓 icon 的晃動之類的效果繼續走
    func updateIdle(dt: CGFloat) {
        clock += dt
        stepEffects(dt: dt)
    }

    /// 讓一個 icon 晃一下：沙盒裡火柴人按它的時候，或玩家點了沒有作用的 icon。
    /// amount 是一開始的幅度（點），每秒減少 12。
    func nudgeIcon(slot: Int, amount: CGFloat = 4) {
        if let index = icons.firstIndex(where: { $0.slot == slot && $0.isAlive }) {
            icons[index].shakeAmount = amount
        }
    }

    /// 回到沙盒：icon 全部放回去
    func stop() {
        phase = .idle
        lesson = nil
        notices = []
        sounds = []
        intensity = 0
        icons = Self.freshIcons()
        bullets = []
        fragments = []
        armament = .own
        ownStowed = false
        pendingDrop = nil
        interrupt()
        condition = .moving
    }

    private func finish() {
        phase = .over
        lastScore = Int(elapsed)
        isNewRecord = lastScore > bestScore
        if lastScore > bestScore {
            bestScore = lastScore
            UserDefaults.standard.set(bestScore, forKey: "bestScore")
        }
        sounds.append(isNewRecord ? .newRecord : .gameOver)
        bullets = []
        interrupt()
        condition = .moving
        logger.info("gameover score=\(self.lastScore) best=\(self.bestScore)")
    }

    /// 打斷目前的進攻：丟掉排好的步驟和預告
    private func interrupt() {
        steps = []
        progress = 0
        targetSlot = nil
        routeHint = []
        gunLanes = nil
    }

    // MARK: 墨水和畫出來的東西

    /// 畫線時每多畫一段就扣墨水。墨水不夠時回傳 false，那一段不會被畫出來。
    func spendInk(forDistance distance: CGFloat) -> Bool {
        guard phase == .playing else { return false }
        let cost = distance / inkCapacity
        guard ink >= cost else { return false }
        ink -= cost
        return true
    }

    /// 把畫完的一筆變成對抗模式的物件。辨識不出來時回傳 nil。
    func makeItem(points: [CGPoint], kind: StrokeKind) -> DeskItem? {
        guard phase == .playing else { return nil }
        guard var item = DeskItem(points: points, kind: kind, forChallenge: true) else {
            respond(toDrawn: nil)
            return nil
        }
        respond(toDrawn: item.shape)

        if case .box(let width, let height) = item.shape, !isTrapped {
            let body = bodyCenter
            if abs(body.x - item.position.x) < width / 2 + 6, abs(body.y - item.position.y) < height / 2 + 10 {
                // 方框框住了火柴人：方框停在原地，火柴人被困住
                item.isResting = true
                item.isDone = true
                condition = .trapped(remaining: trapDuration, box: item.id)
                interrupt()
                rage = min(1, rage + rageFromBlock)
                sounds.append(.trap)
                logger.info("trapped")
            }
        }
        return item
    }

    private var isTrapped: Bool {
        if case .trapped = condition { return true }
        return false
    }

    /// 正在困住火柴人的方框。它不能被抓走，也不會被清掉。
    var trapBoxID: UUID? {
        if case .trapped(_, let box) = condition { return box }
        return nil
    }

    /// 用掉一次時間暫停。沒有次數或不在對局中時回傳 false。
    func usePauseCharge() -> Bool {
        guard phase == .playing, lesson == nil, pauseCharges > 0 else { return false }
        // 自己找到暫停的玩家不需要再看說明
        _ = tips.claim(.pause)
        pauseCharges -= 1
        logger.info("pause used left=\(self.pauseCharges)")
        return true
    }

    /// 被玩家的武器打中：打斷這次進攻，在地上就暈一下，在空中就掉下來。
    /// 正在掉落、暈眩、被困，或剛被打過還在免疫時間內時無效，回傳 false。
    /// - Parameters:
    ///   - stun: 在地上暈幾秒。進階武器比較久。
    ///   - force: true 時不管免疫時間，暈眩或掉落中也有效（炸彈）。被方框困住時仍然無效。
    ///   - realTime: true 時暈眩用真實秒數倒數，不隨等級加速變短（進階武器）
    func knock(direction: CGFloat, groundY: CGFloat, stun: CGFloat = 1.0, force: Bool = false,
               realTime: Bool = false) -> Bool {
        guard phase == .playing else { return false }
        guard force || knockCooldown <= 0 else {
            // 打在護盾上
            shieldFlash = 1
            if clock - lastShieldSound >= shieldSoundInterval {
                lastShieldSound = clock
                sounds.append(.shieldBounce)
            }
            if lesson == nil, tips.claim(.shield) { notices.append(.tip(TipStore.Tip.shield.text)) }
            return false
        }
        switch condition {
        case .moving, .hitting:
            break
        case .stunned(let remaining):
            guard force else { return false }
            condition = .stunned(remaining: max(remaining, stun))
            stunRealTime = stunRealTime || realTime
            logger.info("knocked while stunned")
            return true
        case .falling:
            guard force else { return false }
            stunOnLanding = max(stunOnLanding, stun)
            landingRealTime = landingRealTime || realTime
            logger.info("knocked while falling")
            return true
        case .trapped:
            return false
        }
        rage = min(1, rage + rageFromBlock)
        interrupt()
        if feet.y >= groundY - 1 {
            condition = .stunned(remaining: stun)
            stunRealTime = realTime
        } else {
            condition = .falling(velocity: CGVector(dx: direction * 90, dy: -60))
            stunOnLanding = max(0.8, stun - 0.2)
            landingRealTime = realTime
        }
        knockCooldown = Self.knockImmunity
        // 打中的那一下武器還在身上，接下來幾格會打到剛出現的護盾。那不算打在護盾上，不出聲。
        lastShieldSound = clock
        pendingDrop = direction
        logger.info("knocked")
        if lesson == .strike {
            struckInLesson = true
            setLesson(.shield)
        }
        return true
    }

    /// 機槍的子彈打中暈眩中的火柴人：暈眩延長一點，最多延長到 1.5 秒
    func suppress(_ seconds: CGFloat) {
        guard phase == .playing, case .stunned(let remaining) = condition else { return }
        condition = .stunned(remaining: max(remaining, min(remaining + seconds, 1.5)))
    }

    /// 免疫時間還剩多少，0...1。大於 0 時畫面要畫護盾。
    var shield: CGFloat {
        phase == .playing ? max(0, min(1, knockCooldown / Self.knockImmunity)) : 0
    }

    private var bodyCenter: CGPoint { CGPoint(x: feet.x, y: feet.y - 32) }

    // MARK: 每格更新

    func update(dt: CGFloat, stickman: StickmanModel, items: inout [DeskItem], layout: DeskLayout) {
        clock += dt
        stepEffects(dt: dt)

        switch phase {
        case .idle:
            return
        case .over:
            // 結束後火柴人落回 dock 上舉手
            overTime += dt
            feet.y = min(layout.groundY, feet.y + 700 * dt)
            stickman.setAction(.cheer(time: clock))
        case .playing:
            ink = min(1, ink + inkRecharge * dt)
            knockCooldown = max(0, knockCooldown - dt)
            var speed = lessonSpeed
            if lesson != nil {
                // 教學關：秒數不前進，不升級，沒有怒氣，它的武器也不會被打掉
                rage = 0
                intensity = 0
                pendingDrop = nil
                stepLesson(dt: dt, items: &items, layout: layout)
            } else {
                elapsed += dt
                rage = max(0, rage - rageDecay * dt)
                let reached = Int(elapsed / levelInterval)
                if reached != level {
                    level = reached
                    logger.info("level \(self.level)")
                }
                intensity = min(1, rage + min(0.7, 0.2 * CGFloat(level)))
                speed = 1 + speedPerLevel * CGFloat(level) + (maxSpeedBoost - 1) * rage

                let earned = Int(elapsed / chargeInterval)
                if earned > chargesEarned {
                    pauseCharges += earned - chargesEarned
                    chargesEarned = earned
                    logger.info("pause earned total=\(self.pauseCharges)")
                }
                // 玩了一陣子還沒用過暫停：說明一次
                if elapsed >= 20, pauseCharges > 0, tips.claim(.pause) {
                    notices.append(.tip(TipStore.Tip.pause.text))
                }
            }

            tidy(&items, dt: dt)
            if let direction = pendingDrop {
                pendingDrop = nil
                dropWeapon(direction: direction, fling: true, items: &items)
            }
            advance(dt: dt, speed: speed, stickman: stickman, items: &items, layout: layout)
            if phase == .playing { stepBullets(dt: dt, items: &items, layout: layout) }
            if phase == .playing { updateHints(layout: layout) }
        }

        stickman.anger = phase == .playing ? intensity : 0
        switch armament {
        case .own: stickman.isHoldingSword = weapon == .sword
        case .item: stickman.isHoldingSword = itemKind == .sword
        case .unarmed: stickman.isHoldingSword = false
        }
        stickman.place(x: feet.x, elevation: layout.groundY - feet.y)
        attachHeldItem(stickman: stickman, items: &items, layout: layout)
    }

    private func advance(dt: CGFloat, speed: CGFloat, stickman: StickmanModel,
                         items: inout [DeskItem], layout: DeskLayout) {
        let ground = layout.groundY

        switch condition {
        case .trapped(let remaining, let boxID):
            stickman.setAction(.trapped(time: clock))
            if remaining - dt > 0 {
                condition = .trapped(remaining: remaining - dt, box: boxID)
                return
            }
            if let index = items.firstIndex(where: { $0.id == boxID }) {
                brokenStrokes.append(items[index].worldPoints)
                items.remove(at: index)
            }
            // 在半空中被困住的話，放出來之後往下掉
            condition = feet.y < ground - 1 ? .falling(velocity: .zero) : .moving

        case .stunned(let remaining):
            stickman.setAction(.stunned)
            let left = remaining - dt * (stunRealTime ? 1 : speed)
            condition = left > 0 ? .stunned(remaining: left) : .moving

        case .falling(var velocity):
            stickman.setAction(.fall(time: clock))
            velocity.dy += fallGravity * dt
            feet.y += velocity.dy * dt
            // 掉在 dock 兩端的圓角上方時，越接近地面越往內移，落地時站在平的部分
            let reach = layout.fallRange(height: max(0, ground - feet.y), outer: 16...(layout.size.width - 16),
                                         inner: layout.walkRange)
            feet.x = min(max(feet.x + velocity.dx * dt, reach.lowerBound), reach.upperBound)
            if feet.y >= ground {
                feet.y = ground
                condition = .stunned(remaining: stunOnLanding)
                stunRealTime = landingRealTime
                stunOnLanding = 0.8
                landingRealTime = false
                logger.info("land")
            } else {
                condition = .falling(velocity: velocity)
            }

        case .hitting(let id, let previous, let didHit):
            guard items.contains(where: { $0.id == id }) else {
                condition = .moving
                return
            }
            let next = previous + dt * speed / 0.5
            stickman.setAction(.kick(progress: min(next, 1)))
            var hit = didHit
            if next >= 0.45, !didHit {
                breakBarrier(id, items: &items)
                sounds.append(.block)
                hit = true
            }
            condition = next >= 1 ? .moving : .hitting(item: id, progress: next, didHit: hit)

        case .moving:
            // 要砍的 icon 已經不在了（例如被上一輪還在飛的子彈打爆）：放棄這次進攻。
            // 在半空中就先落回地面，再選新的目標。
            if let slot = pendingSlashSlot, !icons.contains(where: { $0.slot == slot && $0.isAlive }) {
                let airborne = feet.y < ground - 1
                interrupt()
                if airborne {
                    let outward: CGFloat = feet.x < layout.size.width / 2 ? 1 : -1
                    let floor = layout.walkRange
                    let landing = CGPoint(x: min(max(feet.x + outward * 20, floor.lowerBound), floor.upperBound), y: ground)
                    steps = [.arc(Arc(from: feet, to: landing,
                                      duration: max(0.25, sqrt(2 * (ground - feet.y) / fallGravity)),
                                      facing: outward, name: "drop", falls: true))]
                }
                logger.info("target gone slot=\(slot)")
            }
            if steps.isEmpty {
                if lesson != nil {
                    planLesson(layout: layout)
                } else {
                    planAttack(layout: layout, items: &items)
                }
                progress = 0
            }
            guard let step = steps.first else { return }

            switch step {
            case .windUp(let duration):
                progress += dt / duration
                switch weapon {
                case .sword, .fists:
                    stickman.setAction(.none)
                    if let targetSlot {
                        // 看著要砍的 icon
                        let frame = layout.iconFrame(slot: targetSlot)
                        stickman.face(toward: frame.midX)
                        stickman.watch(CGPoint(x: frame.midX, y: frame.midY))
                    }
                case .gun:
                    stickman.face(direction: strafeDirection)
                    stickman.setAction(.aim)
                }
                if progress >= 1 {
                    steps.removeFirst()
                    progress = 0
                }

            case .run(let toX):
                stickman.setAction(.none)
                if runStep(toward: toX, speed: runSpeed * speed, dt: dt, stickman: stickman, items: items) {
                    steps.removeFirst()
                    progress = 0
                }

            case .strafe(let toX):
                stickman.setAction(.aim)
                if !strafeStarted {
                    strafeStarted = true
                    let muzzleX = muzzlePoint(stickman: stickman, layout: layout).x
                    strafeShots.removeAll { ($0 - muzzleX) * strafeDirection < 0 }
                }
                let arrived = runStep(toward: toX, speed: runSpeed * 0.85 * speed, dt: dt,
                                      stickman: stickman, items: items)
                // 槍口走到排好的位置就開槍，每欄開幾發不受每一幀走多遠影響
                let muzzleX = muzzlePoint(stickman: stickman, layout: layout).x
                if let next = strafeShots.first, (muzzleX - next) * strafeDirection >= 0 {
                    strafeShots.removeAll { ($0 - muzzleX) * strafeDirection <= 0 }
                    fire(stickman: stickman, layout: layout)
                }
                // 前面已經沒有 icon 可以打：提早結束這一輪
                let anyAhead = icons.contains { icon in
                    guard icon.isAlive else { return false }
                    let frame = layout.iconFrame(slot: icon.slot)
                    return strafeDirection > 0 ? frame.maxX + 16 >= feet.x : frame.minX - 16 <= feet.x
                }
                if arrived || !anyAhead {
                    steps.removeFirst()
                    progress = 0
                    logger.info("strafe done")
                    // 撿來的槍掃完一輪就沒子彈了
                    wearHeldItem(&items)
                }

            case .pickUp(let id):
                steps.removeFirst()
                progress = 0
                if let index = items.firstIndex(where: { $0.id == id && $0.holder == .none && $0.isResting }),
                   abs(items[index].position.x - feet.x) < 40 {
                    if items[index].isStickmanOwn {
                        // 撿回自己掉的武器：恢復成原本的武器，不會用壞
                        items.remove(at: index)
                        armament = .own
                        sounds.append(.weaponPickUp)
                        logger.info("picked up own weapon")
                    } else {
                        items[index].holder = .stickman
                        if case .gun = items[index].shape { itemKind = .gun } else { itemKind = .sword }
                        armament = .item(id)
                        sounds.append(.weaponPickUp)
                        logger.info("picked up \(self.itemKind.rawValue, privacy: .public)")
                    }
                } else {
                    // 被玩家先拿走了
                    logger.info("fetch failed")
                }

            case .arc(let arc):
                let previous = feet
                progress += dt * speed / arc.duration
                let t = min(progress, 1)
                feet = arc.point(at: t)
                stickman.face(direction: arc.facing)
                if arc.isKick {
                    stickman.setAction(.kick(progress: t))
                } else {
                    stickman.setAction(arc.slashSlot == nil ? .jump(progress: t) : .slash(progress: t))
                }

                if !arc.falls, let id = barrierHit(from: previous, to: feet, items: items) {
                    // 撞到擋板：擋板斷掉，火柴人往後彈開，掉回 dock
                    logger.info("blocked during \(arc.name, privacy: .public)")
                    if lesson == .block { setLesson(.ink) }
                    breakBarrier(id, items: &items)
                    sounds.append(.block)
                    rage = min(1, rage + rageFromBlock)
                    feet = previous
                    interrupt()
                    condition = .falling(velocity: CGVector(dx: -arc.facing * 70, dy: -90))
                    return
                }
                if t >= 1 {
                    steps.removeFirst()
                    progress = 0
                    logger.info("\(arc.name, privacy: .public) done")
                    if let slot = arc.slashSlot {
                        if arc.isKick {
                            kick(slot: slot, layout: layout)
                        } else {
                            burst(slot: slot, by: "sword", layout: layout)
                            // 撿來的劍每砍一次少一點耐久度
                            wearHeldItem(&items)
                        }
                    }
                }
            }
        }
    }

    /// 在 dock 上往 toX 跑一格。撞到擋板時停下來踢。回傳 true 表示已經到達。
    private func runStep(toward toX: CGFloat, speed: CGFloat, dt: CGFloat,
                         stickman: StickmanModel, items: [DeskItem]) -> Bool {
        let distance = toX - feet.x
        if abs(distance) < 3 { return true }
        let direction: CGFloat = distance > 0 ? 1 : -1
        let previous = feet
        feet.x += direction * min(abs(distance), speed * dt)
        stickman.run(direction: direction, speed: speed, dt: dt)
        if let id = barrierHit(from: previous, to: feet, items: items) {
            feet = previous
            condition = .hitting(item: id, progress: 0, didHit: false)
            logger.info("blocked on ground")
            if lesson == .block { setLesson(.ink) }
        }
        return false
    }

    // MARK: 進攻規劃

    /// 從 dock 開始下一個行動。
    /// - 拿著原本的武器：隨機選劍或槍進攻。地上有放了一陣子的武器時，有一半機率收起手上的去換。
    /// - 拿著撿來的武器：用它進攻，不預告。
    /// - 空手：先去撿地上最近的武器；沒得撿或沒撿到就上去踢一次 icon；踢完還是空手才拿回原本的武器。
    private func planAttack(layout: DeskLayout, items: inout [DeskItem]) {
        guard icons.contains(where: \.isAlive) else {
            finish()
            return
        }
        if feet.y < layout.groundY - 1 {
            condition = .falling(velocity: .zero)
            return
        }

        switch armament {
        case .unarmed:
            if !triedFetch, let target = looseWeapon(in: items, restedFor: 0) {
                triedFetch = true
                steps = [.run(toX: target.position.x), .pickUp(target.id)]
                logger.info("fetch")
                return
            }
            if kicksWhileUnarmed == 0 {
                kicksWhileUnarmed = 1
                beginAttack(with: .fists)
                planSword(layout: layout, kick: true)
                return
            }
            armament = .own
            logger.info("rearm")
        case .item:
            beginAttack(with: itemKind)
            if itemKind == .gun {
                planStrafe(layout: layout)
            } else {
                planSword(layout: layout, kick: false)
            }
            return
        case .own:
            if forcedWeapon == nil, let target = looseWeapon(in: items, restedFor: swapDelay), Bool.random() {
                // 收起手上的武器，去撿玩家留在地上的。沒撿到就繼續用原本的。
                ownStowed = true
                steps = [.run(toX: target.position.x), .pickUp(target.id)]
                logger.info("swap")
                return
            }
        }

        // 原本的武器：隨機選劍或槍，同一種最多連續兩次
        var next: Weapon = Bool.random() ? .sword : .gun
        if weaponStreak >= 2, next == weapon { next = weapon == .sword ? .gun : .sword }
        if let forcedWeapon { next = forcedWeapon }
        weaponStreak = next == weapon ? weaponStreak + 1 : 1
        beginAttack(with: next)

        switch weapon {
        case .sword, .fists: planSword(layout: layout, kick: false)
        case .gun: planStrafe(layout: layout)
        }
    }

    private func beginAttack(with kind: Weapon) {
        weapon = kind
        attackCount += 1
        if lesson != nil {
            // 教學關的每次進攻都畫出預告
            introAttack = attackCount
            return
        }
        // 拿著玩家的武器時不預告，玩家沒有時間看說明，留到它用自己的武器時再說
        if case .item = armament { return }
        let tip: TipStore.Tip
        switch kind {
        case .sword: tip = .sword
        case .gun: tip = .gun
        case .fists: tip = .fists
        }
        if tips.claim(tip) {
            introAttack = attackCount
            notices.append(.tip(tip.text))
        }
    }

    // MARK: 教學關

    private func setLesson(_ next: Lesson) {
        lesson = next
        lessonTime = 0
        note = nil
        logger.info("lesson \(String(describing: next), privacy: .public)")
    }

    private func setNote(_ text: String) {
        note = text
        noteUntil = clock + 2.5
    }

    /// 教學關裡，玩家畫的東西不是這一步要的形狀時告訴他。shape 為 nil 表示辨識不出來。
    private func respond(toDrawn shape: DeskItem.Shape?) {
        switch lesson {
        case .block:
            switch shape {
            case .barrier: break
            case .sword: setNote("太短了，會變成劍。畫長一點")
            default: setNote("這一步要畫一條長的直線")
            }
        case .strike:
            switch shape {
            case .sword: break
            case .barrier: setNote("太長了，會變成擋板。畫短一點")
            default: setNote("這一步要畫一條短的直線")
            }
        default:
            break
        }
    }

    /// 玩家抓著東西碰到火柴人，但揮得不夠快
    func noteSlowSwing() {
        if lesson == .strike { setNote("揮快一點才算打中") }
    }

    private func stepLesson(dt: CGFloat, items: inout [DeskItem], layout: DeskLayout) {
        guard let lesson else { return }
        lessonTime += dt
        switch lesson {
        case .block:
            // 擋下來會在撞到擋板的地方換到下一步；這裡處理一直擋不到的情況
            if lessonFailures >= lessonMaxFailures || lessonTime >= blockTimeLimit { setLesson(.ink) }
        case .ink:
            if batteryPulses == 0 || (batteryPulses == 1 && lessonTime >= 1.2) {
                batteryPulses += 1
                notices.append(.batteryPulse)
            }
            if lessonTime >= lessonReadTime { setLesson(.strike) }
        case .strike:
            if lessonTime >= strikePacingTime * 2 { setLesson(.ready) }
        case .shield:
            if knockCooldown <= 0 { setLesson(.ready) }
        case .ready:
            guard lessonTime >= lessonReadTime else { return }
            // 教學結束：畫過的東西清掉，開始正式對局
            tips.finishTutorial()
            _ = tips.claim(.sword)
            if struckInLesson { _ = tips.claim(.shield) }
            for item in items { brokenStrokes.append(contentsOf: item.worldStrokes.map(\.points)) }
            items.removeAll()
            logger.info("tutorial done struck=\(self.struckInLesson)")
            start(feet: CGPoint(x: feet.x, y: layout.groundY))
        }
    }

    /// 教學關裡火柴人接下來做什麼
    private func planLesson(layout: DeskLayout) {
        if feet.y < layout.groundY - 1 {
            condition = .falling(velocity: .zero)
            return
        }
        // 被砍掉的 icon 放回去
        if icons.contains(where: { !$0.isAlive }) { icons = Self.freshIcons() }

        switch lesson {
        case .block:
            beginAttack(with: .sword)
            planSword(layout: layout, kick: false)
        case .strike where lessonTime < strikePacingTime:
            // 在 dock 上來回走，讓玩家練習打會動的目標
            let range = layout.walkRange
            let left = range.lowerBound + 30
            let right = range.upperBound - 30
            steps = [.run(toX: feet.x < (left + right) / 2 ? right : left)]
        default:
            // 站著不動
            steps = [.windUp(duration: 0.25)]
        }
    }

    // MARK: 武器

    /// 地上最近的一把可以撿的劍或槍，至少已經在地上放了 seconds 秒
    private func looseWeapon(in items: [DeskItem], restedFor seconds: CGFloat) -> DeskItem? {
        items.filter { item in
            guard item.holder == .none, item.isResting, item.restingTime >= seconds else { return false }
            switch item.shape {
            case .sword, .gun: return true
            case .ball, .box, .ink, .barrier: return false
            }
        }
        .min { abs($0.position.x - feet.x) < abs($1.position.x - feet.x) }
    }

    /// 手上的武器掉到地上，變成空手。
    /// 原本的武器會變成一個場上的物件，玩家可以抓起來用。
    /// - Parameter fling: true 表示被打飛，false 表示自己丟在腳邊
    private func dropWeapon(direction: CGFloat, fling: Bool, items: inout [DeskItem]) {
        let hand = CGPoint(x: feet.x, y: feet.y - 44)
        var dropped: Int?
        switch armament {
        case .unarmed:
            return
        case .item(let id):
            dropped = items.firstIndex { $0.id == id }
        case .own:
            if let item = DeskItem.stickmanWeapon(gun: weapon == .gun, at: hand) {
                items.append(item)
                dropped = items.count - 1
            }
        }
        if let dropped {
            items[dropped].holder = .none
            items[dropped].isResting = false
            items[dropped].isThreat = false
            items[dropped].restingTime = 0
            items[dropped].velocity = fling ? CGVector(dx: direction * 170, dy: -260)
                                            : CGVector(dx: direction * 40, dy: -120)
        }
        disarm()
        logger.info("weapon dropped")
    }

    private func disarm() {
        armament = .unarmed
        ownStowed = false
        triedFetch = false
        kicksWhileUnarmed = 0
    }

    /// 撿來的武器用過一次：劍少一半的耐久度（所以最多砍兩下），槍直接用完。
    /// 用完就消失，火柴人變成空手。
    private func wearHeldItem(_ items: inout [DeskItem]) {
        guard case .item(let id) = armament,
              let index = items.firstIndex(where: { $0.id == id }) else { return }
        if case .sword = items[index].shape {
            guard items[index].maxHitPoints > 0 else { return }
            items[index].hitPoints -= (items[index].maxHitPoints + 1) / 2
            guard items[index].hitPoints <= 0 else { return }
            // 只有劍算用壞。槍是沒子彈了，不出聲。
            sounds.append(.weaponBreak)
        }
        brokenStrokes.append(contentsOf: items[index].worldStrokes.map(\.points))
        items.remove(at: index)
        if ownStowed {
            // 原本的武器收著：直接拿回來
            ownStowed = false
            armament = .own
            logger.info("held weapon used up, back to own")
        } else {
            disarm()
            logger.info("held weapon used up")
        }
    }

    /// 把撿來的武器接在前手上，方向沿著前臂
    private func attachHeldItem(stickman: StickmanModel, items: inout [DeskItem], layout: DeskLayout) {
        guard case .item(let id) = armament else { return }
        guard let index = items.firstIndex(where: { $0.id == id }) else {
            disarm()
            return
        }
        let skeleton = stickman.skeleton(groundY: layout.groundY)
        let hand = skeleton.frontHand
        let dx = hand.x - skeleton.frontElbow.x
        let dy = hand.y - skeleton.frontElbow.y
        let norm = max(hypot(dx, dy), 0.001)
        let angle = atan2(dy, dx)
        switch items[index].shape {
        case .sword(let length):
            // 握柄在筆畫起點，所以劍的中心在手往外半個劍長的位置
            items[index].position = CGPoint(x: hand.x + dx / norm * length / 2, y: hand.y + dy / norm * length / 2)
        case .gun(let width, _):
            // 槍管的後端在手上
            let rear = DeskItem.rotate(CGPoint(x: -width / 2, y: items[index].muzzleLocal.y), by: angle)
            items[index].position = CGPoint(x: hand.x - rear.x, y: hand.y - rear.y)
        case .ball, .box, .ink, .barrier:
            break
        }
        items[index].rotation = angle
        items[index].velocity = .zero
    }

    private var currentWindUp: CGFloat {
        introAttack == attackCount ? firstWindUpTime : windUpTime
    }

    /// 進攻前的預告。拿著玩家畫的武器時不預告，直接進攻，
    /// 所以把武器留在地上讓它撿走，對玩家是風險。
    private var windUpSteps: [Step] {
        if case .item = armament { return [] }
        return [.windUp(duration: currentWindUp)]
    }

    /// 劍：從最低一排隨機選一個 icon，蹬牆上去砍爆它再落回 dock。
    /// kick 為 true 時是空手，路線一樣，最後改成用腳踢。
    private func planSword(layout: DeskLayout, kick: Bool) {
        let ground = layout.groundY
        let alive = icons.filter(\.isAlive)
        let lowestRow = alive.map { $0.slot / DeskLayout.columns }.max() ?? 0
        guard let target = alive.filter({ $0.slot / DeskLayout.columns == lowestRow }).randomElement() else { return }
        let frame = layout.iconFrame(slot: target.slot)
        targetSlot = target.slot

        // 選離目標比較近的那一側螢幕邊緣當牆
        let useLeftWall = frame.midX < layout.size.width / 2
        let wallX: CGFloat = useLeftWall ? 16 : layout.size.width - 16
        let outward: CGFloat = useLeftWall ? 1 : -1
        // 起跳的位置離牆 30 點，但要站在 dock 上緣平的部分
        let floor = layout.walkRange
        let runX = min(max(wallX + outward * 30, floor.lowerBound), floor.upperBound)

        // 砍的位置：icon 靠牆那一側的外緣，身體中心和 icon 中心同高
        let strike = CGPoint(x: frame.midX - outward * (frame.width / 2 + 4), y: frame.midY + 32)

        // 牆上的落點：第一跳 105 點高，之後每次蹬牆上升 wallStep，最後一個落點比砍的位置高 40 點。
        // 等級越高跳得越高，所以蹬牆的次數越少。
        let boost = jumpPerLevel * CGFloat(min(level, maxJumpLevel))
        let topY = strike.y - 40
        var heights: [CGFloat] = []
        var y = ground - 105 - boost
        while y > topY + 20 {
            heights.append(y)
            y -= wallStep + boost
        }
        heights.append(topY)

        var route: [Step] = windUpSteps + [.run(toX: runX)]
        var position = CGPoint(x: runX, y: ground)
        for (index, height) in heights.enumerated() {
            let contact = CGPoint(x: wallX, y: height)
            if index == 0 {
                route.append(.arc(Arc(from: position, to: contact, lift: 18, duration: 0.42,
                                      facing: -outward, name: "jump to wall")))
            } else {
                // 蹬牆：離開牆面往外凸出 34 點再回到牆上更高的位置
                route.append(.arc(Arc(from: position, to: contact, bulge: outward * 34,
                                      duration: 0.38, facing: -outward, name: "wallkick")))
            }
            position = contact
        }

        let reach = abs(strike.x - position.x)
        route.append(.arc(Arc(from: position, to: strike, lift: 24 + 0.08 * reach,
                              duration: 0.4 + reach / 420, facing: outward,
                              name: kick ? "kick" : "slash", slashSlot: target.slot, isKick: kick)))

        let landing = CGPoint(x: min(max(strike.x + outward * 14, floor.lowerBound), floor.upperBound), y: ground)
        route.append(.arc(Arc(from: strike, to: landing,
                              duration: max(0.25, sqrt(2 * (ground - strike.y) / fallGravity)),
                              facing: outward, name: "drop", falls: true)))
        steps = route
        logger.info("attack \(self.attackCount) weapon=\(self.weapon.rawValue, privacy: .public) slot=\(target.slot) wall=\(useLeftWall ? "left" : "right", privacy: .public) wallkicks=\(heights.count - 1)")
    }

    /// 槍：跑到 dock 比較近的一端，預告之後邊跑邊開槍到另一端
    private func planStrafe(layout: DeskLayout) {
        // 只掃過還有 icon 的那幾行
        let frames = icons.filter(\.isAlive).map { layout.iconFrame(slot: $0.slot) }
        let floor = layout.walkRange
        let left = max(floor.lowerBound, (frames.map(\.minX).min() ?? floor.lowerBound) - 16)
        let right = min(floor.upperBound, (frames.map(\.maxX).max() ?? floor.upperBound) + 16)
        let startX = abs(feet.x - left) <= abs(feet.x - right) ? left : right
        let endX = startX == left ? right : left
        strafeDirection = endX > startX ? 1 : -1
        let columns = Set(frames.map(\.minX)).sorted()
        let width = frames.first?.width ?? 0
        strafeShots = columns.flatMap { minX in shotFractions.map { minX + width * $0 } }
        if strafeDirection < 0 { strafeShots.reverse() }
        strafeStarted = false
        steps = [.run(toX: startX)] + windUpSteps + [.strafe(toX: endX)]
        logger.info("attack \(self.attackCount) weapon=gun from=\(Int(startX)) to=\(Int(endX))")
    }

    /// 算出給玩家看的預告：劍的路線，或槍接下來會掃過的範圍
    private func updateHints(layout: DeskLayout) {
        var route: [CGPoint] = []
        var lanes: ClosedRange<CGFloat>?
        guard case .moving = condition, !steps.isEmpty, !isFetching else {
            routeHint = []
            gunLanes = nil
            return
        }

        switch weapon {
        case .sword, .fists:
            route.append(bodyCenter)
            for (index, step) in steps.enumerated() {
                switch step {
                case .run(let toX):
                    route.append(CGPoint(x: toX, y: layout.groundY - 32))
                case .arc(let arc) where !arc.falls:
                    let start = index == 0 ? min(progress, 1) : 0
                    for sample in 1...8 {
                        let point = arc.point(at: start + (1 - start) * CGFloat(sample) / 8)
                        route.append(CGPoint(x: point.x, y: point.y - 32))
                    }
                case .arc, .windUp, .strafe, .pickUp:
                    break
                }
            }
            // 只剩落下的時候不用再顯示
            if route.count < 2 { route = [] }

        case .gun:
            var from = feet.x
            for step in steps {
                if case .run(let toX) = step { from = toX }
                if case .strafe(let toX) = step { lanes = min(from, toX)...max(from, toX) }
            }
        }
        routeHint = route
        gunLanes = lanes
    }

    // MARK: 子彈和 icon

    /// 槍口位置，和畫面一致：前手沿著前臂方向往外 13 點
    private func muzzlePoint(stickman: StickmanModel, layout: DeskLayout) -> CGPoint {
        stickman.place(x: feet.x, elevation: layout.groundY - feet.y)
        let skeleton = stickman.skeleton(groundY: layout.groundY)
        let dx = skeleton.frontHand.x - skeleton.frontElbow.x
        let dy = skeleton.frontHand.y - skeleton.frontElbow.y
        let norm = max(hypot(dx, dy), 0.001)
        return CGPoint(x: skeleton.frontHand.x + dx / norm * 13, y: skeleton.frontHand.y + dy / norm * 13)
    }

    private func fire(stickman: StickmanModel, layout: DeskLayout) {
        let muzzle = muzzlePoint(stickman: stickman, layout: layout)
        // 正上方沒有 icon 就不開槍。槍口要在 icon 範圍內，子彈往上才打得到，不會從旁邊飛過去。
        let hasTarget = icons.contains { icon in
            guard icon.isAlive else { return false }
            let frame = layout.iconFrame(slot: icon.slot)
            return muzzle.x >= frame.minX && muzzle.x <= frame.maxX
        }
        guard hasTarget else { return }
        bullets.append(Bullet(position: muzzle, velocity: CGVector(dx: 0, dy: -bulletSpeed), attack: attackCount))
        muzzleFlash = 0.06
        sounds.append(.gunshot)
    }

    /// 這次進攻預定要砍的 icon
    private var pendingSlashSlot: Int? {
        for step in steps {
            if case .arc(let arc) = step, let slot = arc.slashSlot { return slot }
        }
        return nil
    }

    private var isStrafing: Bool {
        steps.contains { if case .strafe = $0 { return true } else { return false } }
    }

    private func stepBullets(dt: CGFloat, items: inout [DeskItem], layout: DeskLayout) {
        var kept: [Bullet] = []
        for var bullet in bullets {
            let previous = bullet.position
            bullet.position.x += bullet.velocity.dx * dt
            bullet.position.y += bullet.velocity.dy * dt

            if let id = barrierCrossed(from: previous, to: bullet.position, items: items) {
                // 被擋板擋下。擋板撐到這一輪掃射結束。
                if spentBarriers[id] == nil { spentBarriers[id] = bullet.attack }
                if let index = items.firstIndex(where: { $0.id == id }) { items[index].flash = 1 }
                sounds.append(.block)
                continue
            }
            if let index = icons.firstIndex(where: {
                $0.isAlive && layout.iconFrame(slot: $0.slot).contains(bullet.position)
            }) {
                let frame = layout.iconFrame(slot: icons[index].slot)
                icons[index].hits += 1
                icons[index].shakeAmount = 3
                icons[index].holes.append(CGPoint(
                    x: min(max((bullet.position.x - frame.minX) / frame.width, 0.14), 0.86),
                    y: CGFloat.random(in: 0.2...0.85)))
                if icons[index].hits >= iconToughness {
                    burst(slot: icons[index].slot, by: "gun", layout: layout)
                } else {
                    sounds.append(.iconHit)
                }
                continue
            }
            if bullet.position.y > -20 { kept.append(bullet) }
        }
        guard phase == .playing else { return }
        bullets = kept

        // 那一輪掃射結束、子彈都飛完之後，擋過子彈的擋板消失
        for (id, attack) in spentBarriers {
            let stillFiring = attack == attackCount && isStrafing
            if stillFiring || bullets.contains(where: { $0.attack == attack }) { continue }
            spentBarriers[id] = nil
            if let index = items.firstIndex(where: { $0.id == id }) {
                brokenStrokes.append(items[index].worldPoints)
                items.remove(at: index)
            }
            rage = min(1, rage + rageFromBlock)
            logger.info("shield used up attack=\(attack)")
        }
    }

    /// 空手踢到 icon：算 kickDamage 發子彈的傷害，夠了才會爆
    private func kick(slot: Int, layout: DeskLayout) {
        guard let index = icons.firstIndex(where: { $0.slot == slot && $0.isAlive }) else { return }
        icons[index].hits += kickDamage
        icons[index].shakeAmount = 5
        // 踢到的那一側留下裂痕，掉幾片小碎片
        let frame = layout.iconFrame(slot: slot)
        let fromLeft = feet.x < frame.midX
        let origin = CGPoint(x: fromLeft ? 0.1 : 0.9, y: CGFloat.random(in: 0.4...0.7))
        icons[index].cracks.append(Crack(origin: origin, seed: UInt64.random(in: 1...UInt64.max)))
        let impact = CGPoint(x: frame.minX + origin.x * frame.width, y: frame.minY + origin.y * frame.height)
        for piece in 0..<5 {
            fragments.append(Fragment(
                position: impact,
                velocity: CGVector(dx: (fromLeft ? -1 : 1) * CGFloat.random(in: 30...140),
                                   dy: CGFloat.random(in: -180...(-40))),
                rotation: .random(in: 0...3),
                spin: .random(in: -9...9),
                size: .random(in: 4...8),
                color: piece % 2 == 0 ? .white : icons[index].icon.color))
        }
        if icons[index].hits >= iconToughness {
            burst(slot: slot, by: "kick", layout: layout)
        } else {
            sounds.append(.iconHit)
        }
    }

    /// icon 爆開：從格線上移除，原地噴出碎片
    private func burst(slot: Int, by cause: String, layout: DeskLayout) {
        guard let index = icons.firstIndex(where: { $0.slot == slot && $0.isAlive }) else { return }
        icons[index].isAlive = false
        sounds.append(.iconBreak)
        if targetSlot == slot { targetSlot = nil }

        let frame = layout.iconFrame(slot: slot)
        let color = icons[index].icon.color
        for piece in 0..<14 {
            let angle = CGFloat.random(in: 0..<(2 * .pi))
            let speed = CGFloat.random(in: 90...260)
            fragments.append(Fragment(
                position: CGPoint(x: .random(in: frame.minX...frame.maxX), y: .random(in: frame.minY...frame.maxY)),
                velocity: CGVector(dx: cos(angle) * speed, dy: sin(angle) * speed - 120),
                rotation: .random(in: 0...3),
                spin: .random(in: -9...9),
                size: .random(in: 7...15),
                color: piece % 4 == 0 ? .white : color))
        }

        let left = icons.filter(\.isAlive).count
        logger.info("icon removed slot=\(slot) by=\(cause, privacy: .public) left=\(left)")
        if lesson != nil {
            // 教學關不會結束，被砍掉的 icon 在它下一次行動前放回去
            if lesson == .block { lessonFailures += 1 }
            return
        }
        if left == 0 { finish() }
    }

    /// 碎片、icon 晃動、槍口火光這些不影響規則的效果
    private func stepEffects(dt: CGFloat) {
        muzzleFlash = max(0, muzzleFlash - dt)
        shieldFlash = max(0, shieldFlash - 5 * dt)
        if !fragments.isEmpty {
            for index in fragments.indices {
                fragments[index].velocity.dy += 700 * dt
                fragments[index].position.x += fragments[index].velocity.dx * dt
                fragments[index].position.y += fragments[index].velocity.dy * dt
                fragments[index].rotation += fragments[index].spin * dt
                fragments[index].age += dt
            }
            fragments.removeAll { $0.age >= Fragment.lifetime }
        }
        for index in icons.indices where icons[index].shakeAmount > 0 {
            let amount = icons[index].shakeAmount - 12 * dt
            icons[index].shakeAmount = max(0, amount)
            icons[index].shake = max(0, amount) * sin(clock * 55)
        }
    }

    // MARK: 碰撞

    /// 線段 a→b 有沒有穿過任何擋板
    private func barrierCrossed(from a: CGPoint, to b: CGPoint, items: [DeskItem]) -> UUID? {
        guard a != b else { return nil }
        for item in items where item.hitPoints > 0 {
            guard case .barrier = item.shape else { continue }
            let points = item.worldPoints
            for (p, q) in zip(points, points.dropFirst()) where segmentsIntersect(a, b, p, q) {
                return item.id
            }
        }
        return nil
    }

    /// 火柴人從 start 移動到 end 的這一格有沒有穿過擋板。檢查身體中心和頭兩個高度。
    private func barrierHit(from start: CGPoint, to end: CGPoint, items: [DeskItem]) -> UUID? {
        for height in [CGFloat(32), 58] {
            if let id = barrierCrossed(from: CGPoint(x: start.x, y: start.y - height),
                                       to: CGPoint(x: end.x, y: end.y - height), items: items) {
                return id
            }
        }
        return nil
    }

    private func segmentsIntersect(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        let d1 = side(a, b, c), d2 = side(a, b, d), d3 = side(c, d, a), d4 = side(c, d, b)
        return (d1 > 0) != (d2 > 0) && (d3 > 0) != (d4 > 0)
    }

    /// 擋板被火柴人撞到或踢到：斷掉
    private func breakBarrier(_ id: UUID, items: inout [DeskItem]) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        brokenStrokes.append(items[index].worldPoints)
        items.remove(at: index)
        spentBarriers[id] = nil
    }

    /// 更新擋板的閃爍和物件停在地上的時間；物件太多時移除最舊的
    /// （玩家或火柴人拿著的、困住火柴人的方框、進階武器除外）
    private func tidy(_ items: inout [DeskItem], dt: CGFloat) {
        for index in items.indices {
            items[index].flash = max(0, items[index].flash - 4 * dt)
            let onGround = items[index].isResting && items[index].holder == .none
            items[index].restingTime = onGround ? items[index].restingTime + dt : 0
        }
        while items.count > 12 {
            guard let index = items.firstIndex(where: {
                $0.holder == .none && $0.id != trapBoxID && $0.special == nil
            }) else { break }
            brokenStrokes.append(items[index].worldPoints)
            items.remove(at: index)
        }
    }
}
