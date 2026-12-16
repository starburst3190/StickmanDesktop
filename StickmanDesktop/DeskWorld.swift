import SwiftUI

/// 辨識不出來的筆畫，在原地淡出
struct FadingStroke: Identifiable {
    static let duration: TimeInterval = 0.7
    let id = UUID()
    let points: [CGPoint]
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
/// 對抗模式下火柴人改由 ChallengeGame 控制，畫出來的筆畫變成擋板。
@Observable
final class DeskWorld {
    enum Mode { case sandbox, challenge }

    let stickman = StickmanModel()
    let game = ChallengeGame()
    private(set) var mode: Mode = .sandbox
    private(set) var items: [DeskItem] = []
    /// 正在畫、還沒放開的筆畫
    private(set) var liveStroke: [CGPoint] = []
    private(set) var fadingStrokes: [FadingStroke] = []
    private(set) var fingerPoint: CGPoint = .zero
    /// 手指圓圈的不透明度。只有按著不動（沒有在畫線）時顯示。
    private(set) var ringOpacity: CGFloat = 0
    /// 最近一次 update 的時間，畫面用它計算淡出進度
    private(set) var now: Date = .now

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
    }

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

    // MARK: 手指輸入

    func fingerMoved(to point: CGPoint) {
        fingerPoint = point
        fingerDown = true
        if let last = liveStroke.last {
            let distance = hypot(point.x - last.x, point.y - last.y)
            guard distance >= 2, !strokeCutOff else { return }
            if mode == .challenge, !game.spendInk(forDistance: distance) {
                strokeCutOff = true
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
        let points = liveStroke
        let length = liveStrokeLength
        liveStroke = []
        liveStrokeLength = 0

        guard length >= StrokeClassifier.minimumLength else {
            if let layout, let start = points.first, layout.pageDotsFrame.contains(start) {
                // 點了模式切換按鈕
                setMode(mode == .sandbox ? .challenge : .sandbox, layout: layout)
            } else if mode == .challenge {
                // 結束畫面：點一下再來一次
                if game.phase == .over, game.overTime > 0.8, let layout {
                    items = []
                    game.start(feet: CGPoint(x: stickman.x, y: layout.groundY))
                }
            } else {
                // 只是點一下或按著不動：多看一會兒
                watchFingerUntil = Date.now.addingTimeInterval(1.5)
            }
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
    }

    /// 切換模式：清掉桌面上的物件，火柴人回到 dock 上
    func setMode(_ newMode: Mode, layout: DeskLayout) {
        guard newMode != mode else { return }
        mode = newMode
        items = []
        fadingStrokes = []
        stickman.isHoldingSword = false
        stickman.setAction(.none)
        activity = .wander
        wanderTarget = nil
        let range = layout.walkRange
        let x = min(max(stickman.x, range.lowerBound), range.upperBound)
        stickman.place(x: x)
        switch newMode {
        case .challenge:
            game.start(feet: CGPoint(x: x, y: layout.groundY))
        case .sandbox:
            game.stop()
            stickman.anger = 0
            restUntil = Date.now.addingTimeInterval(0.6)
        }
    }

    private func add(_ item: DeskItem) {
        items.append(item)
        while items.count > maxItems {
            // 先移除玩過的，再移除最舊的；正在用的不移除
            let removable = items.indices.filter { !items[$0].isHeld && !isInUse(items[$0].id) && items[$0].id != item.id }
            guard let index = removable.first(where: { items[$0].isDone }) ?? removable.first else { break }
            items.remove(at: index)
        }
    }

    private func isInUse(_ id: UUID) -> Bool {
        switch activity {
        case .kick(let item, _, _), .push(let item, _), .hopOn(let item, _, _), .onTop(let item, _):
            return item == id
        case .wander, .approach, .swing, .hopOff:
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

        let walls = layout.dockFrame.minX...layout.dockFrame.maxX
        for index in items.indices {
            items[index].step(dt: dt, groundY: layout.groundY, walls: walls)
        }

        if mode == .challenge {
            game.update(dt: dt, stickman: stickman, items: &items, layout: layout)
            for points in game.brokenStrokes {
                fadingStrokes.append(FadingStroke(points: points, start: now))
            }
            game.brokenStrokes = []
            ringOpacity = 0
            stickman.finishFrame(dt: dt)
            return
        }

        let isWatchingFinger = fingerDown || now < watchFingerUntil
        if isWatchingFinger { stickman.watch(fingerPoint) }
        let showRing = fingerDown && liveStrokeLength < StrokeClassifier.minimumLength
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
            if let old = items.firstIndex(where: { $0.isHeld }) {
                items[old].isHeld = false
                items[old].isResting = false
            }
            items[index].isHeld = true
            items[index].isDone = true
            stickman.isHoldingSword = true
            activity = .swing(start: now)
        case .ball:
            activity = .kick(item: item.id, start: now, didHit: false)
        case .box:
            activity = .push(item: item.id, start: now)
        case .ink, .barrier:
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
        guard let index = items.firstIndex(where: { $0.isHeld }),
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
