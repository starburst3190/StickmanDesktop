import SwiftUI
import os

/// 辨識不出來的筆畫，在原地淡出
struct FadingStroke: Identifiable {
    static let duration: TimeInterval = 0.7
    let id = UUID()
    let points: [CGPoint]
    let start: Date
}

/// 炸彈爆炸的圓圈，在原地擴大後消失
struct Blast: Identifiable {
    static let duration: TimeInterval = 0.4
    let id = UUID()
    let center: CGPoint
    let start: Date
}

/// 桌面上會動的東西：火柴人、畫出來的物件、正在畫的筆畫。
/// 手勢把手指位置送進來，每一格呼叫一次 update。
///
/// 火柴人的行為：
/// - 手指按著時停下來看手指（正在揮、踢、跳的動作會先做完）。
/// - 有還沒玩過的物件時，走過去使用最新的那一個。
/// - 其他時候在 dock 上隨機走動。
///
/// 手指落在已經畫好的物件上是抓起來：物件跟著手指移動，放開時照當時的速度丟出去。
/// 物件移動得夠快時碰到火柴人，會把它打退。
///
/// 對抗模式下火柴人改由 ChallengeGame 控制，畫出來的筆畫變成擋板。
///
/// 時間暫停（只在對抗模式）：物件、子彈、火柴人和計時都停住，玩家有幾秒可以畫好幾筆。
/// 結束時其中兩筆配得成進階武器就變成一個物件，其他筆畫照平常的規則各自變成東西。
@Observable
final class DeskWorld {
    enum Mode { case sandbox, challenge }

    let stickman = StickmanModel()
    let game: ChallengeGame

    /// - Parameter tips: 哪些說明已經出現過的紀錄。測試時換成只留在記憶體的版本。
    init(tips: TipStore = TipStore()) {
        game = ChallengeGame(tips: tips)
    }

    private(set) var mode: Mode = .sandbox
    /// 玩家的東西打中火柴人的次數
    private(set) var hitCount = 0
    private(set) var shots: [Shot] = []
    private(set) var items: [DeskItem] = []
    /// 正在畫、還沒放開的筆畫
    private(set) var liveStroke: [CGPoint] = []
    private(set) var fadingStrokes: [FadingStroke] = []
    private(set) var fingerPoint: CGPoint = .zero
    /// 手指圓圈的不透明度。只有按著不動（沒有在畫線）時顯示。
    private(set) var ringOpacity: CGFloat = 0
    /// 最近一次 update 的時間，畫面用它計算淡出進度
    private(set) var now: Date = .now
    private(set) var blasts: [Blast] = []
    /// 正在顯示的通知
    private(set) var banner: Banner?
    private(set) var ripples: [Ripple] = []
    /// 墨水用盡的次數。每次增加，狀態列的電池就抖一下。
    private(set) var inkOutCount = 0

    /// 時間暫停還剩幾秒（無條件進位）；nil 表示沒有在暫停
    private(set) var pauseSecondsLeft: Int?
    /// 暫停時已經畫好的筆畫
    private(set) var pauseStrokes: [[CGPoint]] = []
    /// 暫停時還能畫多少，0...1。和平常的墨水分開算。
    private(set) var pauseInk: CGFloat = 1
    /// 目前畫好的筆畫會變成哪一種進階武器
    private(set) var pausePreview: DeskItem.Special?

    var isPaused: Bool { pauseSecondsLeft != nil }

    /// 桌面上最多保留幾個物件，超過時移除最舊的
    private let maxItems = 5
    /// 一顆球最多踢幾次
    private let maxKicks = 4

    private enum Activity {
        case wander
        case approach(item: UUID)
        case swing(start: Date)
        case kick(item: UUID, start: Date, didHit: Bool)
        case push(item: UUID, start: Date)
        case hopOn(item: UUID, start: Date, fromX: CGFloat)
        case onTop(item: UUID, start: Date)
        case hopOff(start: Date, fromX: CGFloat, toX: CGFloat, height: CGFloat)
        /// 被玩家的東西打中，縮一下再站起來
        case flinch(start: Date)
    }

    /// 玩家的槍射出的子彈
    struct Shot {
        var position: CGPoint
        var velocity: CGVector
        var age: CGFloat = 0
        /// 機槍的子彈：打中暈眩中的火柴人會延長暈眩
        var suppresses = false
    }

    /// 這次按下去是在做什麼
    private enum Touch {
        case none
        case drawing
        case grabbing(UUID)
        /// 抓著的東西消失了。這次按壓到放開為止不再有作用。
        case spent
    }

    /// 玩家抓著的東西要移動多快（點/秒）才算打中火柴人
    private let swingHitSpeed: CGFloat = 220
    /// 丟出去或落下的東西要多快才算打中
    private let thrownHitSpeed: CGFloat = 110
    /// 玩家子彈的速度（點/秒）
    private let shotSpeed: CGFloat = 620
    /// 槍每秒最多轉多少弧度去瞄準
    private let aimRate: CGFloat = 7
    /// 手指離筆跡多近算抓到
    private let grabRadius: CGFloat = 24
    /// 一次時間暫停總共可以畫多長（點）
    private let pauseInkCapacity: CGFloat = 500
    /// 炸彈放手時要多快才算丟出去
    private let armSpeed: CGFloat = 150

