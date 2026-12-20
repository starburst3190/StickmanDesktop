import SwiftUI

/// 由一筆畫變成的物件。外觀保留使用者畫的筆跡，物理計算用簡化的形狀。
///
/// 筆跡存在物件自己的座標系（localPoints），畫的時候依 position 和 rotation
/// 轉回螢幕座標，所以物件移動或旋轉時筆跡會跟著動。
struct DeskItem: Identifiable {
    enum Shape {
        case sword(length: CGFloat)
        case ball(radius: CGFloat)
        case box(width: CGFloat, height: CGFloat)
        /// L 形。長的那一段是槍管，沿著物件座標系的 x 軸；width、height 是轉正後的外框大小。
        case gun(width: CGFloat, height: CGFloat)
        /// 沙盒裡沒有封口的筆畫：留在畫的位置，不會掉也抓不起來，火柴人可以走上去
        case ink
        /// 對抗模式的擋板：留在原地，被火柴人撞到會扣耐久度
        case barrier
    }

    let id = UUID()
    let shape: Shape
    private(set) var localPoints: [CGPoint]

    /// 物件中心的螢幕座標
    var position: CGPoint
    /// 物件座標系 x 軸在螢幕上的角度（弧度）
    var rotation: CGFloat
    var velocity: CGVector = .zero
    /// 已經停下來：在地面上，或在沙盒的線上
    var isResting = false
    /// 球貼著線、幾乎不動已經多久（秒）。夠久才算停在線上。
    private var slowTime: CGFloat = 0
    /// 誰拿著這個物件
    enum Holder: Equatable {
        case none
        /// 被玩家的手指抓著。grab 是抓的那一點在物件座標系的位置。
        case finger(grab: CGPoint)
        case stickman
    }
    var holder: Holder = .none
    /// 正在飛或落下，碰到火柴人會把它打退。
    /// 剛畫出來或被玩家丟出去時為 true，停下來或被火柴人踢過之後為 false。
    var isThreat = false
    /// 火柴人已經玩過，不會再去找它
    var isDone = false
    var kickCount = 0
    /// 對抗模式的耐久度：擋板還能擋幾次、武器還能打中幾次，歸零就消失。沙盒裡是 0，代表不會壞。
    var hitPoints = 0
    var maxHitPoints = 0
    /// 槍口在物件座標系的位置
    var muzzleLocal: CGPoint = .zero
    /// 握把在槍管的哪一側：物件座標系 y 的正負號
    var gripSide: CGFloat = 1
    /// 槍剩下的子彈數
    var ammo = 0
    /// 距離下一發還要幾秒
    var cooldown: CGFloat = 0
    /// 這是火柴人原本的武器掉在地上變成的。它撿回去之後不會用壞。
    var isStickmanOwn = false
    /// 沒有人拿著、停在地上已經多久（秒）。對抗模式用它決定火柴人要不要去撿。
    var restingTime: CGFloat = 0
    /// 剛被撞到時為 1，之後逐漸回到 0，畫面用它讓擋板閃一下
    var flash: CGFloat = 0

    /// 時間暫停時用兩筆畫出來的進階武器。形狀沿用劍、槍、球，效果比較強。
    enum Special: String, CaseIterable {
        case greatsword, hammer, machineGun, bomb

        var name: String {
            switch self {
            case .greatsword: return "大劍"
            case .hammer: return "錘"
            case .machineGun: return "機槍"
            case .bomb: return "炸彈"
            }
        }
    }

    /// 主要那一筆以外的筆畫
    struct ExtraStroke {
        var points: [CGPoint]
        var isClosed: Bool
    }

    private(set) var special: Special?
    /// 主要那一筆以外的筆畫，在物件座標系。只有進階武器有。
    private(set) var extraStrokes: [ExtraStroke] = []
    /// 兩發之間的間隔（秒）
    private(set) var fireInterval: CGFloat = DeskItem.gunInterval
    /// 炸彈被玩家丟出去之後為 true，之後碰到地面或火柴人就爆
    var isArmed = false
    /// 劍類的進階武器平放時，中心離地面多高、離左右邊緣多遠（把護手和錘頭算進去）
    private var restHeight: CGFloat?
    private var restWidth: CGFloat?