    private var activity: Activity = .wander
    private var fingerDown = false
    private var liveStrokeLength: CGFloat = 0
    private var watchFingerUntil: Date = .distantPast
    private var wanderTarget: CGFloat?
    private var restUntil: Date = .distantPast
    private var lastUpdate: Date?
    private var isPlaced = false
    private var layout: DeskLayout?
    /// 墨水用完，這一筆不能再延長
    private var strokeCutOff = false
    private var touch: Touch = .none
    /// 還沒顯示的通知
    @ObservationIgnored private var bannerQueue: [String] = []
    /// 這一局已經用通知說過「墨水用盡」。之後只靠電池的漣漪提示。
    @ObservationIgnored private var saidInkOut = false
    @ObservationIgnored private var saidPauseInkOut = false
    @ObservationIgnored private var pauseRemaining: CGFloat = 0
    /// pauseStrokes 每一筆的種類
    @ObservationIgnored private var pauseKinds: [StrokeKind] = []
    /// 上一次時間暫停結束的時間
    @ObservationIgnored private var pauseEndedAt: Date = .distantPast
    /// 抓著的物件最近 0.12 秒的位置，放手時用來算丟出去的速度
    private var heldTrail: [(time: Date, position: CGPoint)] = []
    /// 每個物件上一格的取樣點，用來算這一格掃過的範圍
    private var lastSamples: [UUID: [CGPoint]] = [:]
    /// 每個物件最近 0.07 秒的取樣點，用來算平均速度。
    /// 觸控事件和畫面更新不同步，只看單格位移會把速度算成兩倍或零。
    private var sampleTrail: [UUID: [(time: Date, points: [CGPoint])]] = [:]

    private let logger = Logger(subsystem: "StickmanDesktop", category: "drag")

    // MARK: 手指輸入

    func fingerMoved(to point: CGPoint) {
        fingerPoint = point
        if !fingerDown {
            // 剛按下：按在已經畫好的東西上是抓，其他地方是畫
            fingerDown = true
            liveStroke = []
            liveStrokeLength = 0
            let onButton = layout.map { isOnButton(point, layout: $0) } ?? false
            let isOver = mode == .challenge && game.phase == .over
            // 時間暫停時只能畫，不能抓
            if !onButton, !isOver, !isPaused, let index = grabbableItem(at: point) {
                beginGrab(index, at: point)
                return
            }
            touch = .drawing
        }
        guard case .drawing = touch else { return }

        if let last = liveStroke.last {
            let distance = hypot(point.x - last.x, point.y - last.y)
            guard distance >= 2, !strokeCutOff else { return }
            if isPaused {
                let cost = distance / pauseInkCapacity
                guard pauseInk >= cost else {
                    strokeCutOff = true
                    inkRanOut(at: point, duringPause: true)
                    return
                }
                pauseInk -= cost
            } else if mode == .challenge, !game.spendInk(forDistance: distance) {
                strokeCutOff = true
                // 結束畫面上 spendInk 也會回傳 false，那不是墨水用盡
                if game.phase == .playing { inkRanOut(at: point, duringPause: false) }
                return
            }
            liveStroke.append(point)
            liveStrokeLength += distance
        } else {
            liveStroke = [point]
            liveStrokeLength = 0
            strokeCutOff = false
        }
    }

    /// 手指放開：把剛畫的筆畫變成物件
    func fingerLifted() {
        guard fingerDown else { return }
        fingerDown = false
        if case .grabbing(let id) = touch {
            touch = .none
            release(id, thrown: true)
            return
        }
        if case .spent = touch {
            touch = .none
            liveStroke = []
            liveStrokeLength = 0
            return
        }
        touch = .none
        let points = liveStroke
        let length = liveStrokeLength
        liveStroke = []
        liveStrokeLength = 0

        guard length >= StrokeClassifier.minimumLength else {
            if let layout, let start = points.first, layout.pageDotsFrame.contains(start) {
                // 點了模式切換按鈕
                setMode(mode == .sandbox ? .challenge : .sandbox, layout: layout)
            } else if let layout, let start = points.first, mode == .challenge,
                      layout.pauseButtonFrame.contains(start) {
                // 時間暫停按鈕：暫停中是「完成」，教學關是「略過」
                if game.isTutorial {
                    items = []
                    shots = []
                    game.skipTutorial(groundY: layout.groundY)
                    // 「略過」和「暫停」在同一個位置：連點兩下不要把暫停用掉
                    pauseEndedAt = now
                } else if isPaused {
                    finishPause()
                } else if now.timeIntervalSince(pauseEndedAt) > 1 {
                    // 倒數剛結束時才按到「完成」，不要當成再按一次暫停
                    beginPause()
                }
            } else if isPaused {
                if let layout, let start = points.first, layout.redrawButtonFrame.contains(start) {
                    // 重畫：清掉暫停時畫的筆畫，墨水補滿
                    pauseStrokes = []
                    pauseKinds = []
                    pauseInk = 1
                    pausePreview = nil
                }
            } else if mode == .challenge {
                // 結束畫面：點「重看教學」從教學關重來，點其他地方再來一次
                if game.phase == .over, game.overTime > 0.8, let layout {
                    if let start = points.first, layout.replayButtonFrame.contains(start) {
                        game.tips.reset()
                    }
                    beginGame(layout: layout)
                }
            } else {
                // 只是點一下或按著不動：多看一會兒
                watchFingerUntil = Date.now.addingTimeInterval(1.5)
            }
            return
        }
        if isPaused {
            // 先留著，暫停結束時一起變成物件
            addPauseStroke(points)
            return
        }
        if mode == .challenge {
            if let item = game.makeItem(points: points, kind: StrokeClassifier.classify(points)) {
                items.append(item)
            } else {
                fadingStrokes.append(FadingStroke(points: points, start: .now))
            }
            return
        }
        if let item = DeskItem(points: points, kind: StrokeClassifier.classify(points)) {
            add(item)
            watchFingerUntil = Date.now.addingTimeInterval(0.4)
        } else {
            fadingStrokes.append(FadingStroke(points: points, start: .now))
            watchFingerUntil = Date.now.addingTimeInterval(1.0)
        }
    }

    /// 觸控被系統取消（例如 App 進入背景）：丟掉畫到一半的筆畫
    func fingerCancelled() {
        fingerDown = false
        liveStroke = []
        liveStrokeLength = 0
        if case .grabbing(let id) = touch { release(id, thrown: false) }
        touch = .none
    }

    /// point 是不是在模式切換、時間暫停或重畫按鈕上。按在按鈕上不會抓起旁邊的東西。
    private func isOnButton(_ point: CGPoint, layout: DeskLayout) -> Bool {
        if layout.pageDotsFrame.contains(point) { return true }
        guard mode == .challenge else { return false }
        return layout.pauseButtonFrame.contains(point) || (isPaused && layout.redrawButtonFrame.contains(point))
    }

    // MARK: 通知和漣漪

    /// 排一則通知。同樣的文字已經在顯示或排隊時不重複。
    func showBanner(_ text: String) {
        guard banner?.text != text, !bannerQueue.contains(text) else { return }
        bannerQueue.append(text)
    }

    /// 玩家用的武器壞了或子彈用完（自己畫的和從火柴人那裡撿的都算）：整個 App 說明一次
    private func noteWeaponGone() {
        if mode == .challenge, !game.isTutorial, game.tips.claim(.brokenWeapon) {
            showBanner(TipStore.Tip.brokenWeapon.text)
        }
    }

    private func stepBanner() {
        if let banner, now.timeIntervalSince(banner.start) > Banner.duration { self.banner = nil }
        if banner == nil, !bannerQueue.isEmpty {
            banner = Banner(text: bannerQueue.removeFirst(), start: now)
        }
    }

    private func clearNotices() {
        banner = nil
        bannerQueue = []
        ripples = []
        saidInkOut = false
        saidPauseInkOut = false
    }

    /// 墨水不夠，這一筆在 point 被截斷：電池和手指的位置各出現一圈紅色漣漪。
    /// 通知每一局只出現第一次，暫停時的墨水另外算。
    private func inkRanOut(at point: CGPoint, duringPause: Bool) {
        guard let layout else { return }
        ripples.append(Ripple(center: layout.batteryCenter, start: now, reach: 26, isWarning: true))
        ripples.append(Ripple(center: point, start: now, reach: 18, isWarning: true))
        inkOutCount += 1
        if duringPause {
            if !saidPauseInkOut { showBanner("這次暫停的墨水用完了") }
            saidPauseInkOut = true
        } else {
            if !saidInkOut { showBanner("墨水用盡，等電池回充") }
            saidInkOut = true
        }
        logger.info("ink out pause=\(duringPause)")
    }

    // MARK: 時間暫停

    private func beginPause() {
        guard mode == .challenge, !isPaused, game.usePauseCharge() else { return }
        pauseRemaining = ChallengeGame.pauseDuration
        pauseSecondsLeft = Int(pauseRemaining.rounded(.up))
        pauseStrokes = []
        pauseKinds = []
        pauseInk = 1
        pausePreview = nil
        // 暫停前的位置紀錄隔了一段時間，不能拿來算速度
        heldTrail = []
        sampleTrail = [:]
    }

    private func addPauseStroke(_ points: [CGPoint]) {
        pauseStrokes.append(points)
        pauseKinds.append(StrokeClassifier.classify(points))
        pausePreview = ComplexRecogniser.recognise(pauseStrokes, kinds: pauseKinds)?.kind
    }

    /// 暫停結束：把畫好的筆畫變成物件
    private func finishPause() {
        guard isPaused else { return }
        if fingerDown, case .drawing = touch {
            // 還在畫的那一筆也算進去；這次按壓剩下的部分不再有作用
            if liveStrokeLength >= StrokeClassifier.minimumLength { addPauseStroke(liveStroke) }
            liveStroke = []
            liveStrokeLength = 0
            touch = .spent
        }
        pauseSecondsLeft = nil
        pauseRemaining = 0
        pauseEndedAt = now

        var used: Set<Int> = []
        if let weapon = ComplexRecogniser.recognise(pauseStrokes, kinds: pauseKinds),
           let item = DeskItem(complex: weapon) {
            items.append(item)
            used = Set(weapon.used)
            logger.info("pause made \(weapon.kind.rawValue, privacy: .public)")
        }
        // 沒有配成進階武器的筆畫，照平常的規則各自變成東西
        for (index, points) in pauseStrokes.enumerated() where !used.contains(index) {
            if let item = game.makeItem(points: points, kind: pauseKinds[index]) {
                items.append(item)
            } else {
                fadingStrokes.append(FadingStroke(points: points, start: now))
            }
        }
        logger.info("pause done strokes=\(self.pauseStrokes.count) special=\(!used.isEmpty)")
        pauseStrokes = []
        pauseKinds = []
        pausePreview = nil
    }

    private func cancelPause() {
        pauseSecondsLeft = nil
        pauseRemaining = 0
        pauseStrokes = []
        pauseKinds = []
        pausePreview = nil
    }

    // MARK: 抓和丟