    /// - Parameter forChallenge: true 時長線變成擋板、其他物件有耐久度（對抗模式）；
    ///   false 時長線只留筆跡、物件不會壞（沙盒）
    init?(points: [CGPoint], kind: StrokeKind, forChallenge: Bool = false) {
        guard let first = points.first, let last = points.last else { return nil }
        let bounds = StrokeClassifier.boundingBox(points)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)

        switch kind {
        case .longHorizontal where forChallenge, .longVertical where forChallenge:
            // 每條擋板只擋一次
            shape = .barrier
            position = center
            rotation = 0
            localPoints = points.map { CGPoint(x: $0.x - center.x, y: $0.y - center.y) }
            isResting = true
            isDone = true
            maxHitPoints = 1
            hitPoints = 1
        case .shortLine:
            // 原點在頭尾中點，x 軸沿著筆畫方向，握柄在起點那一端
            let angle = atan2(last.y - first.y, last.x - first.x)
            let middle = CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2)
            shape = .sword(length: max(hypot(last.x - first.x, last.y - first.y), 18))
            position = middle
            rotation = angle
            localPoints = points.map { Self.rotate(CGPoint(x: $0.x - middle.x, y: $0.y - middle.y), by: -angle) }
        case .circle:
            shape = .ball(radius: (bounds.width + bounds.height) / 4)
            position = center
            rotation = 0
            localPoints = points.map { CGPoint(x: $0.x - center.x, y: $0.y - center.y) }
        case .box:
            // 方框可能畫歪：筆跡存成轉正後的樣子，rotation 記住原本的傾斜，落下時轉正
            let fit = StrokeClassifier.bestFit(points)
            shape = .box(width: fit.size.width, height: fit.size.height)
            position = fit.center
            rotation = fit.angle
            localPoints = points.map {
                Self.rotate(CGPoint(x: $0.x - fit.center.x, y: $0.y - fit.center.y), by: -fit.angle)
            }
        case .lShape:
            guard let cornerIndex = StrokeClassifier.lCorner(points) else { return nil }
            let corner = points[cornerIndex]
            let firstArm = hypot(first.x - corner.x, first.y - corner.y)
            let lastArm = hypot(last.x - corner.x, last.y - corner.y)
            // 長的那一段是槍管，槍口在它的末端
            let muzzle = firstArm >= lastArm ? first : last
            let angle = atan2(muzzle.y - corner.y, muzzle.x - corner.x)
            let turned = points.map { Self.rotate(CGPoint(x: $0.x - corner.x, y: $0.y - corner.y), by: -angle) }
            let frame = StrokeClassifier.boundingBox(turned)
            let middle = CGPoint(x: frame.midX, y: frame.midY)
            let offset = Self.rotate(middle, by: angle)
            shape = .gun(width: frame.width, height: frame.height)
            position = CGPoint(x: corner.x + offset.x, y: corner.y + offset.y)
            rotation = angle
            localPoints = turned.map { CGPoint(x: $0.x - middle.x, y: $0.y - middle.y) }
            muzzleLocal = CGPoint(x: max(firstArm, lastArm) - middle.x, y: -middle.y)
            // 槍管在外框的一側，握把往另一側伸出去
            gripSide = middle.y >= 0 ? 1 : -1
            ammo = Self.gunAmmo
            // 火柴人不會去碰槍
            isDone = true
        case .longHorizontal, .longVertical:
            shape = .ink
            position = center
            rotation = 0
            localPoints = points.map { CGPoint(x: $0.x - center.x, y: $0.y - center.y) }
            isResting = true
            isDone = true
        case .unknown:
            return nil
        }

        switch shape {
        case .sword, .ball:
            isThreat = true
            if forChallenge { maxHitPoints = 2 }
        case .box:
            isThreat = true
            if forChallenge { maxHitPoints = 1 }
        case .gun, .ink, .barrier:
            break
        }
        if maxHitPoints > hitPoints { hitPoints = maxHitPoints }
    }

    /// 沙盒裡沒有封口的筆畫，留在畫的位置
    init?(fixedLine points: [CGPoint]) {
        guard points.count >= 2 else { return nil }
        let bounds = StrokeClassifier.boundingBox(points)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        shape = .ink
        position = center
        rotation = 0
        localPoints = points.map { CGPoint(x: $0.x - center.x, y: $0.y - center.y) }
        isResting = true
        isDone = true
    }

    /// 把辨識出來的兩筆變成進階武器
    init?(complex: ComplexWeapon) {
        self.init(points: complex.primary, kind: complex.primaryKind, forChallenge: true)
        special = complex.kind
        let origin = position
        let angle = rotation
        extraStrokes = complex.extras.map { stroke in
            ExtraStroke(points: stroke.points.map {
                Self.rotate(CGPoint(x: $0.x - origin.x, y: $0.y - origin.y), by: -angle)
            }, isClosed: stroke.isClosed)
        }
        let reach = extraStrokes.flatMap(\.points).map { abs($0.y) }.max() ?? 0
        let span = (localPoints + extraStrokes.flatMap(\.points)).map { abs($0.x) }.max() ?? 0
        // 耐久度、子彈和炸彈次數：每把進階武器用完約讓火柴人停 15 秒（暈眩秒數 × 次數）
        switch complex.kind {
        case .greatsword:
            maxHitPoints = 10
            restHeight = max(2.5, reach)
            restWidth = span
        case .hammer:
            maxHitPoints = 7
            restHeight = max(2.5, reach)
            restWidth = span
        case .machineGun:
            ammo = 75
            fireInterval = 0.2
        case .bomb:
            // 炸彈只靠爆炸，本身碰到火柴人不算打中。可以炸 bombUses 次。
            maxHitPoints = 0
            ammo = Self.bombUses
            isThreat = false
            isDone = true
        }
        hitPoints = maxHitPoints
    }

    /// 打中火柴人之後它在地上暈幾秒
    var knockStun: CGFloat {
        switch special {
        case .greatsword: return 1.6
        case .hammer: return 2.5
        case .machineGun, .bomb, nil: return 1.0
        }
    }

    /// 炸彈爆炸的範圍和暈眩秒數
    static let blastRadius: CGFloat = 110
    static let blastStun: CGFloat = 4
    /// 一顆炸彈可以炸幾次。炸完還有次數就留在原地，可以再撿起來丟。
    static let bombUses = 5

    /// 火柴人原本的武器掉在地上時變成的物件。point 是它手的位置。
    static func stickmanWeapon(gun: Bool, at point: CGPoint) -> DeskItem? {
        // 劍：握柄、護手、劍身連成一筆。槍：槍管 30 點、握把 20 點的 L 形。
        let outline: [CGPoint] = gun
            ? [CGPoint(x: 30, y: 0), CGPoint(x: 20, y: 0), CGPoint(x: 10, y: 0),
               CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 10), CGPoint(x: 0, y: 20)]
            : [CGPoint(x: 0, y: 0), CGPoint(x: 8, y: 0), CGPoint(x: 8, y: -6),
               CGPoint(x: 8, y: 6), CGPoint(x: 8, y: 0), CGPoint(x: 36, y: 0)]
        let points = outline.map { CGPoint(x: point.x + $0.x - 15, y: point.y + $0.y) }
        var item = DeskItem(points: points, kind: gun ? .lShape : .shortLine, forChallenge: true)
        item?.isStickmanOwn = true
        return item
    }

    /// 一把槍的子彈數
    static let gunAmmo = 6
    /// 兩發之間的間隔（秒）
    static let gunInterval: CGFloat = 0.5

    /// 放手後會掉下來的東西
    var isLoose: Bool {
        switch shape {
        case .sword, .ball, .box, .gun: return true
        case .ink, .barrier: return false
        }
    }

    /// 槍的握把朝上時把筆跡上下翻過來，讓握把朝下。槍管接近垂直時不動。
    /// 回傳 true 表示翻了，呼叫的人要把抓握點的 y 也反過來。
    mutating func keepGripDown() -> Bool {
        guard case .gun = shape, gripSide * cos(rotation) < -0.25 else { return false }
        localPoints = localPoints.map { CGPoint(x: $0.x, y: -$0.y) }
        for index in extraStrokes.indices {
            extraStrokes[index].points = extraStrokes[index].points.map { CGPoint(x: $0.x, y: -$0.y) }
        }
        muzzleLocal.y = -muzzleLocal.y
        gripSide = -gripSide
        return true
    }

    /// 槍口的螢幕座標
    var muzzle: CGPoint {
        let turned = Self.rotate(muzzleLocal, by: rotation)
        return CGPoint(x: position.x + turned.x, y: position.y + turned.y)
    }

    var isHeldByFinger: Bool {
        if case .finger = holder { return true }
        return false
    }

    /// 碰到火柴人就能把它打退的東西。槍靠子彈，不算在內。
    var isWeapon: Bool {
        switch shape {
        case .sword, .ball, .box: return true
        case .gun, .ink, .barrier: return false
        }
    }

    /// 主要那一筆在螢幕上的座標
    var worldPoints: [CGPoint] { toWorld(localPoints) }

    /// 所有筆畫在螢幕上的座標，第一筆是主要的那一筆
    var worldStrokes: [(points: [CGPoint], isClosed: Bool)] {
        [(worldPoints, isClosed)] + extraStrokes.map { (toWorld($0.points), $0.isClosed) }
    }

    private func toWorld(_ points: [CGPoint]) -> [CGPoint] {
        points.map {
            let rotated = Self.rotate($0, by: rotation)
            return CGPoint(x: rotated.x + position.x, y: rotated.y + position.y)
        }
    }

    /// 圓和方框畫的時候把頭尾接起來
    var isClosed: Bool {
        switch shape {
        case .ball, .box: return true
        case .sword, .gun, .ink, .barrier: return false
        }
    }

    /// 物件中心到左右邊緣的距離（停在地上時）
    var halfWidth: CGFloat {
        switch shape {
        case .sword(let length): return restWidth ?? length / 2
        case .ball(let radius): return radius
        case .box(let width, _), .gun(let width, _): return width / 2
        case .ink, .barrier: return 0
        }
    }

    /// 物件中心到底部的距離（停在地上時）
    var halfHeight: CGFloat {
        switch shape {
        case .sword: return restHeight ?? 2.5
        case .ball(let radius): return radius
        case .box(_, let height), .gun(_, let height): return height / 2
        case .ink, .barrier: return 0
        }
    }

    /// 火柴人要站在離物件中心多遠的地方才能使用它
    var standOffset: CGFloat {
        switch shape {
        case .sword: return 10
        case .ball(let radius): return radius + 9
        case .box(let width, _): return width / 2 + 11
        case .gun, .ink, .barrier: return 0
        }
    }

    /// 火柴人還會去找這個物件
    var isActionable: Bool { !isDone && holder == .none }

    static func rotate(_ point: CGPoint, by angle: CGFloat) -> CGPoint {
        CGPoint(x: point.x * cos(angle) - point.y * sin(angle),
                y: point.x * sin(angle) + point.y * cos(angle))
    }

    // MARK: 物理

    /// 球和箱子會碰到的一條線：沙盒裡固定的線，點的間隔和火柴人走的路線一樣
    struct Surface {
        let points: [CGPoint]
        let bounds: CGRect

        init(points: [CGPoint]) {
            self.points = points
            bounds = StrokeClassifier.boundingBox(points)
        }
    }

    /// 物件底部離地面還有多高。停在線上的物件大於 0。
    func heightAboveGround(groundY: CGFloat) -> CGFloat {
        groundY - (position.y + halfHeight)
    }

    /// 重力、落地、彈跳。walls 是物件在半空中可以到達的 x 範圍的外框。
    /// floor 是地面上平的部分：離地不到 cornerHeight 時，範圍從 walls 逐漸縮到 floor，
    /// 物件落地後不會停在 dock 兩端的圓角上。
    /// surfaces 是球和箱子會碰到的線，只有沙盒會給。
    mutating func step(dt: CGFloat, groundY: CGFloat, walls: ClosedRange<CGFloat>,
                       floor: ClosedRange<CGFloat>? = nil, cornerHeight: CGFloat = 0,
                       surfaces: [Surface] = []) {
        guard holder == .none, !isResting else { return }
        defer { if isResting { isThreat = false } }

        if case .ball(let radius) = shape, !surfaces.isEmpty {
            // 線沒有厚度：分成幾小步，每一步移動不超過半徑的一半，快速丟出的球才不會穿過去
            let travel = hypot(velocity.dx, velocity.dy) * dt
            let count = min(max(Int((travel / max(radius * 0.5, 2)).rounded(.up)), 1), 12)
            for _ in 0..<count where !isResting {
                stepBall(dt: dt / CGFloat(count), radius: radius, groundY: groundY, walls: walls,
                         floor: floor, cornerHeight: cornerHeight, surfaces: surfaces)
            }
            return
        }

        let previousBottom = position.y + halfHeight
        velocity.dy += 900 * dt
        position.x += velocity.dx * dt
        position.y += velocity.dy * dt

        let floorY = groundY - halfHeight
        let inner = floor ?? walls
        let share = cornerHeight > 0 ? min(max(1 - (floorY - position.y) / cornerHeight, 0), 1) : 1
        let minX = walls.lowerBound + (inner.lowerBound - walls.lowerBound) * share + halfWidth
        let maxX = max(minX, walls.upperBound + (inner.upperBound - walls.upperBound) * share - halfWidth)

        switch shape {
        case .ball(let radius):
            if position.x < minX { position.x = minX; velocity.dx = abs(velocity.dx) * 0.5 }
            if position.x > maxX { position.x = maxX; velocity.dx = -abs(velocity.dx) * 0.5 }
            if position.y >= floorY {
                position.y = floorY
                // 落地速度夠快才彈起來，否則貼地滾動
                velocity.dy = velocity.dy > 70 ? -velocity.dy * 0.55 : 0
                // 貼地時的滾動摩擦。數字越大球越快停下來。
                velocity.dx *= max(0, 1 - 3.2 * dt)
                if velocity.dy == 0, abs(velocity.dx) < 10 {
                    velocity = .zero
                    isResting = true
                }
            }
            rotation += velocity.dx / radius * dt

        case .sword, .gun:
            // 落下時逐漸轉平
            let flat: CGFloat = cos(rotation) >= 0 ? 0 : (rotation > 0 ? .pi : -.pi)
            rotation += (flat - rotation) * min(1, 7 * dt)
            position.x = min(max(position.x, minX), maxX)
            if position.y >= floorY {
                position.y = floorY
                rotation = flat
                velocity = .zero
                isResting = true
            }

        case .box:
            // 畫歪的方框落下時逐漸轉正
            rotation += (0 - rotation) * min(1, 7 * dt)
            position.x = min(max(position.x, minX), maxX)
            // 往下掉時碰到線就停在線上：找箱子底下、上一格還在箱底下面的線裡最高的一點
            if velocity.dy > 0, let top = Self.highestSupport(in: surfaces, from: position.x - halfWidth,
                                                              to: position.x + halfWidth, below: previousBottom - 1),
               top < groundY, position.y + halfHeight >= top {
                position.y = top - halfHeight
                rotation = 0
                velocity = .zero
                isResting = true
            } else if position.y >= floorY {
                position.y = floorY
                rotation = 0
                velocity = .zero
                isResting = true
            }

        case .ink, .barrier:
            break
        }
    }

    /// 球的一小步：重力、移動、撞線、撞牆、落地
    private mutating func stepBall(dt: CGFloat, radius: CGFloat, groundY: CGFloat,
                                   walls: ClosedRange<CGFloat>, floor: ClosedRange<CGFloat>?,
                                   cornerHeight: CGFloat, surfaces: [Surface]) {
        velocity.dy += 900 * dt
        position.x += velocity.dx * dt
        position.y += velocity.dy * dt

        // 撞線：找所有線上離球心最近的一點，從那一點把球推出去，往線裡面的速度反彈或吃掉。
        // 一次只處理最近的一點，否則先處理到旁邊線段的端點，會往斜的方向推。夾在兩條線之間時重複幾次。
        var normalSum = CGVector.zero
        for _ in 0..<3 {
            var nearest: (point: CGPoint, distance: CGFloat)?
            for surface in surfaces where surface.bounds.insetBy(dx: -radius, dy: -radius).contains(position) {
                for (a, b) in zip(surface.points, surface.points.dropFirst()) {
                    let closest = Self.closestPoint(on: a, b, to: position)
                    let distance = hypot(position.x - closest.x, position.y - closest.y)
                    if distance < (nearest?.distance ?? radius) { nearest = (closest, distance) }
                }
            }
            guard let nearest, nearest.distance > 0.0001 else { break }
            let normal = CGVector(dx: (position.x - nearest.point.x) / nearest.distance,
                                  dy: (position.y - nearest.point.y) / nearest.distance)
            position.x += normal.dx * (radius - nearest.distance)
            position.y += normal.dy * (radius - nearest.distance)
            let into = velocity.dx * normal.dx + velocity.dy * normal.dy
            if into < 0 {
                // 撞得夠快才彈起來，否則貼著線滾
                let bounce: CGFloat = into < -70 ? 0.55 : 0
                velocity.dx -= normal.dx * into * (1 + bounce)
                velocity.dy -= normal.dy * into * (1 + bounce)
            }
            normalSum.dx += normal.dx
            normalSum.dy += normal.dy
        }
        let touching = hypot(normalSum.dx, normalSum.dy) > 0.0001
        if touching {
            // 貼著線時的滾動摩擦，和在地上一樣
            let keep = max(0, 1 - 3.2 * dt)
            velocity.dx *= keep
            velocity.dy *= keep
        }

        let floorY = groundY - radius
        let inner = floor ?? walls
        let share = cornerHeight > 0 ? min(max(1 - (floorY - position.y) / cornerHeight, 0), 1) : 1
        let minX = walls.lowerBound + (inner.lowerBound - walls.lowerBound) * share + radius
        let maxX = max(minX, walls.upperBound + (inner.upperBound - walls.upperBound) * share - radius)
        if position.x < minX { position.x = minX; velocity.dx = abs(velocity.dx) * 0.5 }
        if position.x > maxX { position.x = maxX; velocity.dx = -abs(velocity.dx) * 0.5 }
        if position.y >= floorY {
            position.y = floorY
            velocity.dy = velocity.dy > 70 ? -velocity.dy * 0.55 : 0
            velocity.dx *= max(0, 1 - 3.2 * dt)
            if velocity.dy == 0, abs(velocity.dx) < 10 {
                velocity = .zero
                isResting = true
            }
        } else if touching, hypot(velocity.dx, velocity.dy) < 12,
                  normalSum.dy / hypot(normalSum.dx, normalSum.dy) < -0.5 {
            // 停在線上：貼著線、接觸方向大致朝上、幾乎不動超過 0.25 秒。
            // 斜坡上的球只有換方向的那一下會慢，不會停；平的線和凹處會停。
            slowTime += dt
            if slowTime > 0.25 {
                velocity = .zero
                isResting = true
                slowTime = 0
            }
        } else {
            slowTime = 0
        }
        rotation += velocity.dx / radius * dt
    }

    /// 線段 ab 上離 p 最近的點
    static func closestPoint(on a: CGPoint, _ b: CGPoint, to p: CGPoint) -> CGPoint {
        let abx = b.x - a.x, aby = b.y - a.y
        let lengthSquared = abx * abx + aby * aby
        guard lengthSquared > 0 else { return a }
        let t = min(max(((p.x - a.x) * abx + (p.y - a.y) * aby) / lengthSquared, 0), 1)
        return CGPoint(x: a.x + abx * t, y: a.y + aby * t)
    }

    /// 在 x 介於 from 和 to 之間的線段裡，找低於 below（螢幕座標比它大）的最高一點。沒有回傳 nil。
    /// 比 LinePath.steepAngle 陡的線段不算：箱子不會停在陡坡或直線上，會從旁邊掉下去。
    static func highestSupport(in surfaces: [Surface], from: CGFloat, to: CGFloat, below: CGFloat) -> CGFloat? {
        var best: CGFloat?
        for surface in surfaces where surface.bounds.maxX >= from && surface.bounds.minX <= to
            && surface.bounds.maxY >= below {
            for (a, b) in zip(surface.points, surface.points.dropFirst()) {
                let low = max(min(a.x, b.x), from), high = min(max(a.x, b.x), to)
                guard low <= high, atan2(abs(b.y - a.y), abs(b.x - a.x)) <= LinePath.steepAngle else { continue }
                // 線段在箱子寬度內那一部分的兩端，取比較高的那一端
                func y(at x: CGFloat) -> CGFloat { a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x) }
                let top = min(y(at: low), y(at: high))
                guard top >= below else { continue }
                if best == nil || top < best! { best = top }
            }
        }
        return best
    }
}