    /// point 附近可以抓的物件。火柴人拿著的、正困住火柴人的方框不能抓。
    private func grabbableItem(at point: CGPoint) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for index in items.indices {
            let item = items[index]
            guard item.holder == .none, item.id != game.trapBoxID else { continue }
            var distance = item.worldStrokes.flatMap(\.points)
                .map { hypot($0.x - point.x, $0.y - point.y) }
                .min() ?? .infinity
            // 圓和方框點在裡面也算
            if item.isClosed,
               hypot(item.position.x - point.x, item.position.y - point.y) <= max(item.halfWidth, item.halfHeight) {
                distance = 0
            }
            if distance <= grabRadius, distance < best?.distance ?? .infinity {
                best = (index, distance)
            }
        }
        return best?.index
    }

    private func beginGrab(_ index: Int, at point: CGPoint) {
        let item = items[index]
        let offset = CGPoint(x: point.x - item.position.x, y: point.y - item.position.y)
        items[index].holder = .finger(grab: DeskItem.rotate(offset, by: -item.rotation))
        items[index].velocity = .zero
        // 剛抓起來的槍至少等 0.3 秒才開第一槍
        items[index].cooldown = max(items[index].cooldown, 0.3)
        touch = .grabbing(item.id)
        heldTrail = []
        // 火柴人正在踢、推或站在上面的東西被拿走：它停下原本的動作
        if isInUse(item.id) { finish(now: now) }
        logger.info("grab \(String(describing: item.shape), privacy: .public)")
    }

    /// 抓著的物件跟著手指移動
    private func moveHeldItem(dt: CGFloat, now: Date) {
        guard case .grabbing(let id) = touch else { return }
        guard let index = items.firstIndex(where: { $0.id == id }),
              case .finger(let grab) = items[index].holder else {
            // 物件已經消失（例如擋板被撞斷）
            touch = .spent
            return
        }
        var item = items[index]
        let previous = item.position
        let reach = hypot(grab.x, grab.y)

        if case .sword = item.shape, reach > 6 {
            // 劍：抓的那一點固定在手指上，劍的中心照慣性和重力移動，再拉回固定的距離。
            // 手指甩動時劍身會跟著甩出去。
            // 錘比較重：慣性保留得多，甩出去之後比較慢才跟回來
            let inertia: CGFloat = item.special == .hammer ? 0.96 : 0.9
            var centre = item.position
            centre.x += item.velocity.dx * dt * inertia
            centre.y += item.velocity.dy * dt * inertia + 500 * dt * dt
            let dx = centre.x - fingerPoint.x
            let dy = centre.y - fingerPoint.y
            let length = max(hypot(dx, dy), 0.001)
            centre = CGPoint(x: fingerPoint.x + dx / length * reach, y: fingerPoint.y + dy / length * reach)
            item.position = centre
            item.rotation = atan2(centre.y - fingerPoint.y, centre.x - fingerPoint.x) - atan2(-grab.y, -grab.x)
        } else if case .gun = item.shape,
                  let aim = aimAngle(from: fingerPoint, barrelOffset: item.muzzleLocal.y - grab.y) {
            // 槍：抓的那一點固定在手指上，槍管以有限的速度轉向火柴人
            let difference = atan2(sin(aim - item.rotation), cos(aim - item.rotation))
            let step = aimRate * dt
            item.rotation += min(max(difference, -step), step)
            let offset = DeskItem.rotate(grab, by: item.rotation)
            item.position = CGPoint(x: fingerPoint.x - offset.x, y: fingerPoint.y - offset.y)
        } else {
            // 其他東西只平移，不轉動，所以盾可以保持水平
            let offset = DeskItem.rotate(grab, by: item.rotation)
            item.position = CGPoint(x: fingerPoint.x - offset.x, y: fingerPoint.y - offset.y)
        }
        if dt > 0 {
            item.velocity = CGVector(dx: (item.position.x - previous.x) / dt, dy: (item.position.y - previous.y) / dt)
        }
        items[index] = item

        heldTrail.append((now, item.position))
        heldTrail.removeAll { now.timeIntervalSince($0.time) > 0.12 }
    }

    /// 放手。thrown 為 true 時照最近 0.12 秒的平均速度丟出去。
    private func release(_ id: UUID, thrown: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var velocity = CGVector.zero
        if thrown, let first = heldTrail.first, let last = heldTrail.last {
            let interval = CGFloat(last.time.timeIntervalSince(first.time))
            if interval > 0.03 {
                velocity = CGVector(dx: (last.position.x - first.position.x) / interval,
                                    dy: (last.position.y - first.position.y) / interval)
                let speed = hypot(velocity.dx, velocity.dy)
                if speed > 1500 {
                    velocity.dx *= 1500 / speed
                    velocity.dy *= 1500 / speed
                }
            }
        }
        heldTrail = []
        items[index].holder = .none
        if items[index].isLoose {
            items[index].velocity = velocity
            items[index].isResting = false
            items[index].isThreat = items[index].isWeapon
            if items[index].special == .bomb, hypot(velocity.dx, velocity.dy) >= armSpeed {
                items[index].isArmed = true
            }
        } else {
            // 盾和筆跡放手後留在原地
            items[index].velocity = .zero
        }
        logger.info("release v=\(Int(hypot(velocity.dx, velocity.dy)))")
    }

    // MARK: 槍

    /// 火柴人身體的中段。對抗模式沒有在進行時沒有目標。
    private var aimTarget: CGPoint? {
        guard let layout else { return nil }
        if mode == .challenge, game.phase != .playing { return nil }
        return CGPoint(x: stickman.x, y: layout.groundY - stickman.elevation - 34)
    }

    /// 槍要轉到哪個角度，槍管的延長線才會通過火柴人。
    /// point 是手指的位置，barrelOffset 是槍管中心線在抓握點旁邊多遠（物件座標系的 y）。
    /// 抓在握把上時槍管和手指不在同一條線上，所以不能直接用手指到火柴人的方向。
    private func aimAngle(from point: CGPoint, barrelOffset: CGFloat) -> CGFloat? {
        guard let target = aimTarget else { return nil }
        let distance = hypot(target.x - point.x, target.y - point.y)
        guard distance > abs(barrelOffset) + 1 else { return nil }
        return atan2(target.y - point.y, target.x - point.x) - asin(barrelOffset / distance)
    }

    /// 玩家抓著的槍對準火柴人之後，每隔一段時間開一槍，子彈用完就消失
    private func fireHeldGun(dt: CGFloat) {
        guard case .grabbing(let id) = touch,
              let index = items.firstIndex(where: { $0.id == id }),
              case .gun = items[index].shape else { return }
        items[index].cooldown = max(0, items[index].cooldown - dt)
        guard items[index].cooldown <= 0, case .finger(let grab) = items[index].holder,
              let aim = aimAngle(from: fingerPoint, barrelOffset: items[index].muzzleLocal.y - grab.y) else { return }
        let rotation = items[index].rotation
        let error = atan2(sin(aim - rotation), cos(aim - rotation))
        guard abs(error) < 0.12 else { return }

        shots.append(Shot(position: items[index].muzzle,
                          velocity: CGVector(dx: cos(rotation) * shotSpeed, dy: sin(rotation) * shotSpeed),
                          suppresses: items[index].special == .machineGun))
        items[index].cooldown = items[index].fireInterval
        items[index].ammo -= 1
        logger.info("fire left=\(self.items[index].ammo)")
        if items[index].ammo <= 0 {
            noteWeaponGone()
            fade(items[index])
            items.remove(at: index)
            touch = .spent
        }
    }

    /// 移動玩家的子彈。碰到火柴人的身體就消失，並把它打退。
    private func stepShots(dt: CGFloat, layout: DeskLayout) {
        guard !shots.isEmpty else { return }
        let body = bodySegment(layout: layout)
        var kept: [Shot] = []
        for var shot in shots {
            let previous = shot.position
            shot.position.x += shot.velocity.dx * dt
            shot.position.y += shot.velocity.dy * dt
            shot.age += dt
            if segmentDistance(previous, shot.position, body.low, body.high) <= bodyRadius {
                if strike(direction: shot.velocity.dx >= 0 ? 1 : -1, layout: layout) {
                    hitCount += 1
                    logger.info("shot hit")
                } else if shot.suppresses, mode == .challenge {
                    game.suppress(0.3)
                }
                continue
            }
            let bounds = CGRect(origin: .zero, size: layout.size).insetBy(dx: -20, dy: -20)
            if shot.age < 2, bounds.contains(shot.position) { kept.append(shot) }
        }
        shots = kept
    }

    private let bodyRadius: CGFloat = 11

    /// 物件消失時，每一筆都在原地淡出
    private func fade(_ item: DeskItem) {
        for stroke in item.worldStrokes {
            fadingStrokes.append(FadingStroke(points: stroke.points, start: now))
        }
    }

    // MARK: 炸彈

    /// 丟出去的炸彈碰到地面或火柴人就爆
    private func stepBombs(layout: DeskLayout) {
        let body = bodySegment(layout: layout)
        for index in items.indices.reversed() {
            let item = items[index]
            guard item.special == .bomb, item.isArmed, item.holder == .none,
                  case .ball(let radius) = item.shape else { continue }
            let onGround = item.isResting || item.position.y >= layout.groundY - radius - 0.5
            let touching = segmentDistance(item.position, item.position, body.low, body.high) <= radius + bodyRadius
            guard onGround || touching else { continue }

            blasts.append(Blast(center: item.position, start: now))
            fade(item)
            items.remove(at: index)
            let target = CGPoint(x: stickman.x, y: (body.low.y + body.high.y) / 2)
            let distance = hypot(target.x - item.position.x, target.y - item.position.y)
            var knocked = false
            if distance <= DeskItem.blastRadius {
                knocked = strike(direction: stickman.x >= item.position.x ? 1 : -1, layout: layout,
                                 stun: DeskItem.blastStun, force: true)
                if knocked { hitCount += 1 }
            }
            logger.info("bomb exploded distance=\(Int(distance)) knocked=\(knocked)")
        }
    }

    /// 火柴人身體的範圍：腳上方 8 點到 60 點的線段
    private func bodySegment(layout: DeskLayout) -> (low: CGPoint, high: CGPoint) {
        let feetY = layout.groundY - stickman.elevation
        return (CGPoint(x: stickman.x, y: feetY - 8), CGPoint(x: stickman.x, y: feetY - 60))
    }

    // MARK: 打中火柴人

    /// 物件這一格掃過的範圍有沒有碰到火柴人的身體，而且速度夠快
    private func checkHits(dt: CGFloat, layout: DeskLayout) {
        guard dt > 0 else { return }
        let body = bodySegment(layout: layout)
        let bodyLow = body.low
        let bodyHigh = body.high

        var samples: [UUID: [CGPoint]] = [:]
        var trails: [UUID: [(time: Date, points: [CGPoint])]] = [:]
        var hit: (index: Int, direction: CGFloat, speed: CGFloat)?

        for index in items.indices {
            let item = items[index]
            // 炸彈靠爆炸，不靠碰撞
            guard item.isWeapon, item.special != .bomb, item.holder != .stickman else { continue }
            // 取樣：主要那一筆最多 9 個點，其他筆畫各最多 5 個點
            var current: [CGPoint] = []
            for (number, stroke) in item.worldStrokes.enumerated() {
                let stride = max(1, stroke.points.count / (number == 0 ? 8 : 4))
                current += stroke.points.enumerated().filter { $0.offset % stride == 0 }.map(\.element)
                if let last = stroke.points.last { current.append(last) }
            }
            samples[item.id] = current
            var trail = (sampleTrail[item.id] ?? []).filter {
                now.timeIntervalSince($0.time) <= 0.07 && $0.points.count == current.count
            }
            trail.append((now, current))
            trails[item.id] = trail

            guard hit == nil, item.isHeldByFinger || item.isThreat,
                  let previous = lastSamples[item.id], previous.count == current.count,
                  let oldest = trail.first else { continue }
            let window = CGFloat(now.timeIntervalSince(oldest.time))
            guard window >= 0.03 else { continue }
            let needed = item.isHeldByFinger ? swingHitSpeed : thrownHitSpeed
            for (offset, (from, to)) in zip(previous, current).enumerated() {
                // 速度取最近 0.07 秒的平均，接觸則看這一格掃過的線段
                let start = oldest.points[offset]
                let speed = hypot(to.x - start.x, to.y - start.y) / window
                guard speed >= needed else {
                    // 抓著的東西碰到它但不夠快：教學關會提醒玩家揮快一點
                    if item.isHeldByFinger, speed >= 40, game.isTutorial,
                       segmentDistance(from, to, bodyLow, bodyHigh) <= bodyRadius {
                        game.noteSlowSwing()
                    }
                    continue
                }
                guard segmentDistance(from, to, bodyLow, bodyHigh) <= bodyRadius else { continue }
                let direction: CGFloat = abs(to.x - from.x) > 0.5 ? (to.x > from.x ? 1 : -1)
                                                                  : (stickman.x >= item.position.x ? 1 : -1)
                hit = (index, direction, speed)
                break
            }
        }
        lastSamples = samples
        sampleTrail = trails

        guard let hit, strike(direction: hit.direction, layout: layout,
                              stun: items[hit.index].knockStun) else { return }
        hitCount += 1
        logger.info("hit speed=\(Int(hit.speed)) \(String(describing: self.items[hit.index].shape), privacy: .public)")

        // 沒被抓著的東西打中後彈開
        if !items[hit.index].isHeldByFinger {
            items[hit.index].velocity = CGVector(dx: -hit.direction * 150, dy: -260)
            items[hit.index].isThreat = false
        }
        // 對抗模式的武器有耐久度
        if items[hit.index].maxHitPoints > 0 {
            items[hit.index].hitPoints -= 1
            if items[hit.index].hitPoints <= 0 {
                if items[hit.index].isHeldByFinger { touch = .spent }
                noteWeaponGone()
                fade(items[hit.index])
                items.remove(at: hit.index)
            }
        }
    }

    /// 火柴人被打中的反應。回傳 false 表示這一下沒有效果（它正在倒地或剛被打過）。
    /// stun 和 force 只在對抗模式有作用，意思和 ChallengeGame.knock 一樣。
    private func strike(direction: CGFloat, layout: DeskLayout, stun: CGFloat = 1.0, force: Bool = false) -> Bool {
        switch mode {
        case .challenge:
            return game.knock(direction: direction, groundY: layout.groundY, stun: stun, force: force)
        case .sandbox:
            if case .flinch = activity { return false }
            // 手上的劍掉下來，被往後推一小步
            if let held = items.firstIndex(where: { $0.holder == .stickman }) {
                items[held].holder = .none
                items[held].isResting = false
            }
            stickman.isHoldingSword = false
            let range = layout.walkRange
            stickman.place(x: min(max(stickman.x + direction * 14, range.lowerBound), range.upperBound))
            stickman.face(direction: -direction)
            activity = .flinch(start: now)
            wanderTarget = nil
            return true
        }
    }

    /// 兩條線段之間的最短距離
    private func segmentDistance(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> CGFloat {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        func pointToSegment(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            let dx = r.x - q.x, dy = r.y - q.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared == 0 ? 0 : min(max(((p.x - q.x) * dx + (p.y - q.y) * dy) / lengthSquared, 0), 1)
            return hypot(p.x - (q.x + dx * t), p.y - (q.y + dy * t))
        }
        let d1 = side(a, b, c), d2 = side(a, b, d), d3 = side(c, d, a), d4 = side(c, d, b)
        if (d1 > 0) != (d2 > 0), (d3 > 0) != (d4 > 0) { return 0 }
        return min(pointToSegment(a, c, d), pointToSegment(b, c, d), pointToSegment(c, a, b), pointToSegment(d, a, b))
    }

    /// 切換模式：清掉桌面上的物件，火柴人回到 dock 上
    func setMode(_ newMode: Mode, layout: DeskLayout) {
        guard newMode != mode else { return }
        mode = newMode
        items = []
        shots = []
        blasts = []
        fadingStrokes = []
        cancelPause()
        clearNotices()
        stickman.isHoldingSword = false
        stickman.setAction(.none)
        activity = .wander
        wanderTarget = nil
        let range = layout.walkRange
        let x = min(max(stickman.x, range.lowerBound), range.upperBound)
        stickman.place(x: x)
        switch newMode {
        case .challenge:
            beginGame(layout: layout)
        case .sandbox:
            game.stop()
            stickman.anger = 0
            restUntil = Date.now.addingTimeInterval(0.6)
        }
    }

    /// 開始一局對抗。教學還沒做過就先進教學關。
    private func beginGame(layout: DeskLayout) {
        items = []
        shots = []
        blasts = []
        clearNotices()
        let feet = CGPoint(x: stickman.x, y: layout.groundY)
        if game.tips.isTutorialDone {
            game.start(feet: feet)
        } else {
            game.startTutorial(feet: feet)
        }
    }

    private func add(_ item: DeskItem) {
        items.append(item)
        while items.count > maxItems {
            // 先移除玩過的，再移除最舊的；正在用的不移除
            let removable = items.indices.filter { items[$0].holder == .none && !isInUse(items[$0].id) && items[$0].id != item.id }
            guard let index = removable.first(where: { items[$0].isDone }) ?? removable.first else { break }
            items.remove(at: index)
        }
    }

    private func isInUse(_ id: UUID) -> Bool {
        switch activity {
        case .kick(let item, _, _), .push(let item, _), .hopOn(let item, _, _), .onTop(let item, _):
            return item == id
        case .wander, .approach, .swing, .hopOff, .flinch:
            return false
        }
    }

    // MARK: 每格更新

    func update(now: Date, layout: DeskLayout) {
        // 限制單格時間，App 從背景回來時不會一次跳很遠
        let dt = CGFloat(min(now.timeIntervalSince(lastUpdate ?? now), 0.05))
        lastUpdate = now
        self.now = now
        self.layout = layout

        let range = layout.walkRange
        if !isPlaced {
            stickman.place(x: range.lowerBound + 36)
            isPlaced = true
        }

        fadingStrokes.removeAll { now.timeIntervalSince($0.start) > FadingStroke.duration }
        blasts.removeAll { now.timeIntervalSince($0.start) > Blast.duration }
        ripples.removeAll { now.timeIntervalSince($0.start) > Ripple.duration }
        stepBanner()

        if isPaused {
            // 時間暫停：物件、子彈、火柴人和對抗的計時都不前進，只有倒數照真實時間走
            pauseRemaining -= dt
            if pauseRemaining <= 0 {
                finishPause()
            } else {
                let seconds = Int(pauseRemaining.rounded(.up))
                if seconds != pauseSecondsLeft { pauseSecondsLeft = seconds }
            }
            ringOpacity = 0
            return
        }

        moveHeldItem(dt: dt, now: now)
        fireHeldGun(dt: dt)
        let walls = layout.dockFrame.minX...layout.dockFrame.maxX
        for index in items.indices {
            items[index].step(dt: dt, groundY: layout.groundY, walls: walls)
        }
        for index in items.indices where items[index].keepGripDown() {
            // 筆跡上下翻了，抓握點也要跟著翻，槍才不會跳一下
            if case .finger(let grab) = items[index].holder {
                items[index].holder = .finger(grab: CGPoint(x: grab.x, y: -grab.y))
            }
        }
        checkHits(dt: dt, layout: layout)
        stepBombs(layout: layout)
        stepShots(dt: dt, layout: layout)

        if mode == .challenge {
            game.update(dt: dt, stickman: stickman, items: &items, layout: layout)
            for points in game.brokenStrokes {
                fadingStrokes.append(FadingStroke(points: points, start: now))
            }
            game.brokenStrokes = []
            for notice in game.notices {
                switch notice {
                case .tip(let text):
                    showBanner(text)
                case .batteryPulse:
                    ripples.append(Ripple(center: layout.batteryCenter, start: now, reach: 30, isWarning: false))
                }
            }
            game.notices = []
            ringOpacity = 0
            stickman.finishFrame(dt: dt)
            return
        }

        let isWatchingFinger = fingerDown || now < watchFingerUntil
        if isWatchingFinger { stickman.watch(fingerPoint) }
        var isDrawing = false
        if case .drawing = touch { isDrawing = true }
        let showRing = fingerDown && isDrawing && liveStrokeLength < StrokeClassifier.minimumLength
        ringOpacity += ((showRing ? 1 : 0) - ringOpacity) * min(1, 10 * dt)

        updateActivity(now: now, dt: dt, range: range, isWatchingFinger: isWatchingFinger)

        stickman.finishFrame(dt: dt)
        attachHeldSword(groundY: layout.groundY)
    }

    private func updateActivity(now: Date, dt: CGFloat, range: ClosedRange<CGFloat>, isWatchingFinger: Bool) {
        switch activity {
        case .wander:
            stickman.setAction(.none)
            if isWatchingFinger {
                stickman.face(toward: fingerPoint.x)
                wanderTarget = nil
                restUntil = max(restUntil, now.addingTimeInterval(0.4))
            } else if let target = newestActionableItem() {
                activity = .approach(item: target.id)
            } else if now >= restUntil {
                if wanderTarget == nil { wanderTarget = nextWanderTarget(in: range) }
                if stickman.walk(toward: wanderTarget ?? stickman.x, dt: dt) {
                    wanderTarget = nil
                    restUntil = now.addingTimeInterval(.random(in: 1.0...2.8))
                }
            }

        case .approach(let id):
            stickman.setAction(.none)
            // 有更新的物件就改去找那一個
            guard let item = newestActionableItem(), item.id == id else {
                activity = .wander
                return
            }
            if isWatchingFinger {
                stickman.face(toward: fingerPoint.x)
                return
            }
            guard item.isResting else {
                // 東西還在掉落或滾動：站著看它
                stickman.face(toward: item.position.x)
                stickman.watch(item.position)
                return
            }
            // 站在物件靠自己這一側；那一側超出可走範圍就換另一側
            let side: CGFloat = stickman.x <= item.position.x ? -1 : 1
            var standX = item.position.x + side * item.standOffset
            if !range.contains(standX) { standX = item.position.x - side * item.standOffset }
            standX = min(max(standX, range.lowerBound), range.upperBound)

            if stickman.walk(toward: standX, dt: dt) {
                stickman.face(toward: item.position.x)
                begin(item, now: now)
            }

        case .swing(let start):
            let progress = CGFloat(now.timeIntervalSince(start) / 1.5)
            if progress >= 1 {
                finish(now: now, rest: 0.5)
            } else {
                stickman.setAction(.swing(progress: progress))
            }

        case .kick(let id, let start, let didHit):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return finish(now: now) }
            let progress = CGFloat(now.timeIntervalSince(start) / 0.6)
            if progress >= 0.45, !didHit {
                // 腳踢到球的瞬間給球速度
                items[index].velocity = CGVector(dx: stickman.facing * .random(in: 220...340),
                                                 dy: -.random(in: 320...440))
                items[index].isResting = false
                items[index].isThreat = false
                items[index].kickCount += 1
                if items[index].kickCount >= maxKicks { items[index].isDone = true }
                activity = .kick(item: id, start: start, didHit: true)
            }
            if progress >= 1 {
                finish(now: now, rest: 0.3)
            } else {
                stickman.setAction(.kick(progress: progress))
            }

        case .push(let id, let start):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return finish(now: now) }
            let item = items[index]
            let direction = stickman.facing
            let nextX = stickman.x + direction * 30 * dt
            let nextBoxX = nextX + direction * item.standOffset
            let boxFits = nextBoxX - item.halfWidth >= range.lowerBound - 18
                && nextBoxX + item.halfWidth <= range.upperBound + 18
            if now.timeIntervalSince(start) > 2.2 || !boxFits {
                activity = .hopOn(item: id, start: now, fromX: stickman.x)
            } else {
                stickman.setAction(.push)
                _ = stickman.walk(toward: stickman.x + direction * 100, speed: 30, dt: dt)
                items[index].position.x = stickman.x + direction * item.standOffset
            }

        case .hopOn(let id, let start, let fromX):
            guard let item = items.first(where: { $0.id == id }) else { return finish(now: now) }
            let progress = CGFloat(now.timeIntervalSince(start) / 0.5)
            let height = item.halfHeight * 2
            if progress >= 1 {
                stickman.place(x: item.position.x, elevation: height)
                activity = .onTop(item: id, start: now)
            } else {
                let t = smoothstep(0, 1, progress)
                stickman.setAction(.jump(progress: progress))
                stickman.place(x: lerp(fromX, item.position.x, t),
                               elevation: lerp(0, height, t) + 16 * sin(progress * .pi))
            }

        case .onTop(let id, let start):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return finish(now: now) }
            let item = items[index]
            let elapsed = now.timeIntervalSince(start)
            stickman.setAction(.cheer(time: CGFloat(elapsed)))
            if isWatchingFinger { stickman.face(toward: fingerPoint.x) }
            if elapsed > 2.6 {
                items[index].isDone = true
                // 往面對的方向跳下來；那邊超出範圍就往另一邊
                var direction = stickman.facing
                var toX = item.position.x + direction * (item.halfWidth + 16)
                if !range.contains(toX) {
                    direction = -direction
                    toX = item.position.x + direction * (item.halfWidth + 16)
                }
                stickman.face(direction: direction)
                activity = .hopOff(start: now, fromX: item.position.x,
                                   toX: min(max(toX, range.lowerBound), range.upperBound),
                                   height: item.halfHeight * 2)
            }

        case .flinch(let start):
            let elapsed = CGFloat(now.timeIntervalSince(start))
            stickman.setAction(elapsed < 0.25 ? .fall(time: elapsed) : .stunned)
            if elapsed > 1.0 { finish(now: now, rest: 0.4) }

        case .hopOff(let start, let fromX, let toX, let height):
            let progress = CGFloat(now.timeIntervalSince(start) / 0.45)
            if progress >= 1 {
                stickman.place(x: toX)
                finish(now: now, rest: 0.6)
            } else {
                let t = smoothstep(0, 1, progress)
                stickman.setAction(.jump(progress: progress))
                stickman.place(x: lerp(fromX, toX, t),
                               elevation: lerp(height, 0, t) + 12 * sin(progress * .pi))
            }
        }
    }

    /// 走到物件旁邊之後，依物件種類開始對應的動作
    private func begin(_ item: DeskItem, now: Date) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        switch item.shape {
        case .sword:
            // 手上已經有劍就先丟掉舊的
            if let old = items.firstIndex(where: { $0.holder == .stickman }) {
                items[old].holder = .none
                items[old].isResting = false
            }
            items[index].holder = .stickman
            items[index].isDone = true
            stickman.isHoldingSword = true
            activity = .swing(start: now)
        case .ball:
            activity = .kick(item: item.id, start: now, didHit: false)
        case .box:
            activity = .push(item: item.id, start: now)
        case .gun, .ink, .barrier:
            items[index].isDone = true
            activity = .wander
        }
    }

    /// 結束目前的動作，回到隨機走動
    private func finish(now: Date, rest: TimeInterval = 0) {
        stickman.setAction(.none)
        stickman.place(x: stickman.x)
        activity = .wander
        wanderTarget = nil
        restUntil = now.addingTimeInterval(rest)
    }

    private func newestActionableItem() -> DeskItem? {
        items.last(where: { $0.isActionable })
    }

    /// 選下一個目的地，離現在的位置至少 70 點
    private func nextWanderTarget(in range: ClosedRange<CGFloat>) -> CGFloat {
        for _ in 0..<8 {
            let candidate = CGFloat.random(in: range)
            if abs(candidate - stickman.x) >= 70 { return candidate }
        }
        let middle = (range.lowerBound + range.upperBound) / 2
        return stickman.x < middle ? range.upperBound : range.lowerBound
    }

    /// 把拿著的劍接在前手上，方向沿著前臂
    private func attachHeldSword(groundY: CGFloat) {
        guard let index = items.firstIndex(where: { $0.holder == .stickman }),
              case .sword(let length) = items[index].shape else { return }
        let skeleton = stickman.skeleton(groundY: groundY)
        let dx = skeleton.frontHand.x - skeleton.frontElbow.x
        let dy = skeleton.frontHand.y - skeleton.frontElbow.y
        let norm = max(hypot(dx, dy), 0.001)
        // 握柄在筆畫起點，所以劍的中心在手往外半個劍長的位置
        items[index].position = CGPoint(x: skeleton.frontHand.x + dx / norm * length / 2,
                                        y: skeleton.frontHand.y + dy / norm * length / 2)
        items[index].rotation = atan2(dy, dx)
        items[index].velocity = .zero
    }
}
