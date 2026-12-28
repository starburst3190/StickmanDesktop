import SwiftUI

/// 開場的文字
enum WelcomeText {
    static let title = "破格火柴人"
    static let skip = "跳過"
    static let instruction = "沿著虛線描出火柴人"
    /// 火柴人活過來之後一句一句說的話
    static let lines: [String] = [
        "嗨，謝謝你把我畫出來。",
        "在桌面上畫線，線會留下來，我會爬上去走走。",
        "畫個圓會變成球，畫個方框會變成箱子，可以拖著走，也可以丟出去。",
        "畫錯的東西，長按一下就能刪掉。",
        "名稱前有藍點的 icon，點了我會跳過去幫你打開。",
        "點下面的「遊樂場」可以換到對抗模式，換過去我就是你的對手了。",
    ]
    /// 講到模式切換的是第幾句：這一句火柴人看著模式切換按鈕，按鈕外面有提示的圈
    static let modeLine = 5
    static let next = "點一下繼續"
}

/// 開場描的火柴人：用真的火柴人站好的骨架，放大畫在畫面中間
struct WelcomeFigure {
    /// 描的順序
    enum Part: Int, CaseIterable {
        case head, torso, backArm, frontArm, backLeg, frontLeg
    }

    /// 站好、腳在原點、面向右邊的骨架
    static let skeleton = StickmanSkeleton(pose: .standing(breath: 0), feet: .zero, facing: 1)
    /// 頭頂到腳底的高度（原本大小）
    static let height: CGFloat = -(skeleton.head.y - StickmanSkeleton.headRadius)
    /// 放大之後的高度
    static let bigHeight: CGFloat = 220
    /// 標題的中心在放大的火柴人頭頂上方多遠
    static let titleGap: CGFloat = 130
    static let bigScale: CGFloat = bigHeight / height
    /// 頭的圓用幾個點表示（頭尾是同一個點）
    static let headPoints = 49

    /// 一段在原本大小、腳在原點時的形狀。頭是從正上方順時針繞一圈。
    static func shape(_ part: Part) -> [CGPoint] {
        let s = skeleton
        switch part {
        case .head:
            return circle(center: s.head, radius: StickmanSkeleton.headRadius, startAngle: -.pi / 2, direction: 1)
        case .torso: return [s.neck, s.hip]
        case .backArm: return [s.shoulder, s.backElbow, s.backHand]
        case .frontArm: return [s.shoulder, s.frontElbow, s.frontHand]
        case .backLeg: return [s.hip, s.backKnee, s.backFoot]
        case .frontLeg: return [s.hip, s.frontKnee, s.frontFoot]
        }
    }

    static func circle(center: CGPoint, radius: CGFloat, startAngle: CGFloat, direction: CGFloat) -> [CGPoint] {
        (0..<headPoints).map { i in
            let a = startAngle + direction * 2 * .pi * CGFloat(i) / CGFloat(headPoints - 1)
            return CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
        }
    }

    /// 放大的火柴人腳底的位置：標題、火柴人、說明文字整組放在狀態列和 dock 中間
    static func bigFeet(layout: DeskLayout, x: CGFloat) -> CGPoint {
        let top = layout.safeTop + 20, bottom = layout.dockFrame.minY - 24
        // 標題、火柴人、說明。標題離火柴人遠一點，描頭的時候鉛筆（長 96 點）才不會蓋到標題。
        let block = titleGap + 20 + bigHeight + 60
        let blockTop = top + max(0, (bottom - top - block) / 2)
        return CGPoint(x: x, y: blockTop + titleGap + 20 + bigHeight)
    }

    /// 把原本大小、腳在原點的點，換到腳在 feet、放大 scale 倍的位置
    static func place(_ points: [CGPoint], feet: CGPoint, scale: CGFloat) -> [CGPoint] {
        points.map { CGPoint(x: feet.x + $0.x * scale, y: feet.y + $0.y * scale) }
    }

    /// 沿著折線平均取 count 個點
    static func resample(_ points: [CGPoint], count: Int) -> [CGPoint] {
        guard points.count > 1, count > 1 else { return Array(repeating: points.first ?? .zero, count: max(count, 1)) }
        var cumulative: [CGFloat] = [0]
        for (a, b) in zip(points, points.dropFirst()) { cumulative.append(cumulative.last! + hypot(b.x - a.x, b.y - a.y)) }
        let total = cumulative.last!
        guard total > 0 else { return Array(repeating: points[0], count: count) }
        var result: [CGPoint] = []
        var segment = 0
        for i in 0..<count {
            let d = total * CGFloat(i) / CGFloat(count - 1)
            while segment < points.count - 2 && cumulative[segment + 1] < d { segment += 1 }
            let span = cumulative[segment + 1] - cumulative[segment]
            let t = span > 0 ? (d - cumulative[segment]) / span : 0
            let a = points[segment], b = points[segment + 1]
            result.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return result
    }

    static func length(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    static func centroid(_ points: [CGPoint]) -> CGPoint {
        let n = CGFloat(max(points.count, 1))
        return CGPoint(x: points.reduce(0) { $0 + $1.x } / n, y: points.reduce(0) { $0 + $1.y } / n)
    }
}

/// 桌面上的東西現在顯示多少（0...1）。描完火柴人之後桌面一開始是空的，東西再依序出現。
struct DeskReveal: Equatable {
    /// dock 的底
    var dock: CGFloat = 1
    /// 格線上的 icon（連名稱、藍點和紅色數字），順序和 AppIcon.grid 一樣
    var grid = [CGFloat](repeating: 1, count: AppIcon.grid.count)
    /// dock 上的 icon，順序和 AppIcon.dock 一樣
    var dockIcons = [CGFloat](repeating: 1, count: AppIcon.dock.count)
    /// 模式切換和「清空」按鈕
    var buttons: CGFloat = 1

    /// 全部都看得到：平常的樣子
    static let shown = DeskReveal()
    static let hidden = DeskReveal(dock: 0, grid: AppIcon.grid.map { _ in 0 }, dockIcons: AppIcon.dock.map { _ in 0 }, buttons: 0)

    /// 每個東西都從現在的程度往完全顯示靠近 amount（0...1）
    func towardShown(_ amount: CGFloat) -> DeskReveal {
        DeskReveal(dock: lerp(dock, 1, amount), grid: grid.map { lerp($0, 1, amount) },
                   dockIcons: dockIcons.map { lerp($0, 1, amount) }, buttons: lerp(buttons, 1, amount))
    }
}

/// 第一次打開（或在筆記面板點「重看開場」）時的開場：
/// 沿著虛線一段一段描出火柴人，描歪了會被拉到正確的位置；描完火柴人縮小落到地面，用對話泡泡介紹玩法。
/// 開場進行時所有的觸控都交給這裡，不會畫到桌面上。
struct WelcomeFlow {
    enum Phase: Equatable {
        case tracing
        /// 描完了：停一下、張開眼睛，然後縮小落到地面，接著 icon 依序出現（iconsFadeIn）
        case alive(start: Date)
        /// 第 line 句對話泡泡，從 start 開始顯示
        case talking(line: Int, start: Date)
        /// 最後一句被點掉，泡泡收起來
        case closing(start: Date)
    }

    /// 一段描好的筆畫：從手畫的樣子（重新取樣過）在 settleTime 內變成正確的形狀
    struct Traced {
        var from: [CGPoint]
        var to: [CGPoint]
        var start: Date
        /// 手指實際畫的點，沒有重新取樣。描完六段時存成「你畫的它」。
        var drawn: [CGPoint] = []
    }

    static let openTime: TimeInterval = 0.5
    static let settleTime: TimeInterval = 0.3
    /// 描完之後停多久才開始縮小（這段時間裡眼睛張開）
    static let pauseBeforeShrink: TimeInterval = 0.8
    static let shrinkTime: TimeInterval = 0.9
    /// 描完之後桌面先是空的，火柴人落地後 icon 才依序出現。false 的話 icon 一直都在，紙退掉就看得到。
    static let iconsFadeIn = true
    /// 每個 icon 淡入的時間，和相鄰兩個差多久開始
    static let iconFadeTime: TimeInterval = 0.3
    static let iconStagger: TimeInterval = 0.06
    /// 從落地算起，dock 的 icon 和按鈕什麼時候開始出現：前一批的最後一個出現到一半時接著開始
    static let dockIconsStart = iconStagger * Double(AppIcon.grid.count - 1) + iconFadeTime / 2
    static let buttonsStart = dockIconsStart + iconStagger * Double(AppIcon.dock.count - 1) + iconFadeTime / 2
    /// 從落地到全部出現
    static let revealTime = buttonsStart + iconFadeTime
    /// 泡泡出現多久之後點一下才會換下一句，避免連點跳過
    static let bubbleMinimumShow: TimeInterval = 0.45
    static let closeTime: TimeInterval = 0.3
    /// 太短不算的筆畫淡出的時間
    static let rejectFade: TimeInterval = 0.4
    /// 一筆至少要畫目標長度的這個比例才算
    static let minimumShare: CGFloat = 0.3
    static let minimumLength: CGFloat = 24
    /// 一筆的中心離目標的中心超過這個距離就不算（畫到別的地方去了）
    static let maximumOffset: CGFloat = 110
    static let lineCount = WelcomeText.lines.count

    let start: Date
    /// 第一次打開 App 時的開場：紙從第一幀就蓋住桌面，不淡入。從筆記重看時是 false，紙淡入蓋上去。
    let coversFromStart: Bool
    /// 這次開場的 icon 要不要依序出現。平常就是 iconsFadeIn，測試時可以換。
    let fadesIcons: Bool
    /// 放大的火柴人腳底的位置，和真的火柴人腳底的位置
    let bigFeet: CGPoint
    let smallFeet: CGPoint
    var phase: Phase = .tracing
    var traced: [Traced] = []
    /// 按了「跳過」時的樣子：收起來的 closeTime 內從這裡淡出
    struct Skip {
        /// 按下時縮小到哪裡、標題還剩多少
        var shrink: CGFloat
        var title: CGFloat
        /// 按下時還在描（虛線要一起淡出）
        var tracing: Bool
        /// 按下時正在說的那一句，沒在說話是 nil
        var line: Int?
        /// 按下時桌面上的東西顯示多少
        var reveal: DeskReveal
    }
    private(set) var skipped: Skip?
    /// 正在畫的一筆
    var live: [CGPoint] = []
    /// 不算的筆畫，淡出中
    var rejected: [(points: [CGPoint], start: Date)] = []

    init(start: Date, layout: DeskLayout, feetX: CGFloat, coversFromStart: Bool = false,
         fadesIcons: Bool = WelcomeFlow.iconsFadeIn) {
        self.start = start
        self.coversFromStart = coversFromStart
        self.fadesIcons = fadesIcons
        // 放大的火柴人在畫面中間；描完之後斜斜地縮到真的火柴人站的地方
        bigFeet = WelcomeFigure.bigFeet(layout: layout, x: layout.size.width / 2)
        smallFeet = CGPoint(x: feetX, y: layout.groundY)
    }

    /// 目前要描的那一段。描完了是 nil。
    var currentPart: WelcomeFigure.Part? { WelcomeFigure.Part(rawValue: traced.count) }

    /// 一段放大之後的目標形狀
    func target(_ part: WelcomeFigure.Part) -> [CGPoint] {
        WelcomeFigure.place(WelcomeFigure.shape(part), feet: bigFeet, scale: WelcomeFigure.bigScale)
    }

    /// 火柴人還沒活過來（描的時候，和縮小落地之前）：真的火柴人先不畫
    func hidesStickman(now: Date) -> Bool {
        switch phase {
        case .tracing: return true
        case .alive(let start): return now.timeIntervalSince(start) < Self.pauseBeforeShrink + Self.shrinkTime
        case .talking, .closing: return false
        }
    }

    /// 描完之後多久開始說第一句話
    var aliveTime: TimeInterval {
        Self.pauseBeforeShrink + Self.shrinkTime + (fadesIcons ? Self.revealTime : 0)
    }

    /// 桌面上的東西現在顯示多少
    func reveal(now: Date) -> DeskReveal {
        guard fadesIcons else { return .shown }
        switch phase {
        case .tracing:
            // 從筆記重看時紙是慢慢蓋上來的，完全蓋住之後才把桌面清空
            return now.timeIntervalSince(start) < Self.openTime ? .shown : .hidden
        case .alive(let start):
            let elapsed = now.timeIntervalSince(start)
            let shrinking = CGFloat((elapsed - Self.pauseBeforeShrink) / Self.shrinkTime)
            let landed = elapsed - Self.pauseBeforeShrink - Self.shrinkTime
            func amount(from start: TimeInterval) -> CGFloat {
                smoothstep(0, 1, CGFloat((landed - start) / Self.iconFadeTime))
            }
            // dock 的底在火柴人落地之前就要出現，它才有地方站
            return DeskReveal(dock: smoothstep(0.35, 0.85, shrinking),
                              grid: AppIcon.grid.indices.map { amount(from: Self.iconStagger * Double($0)) },
                              dockIcons: AppIcon.dock.indices.map { amount(from: Self.dockIconsStart + Self.iconStagger * Double($0)) },
                              buttons: amount(from: Self.buttonsStart))
        case .talking:
            return .shown
        case .closing:
            // 跳過：還沒出現的一起出現，和紙淡出的時間一樣
            return skipped?.reveal.towardShown(1 - fade(now: now)) ?? .shown
        }
    }

    // MARK: 觸控

    /// 手指按下。對話中點一下是換下一句；回傳 true 表示最後一句被點掉，開場要收起來了。
    mutating func touchDown(at point: CGPoint, now: Date) -> Bool {
        switch phase {
        case .tracing:
            live = [point]
        case .talking(let line, let start):
            guard now.timeIntervalSince(start) >= Self.bubbleMinimumShow else { return false }
            if line + 1 < Self.lineCount {
                phase = .talking(line: line + 1, start: now)
            } else {
                phase = .closing(start: now)
                return true
            }
        case .alive, .closing:
            break
        }
        return false
    }

    /// 按「跳過」：直接收起來。已經在收了就不理，回傳 false。
    mutating func skip(now: Date) -> Bool {
        if case .closing = phase { return false }
        var line: Int?
        if case .talking(let current, _) = phase { line = current }
        let shrunk = shrink(now: now)
        // 紙還完全蓋著的時候，底下的東西直接放回去，紙退掉就看得到
        skipped = Skip(shrink: shrunk, title: titleAmount(now: now), tracing: phase == .tracing, line: line,
                       reveal: shrunk > 0 ? reveal(now: now) : .shown)
        live = []
        phase = .closing(start: now)
        return true
    }

    /// 收起來的時候整個開場淡出的程度：跳過時從 1 到 0，平常（最後一句點掉）一直是 1
    func fade(now: Date) -> CGFloat {
        guard case .closing(let start) = phase, skipped != nil else { return 1 }
        return 1 - smoothstep(0, 1, CGFloat(now.timeIntervalSince(start) / Self.closeTime))
    }

    mutating func touchMoved(to point: CGPoint) {
        guard case .tracing = phase, let last = live.last else { return }
        if hypot(point.x - last.x, point.y - last.y) >= 2 { live.append(point) }
    }

    /// 手指放開：這一筆夠長、在目標附近就算這一段，不然淡出
    mutating func touchUp(now: Date) {
        defer { live = [] }
        guard case .tracing = phase, let part = currentPart, live.count > 1 else { return }
        let goal = target(part)
        let drawn = WelcomeFigure.length(live)
        let center = WelcomeFigure.centroid(live), goalCenter = WelcomeFigure.centroid(goal)
        guard drawn >= max(Self.minimumLength, WelcomeFigure.length(goal) * Self.minimumShare),
              hypot(center.x - goalCenter.x, center.y - goalCenter.y) <= Self.maximumOffset else {
            rejected.append((live, now))
            return
        }
        traced.append(Traced(from: [], to: [], start: now, drawn: live))
        let index = traced.count - 1
        if part == .head {
            // 頭：從這一筆開始的角度、照這一筆繞的方向畫一整圈
            let c = WelcomeFigure.place([WelcomeFigure.skeleton.head], feet: bigFeet, scale: WelcomeFigure.bigScale)[0]
            let startAngle = atan2(live[0].y - c.y, live[0].x - c.x)
            var turn: CGFloat = 0
            for (a, b) in zip(live, live.dropFirst()) {
                var d = atan2(b.y - c.y, b.x - c.x) - atan2(a.y - c.y, a.x - c.x)
                if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
                turn += d
            }
            let to = WelcomeFigure.circle(center: c, radius: StickmanSkeleton.headRadius * WelcomeFigure.bigScale,
                                          startAngle: startAngle, direction: turn >= 0 ? 1 : -1)
            traced[index].to = to
            traced[index].from = WelcomeFigure.resample(live, count: to.count)
        } else {
            // 線：照畫的方向對上目標的頭尾
            let count = 32
            var to = WelcomeFigure.resample(goal, count: count)
            let first = live[0], last = live[live.count - 1]
            let same = hypot(first.x - to[0].x, first.y - to[0].y) + hypot(last.x - to[count - 1].x, last.y - to[count - 1].y)
            let flipped = hypot(first.x - to[count - 1].x, first.y - to[count - 1].y) + hypot(last.x - to[0].x, last.y - to[0].y)
            if flipped < same { to.reverse() }
            traced[index].to = to
            traced[index].from = WelcomeFigure.resample(live, count: count)
        }
        if currentPart == nil { phase = .alive(start: now) }
    }

    mutating func cancelTouch() {
        live = []
    }

    // MARK: 每格

    /// 回傳 true 表示開場結束了
    mutating func update(now: Date) -> Bool {
        rejected.removeAll { now.timeIntervalSince($0.start) > Self.rejectFade }
        switch phase {
        case .alive(let start):
            if now.timeIntervalSince(start) >= aliveTime {
                phase = .talking(line: 0, start: now)
            }
        case .closing(let start):
            return now.timeIntervalSince(start) >= Self.closeTime
        case .tracing, .talking:
            break
        }
        return false
    }

    /// 一段描好的筆畫現在的樣子（校正動畫中是在手畫的和正確的之間）
    func shown(_ traced: Traced, now: Date) -> [CGPoint] {
        let t = smoothstep(0, 1, CGFloat(now.timeIntervalSince(traced.start) / Self.settleTime))
        return zip(traced.from, traced.to).map { CGPoint(x: $0.x + ($1.x - $0.x) * t, y: $0.y + ($1.y - $0.y) * t) }
    }

    /// 標題和說明文字：描完就在 0.3 秒內淡掉，不和縮小中的火柴人、icon 疊在一起
    func titleAmount(now: Date) -> CGFloat {
        if case .closing = phase { return skipped?.title ?? 0 }
        guard case .alive(let start) = phase else { return phase == .tracing ? 1 : 0 }
        return 1 - smoothstep(0, 1, CGFloat(now.timeIntervalSince(start) / 0.3))
    }

    /// 縮小落地的進度，0...1。描的時候是 0。
    func shrink(now: Date) -> CGFloat {
        switch phase {
        case .tracing: return 0
        case .alive(let start):
            return smoothstep(0, 1, CGFloat((now.timeIntervalSince(start) - Self.pauseBeforeShrink) / Self.shrinkTime))
        case .talking: return 1
        case .closing: return skipped?.shrink ?? 1
        }
    }
}

/// 開場的畫面：描的時候是紙色的底、標題、虛線和鉛筆；之後是火柴人頭上的對話泡泡。
/// 點擊由 DeskWorld 交給 WelcomeFlow 處理。
struct WelcomeView: View {
    let layout: DeskLayout
    let world: DeskWorld

    private static let limbWidth: CGFloat = 3.5
    private static let headWidth: CGFloat = 3

    var body: some View {
        if let flow = world.welcome {
            let now = world.now
            let opening = smoothstep(0, 1, CGFloat(now.timeIntervalSince(flow.start) / WelcomeFlow.openTime))
            let shrink = flow.shrink(now: now)
            let fade = flow.fade(now: now)
            // 紙色的底在縮小的時候退掉；按了跳過就一起淡出
            let sheet = (flow.coversFromStart ? 1 : opening) * (1 - shrink) * fade
            ZStack(alignment: .topLeading) {
                // 描的時候是一張不透明的紙，標題不會和底下的 icon 名稱疊在一起
                Color.paper.opacity(sheet)
                    .frame(width: layout.size.width, height: layout.size.height)
                if flow.hidesStickman(now: now) || (flow.skipped != nil && shrink < 1) {
                    titles(flow: flow, amount: opening * flow.titleAmount(now: now) * fade)
                    Canvas { context, _ in drawFigure(flow, now: now, in: &context) }
                        .frame(width: layout.size.width, height: layout.size.height)
                        .opacity(opening * fade)
                }
                bubble(flow: flow, now: now)
                skipButton(opening: opening * fade)
            }
            .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
            .allowsHitTesting(false)
        } else if world.isWelcomeDue {
            // 第一次打開、開場還沒開始的那一兩幀：先用紙蓋住，不讓桌面閃一下
            Color.paper
                .frame(width: layout.size.width, height: layout.size.height)
                .allowsHitTesting(false)
        }
    }

    // MARK: 描的畫面

    private func titles(flow: WelcomeFlow, amount: CGFloat) -> some View {
        let figureTop = flow.bigFeet.y - WelcomeFigure.bigHeight
        let step = min(flow.traced.count + 1, WelcomeFigure.Part.allCases.count)
        return ZStack(alignment: .topLeading) {
            Text(WelcomeText.title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Color.ink)
                .position(x: layout.size.width / 2, y: figureTop - WelcomeFigure.titleGap)
            VStack(spacing: 4) {
                Text(WelcomeText.instruction)
                    .font(.system(size: 15, weight: .medium))
                    .opacity(0.75)
                Text("\(step) / \(WelcomeFigure.Part.allCases.count)")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .opacity(0.45)
            }
            .foregroundStyle(Color.ink)
            .position(x: layout.size.width / 2, y: flow.bigFeet.y + 38)
        }
        .opacity(amount)
    }

    private func drawFigure(_ flow: WelcomeFlow, now: Date, in context: inout GraphicsContext) {
        let shrink = flow.shrink(now: now)
        // 縮小時整個火柴人從放大的位置移到真的火柴人的位置
        let big = flow.bigFeet, small = flow.smallFeet
        let scale: CGFloat = WelcomeFigure.bigScale + (1 - WelcomeFigure.bigScale) * shrink
        let ratio: CGFloat = scale / WelcomeFigure.bigScale
        let feet = CGPoint(x: big.x + (small.x - big.x) * shrink, y: big.y + (small.y - big.y) * shrink)
        func move(_ points: [CGPoint]) -> [CGPoint] {
            guard shrink > 0 else { return points }
            return points.map { p -> CGPoint in
                let dx: CGFloat = (p.x - big.x) * ratio, dy: CGFloat = (p.y - big.y) * ratio
                return CGPoint(x: feet.x + dx, y: feet.y + dy)
            }
        }
        // 線的粗細：放大時粗一點，縮到原本大小時和真的火柴人一樣
        let thick = 1.7 + (1 - 1.7) * shrink
        let limb = StrokeStyle(lineWidth: Self.limbWidth * thick, lineCap: .round, lineJoin: .round)
        let headLine = Self.headWidth * thick

        // 還沒描的段：虛線。正在描的那段是藍色，之後的段淡淡的。描到一半按跳過時跟著淡出。
        if flow.phase == .tracing || flow.skipped?.tracing == true {
            for part in WelcomeFigure.Part.allCases where part.rawValue >= flow.traced.count {
                let isCurrent = part.rawValue == flow.traced.count
                let pulse = 0.75 + 0.25 * sin(CGFloat(now.timeIntervalSince(flow.start)) * 4)
                let color = isCurrent ? Color.newDot.opacity(pulse) : Color.ink.opacity(0.18)
                context.stroke(path(flow.target(part)),
                               with: .color(color),
                               style: StrokeStyle(lineWidth: isCurrent ? 3 : 2.5, lineCap: .round, dash: [7, 7]))
            }
        }
        // 描好的段：先畫四肢，頭蓋在上面（和真的火柴人一樣）
        for traced in flow.traced.dropFirst() {
            context.stroke(path(move(flow.shown(traced, now: now))), with: .color(.ink), style: limb)
        }
        if let head = flow.traced.first {
            let points = move(flow.shown(head, now: now))
            let settled = now.timeIntervalSince(head.start) >= WelcomeFlow.settleTime
            let headPath = path(points, closed: settled)
            if settled { context.fill(headPath, with: .color(.paper)) }
            context.stroke(headPath, with: .color(.ink),
                           style: StrokeStyle(lineWidth: headLine, lineCap: .round, lineJoin: .round))
            if case .alive(let start) = flow.phase {
                drawEyes(flow: flow, center: WelcomeFigure.centroid(Array(points.dropLast())), scale: scale,
                         opened: CGFloat(now.timeIntervalSince(start)), in: &context)
            }
        }
        // 不算的筆畫淡出
        for reject in flow.rejected {
            let fade = 1 - CGFloat(now.timeIntervalSince(reject.start) / WelcomeFlow.rejectFade)
            context.stroke(path(reject.points), with: .color(Color.ink.opacity(0.5 * fade)),
                           style: StrokeStyle(lineWidth: Self.limbWidth * thick, lineCap: .round, lineJoin: .round))
        }
        // 正在畫的一筆和鉛筆
        if !flow.live.isEmpty {
            context.stroke(path(flow.live), with: .color(.ink), style: limb)
        }
        if case .tracing = flow.phase, let part = flow.currentPart {
            let bob = flow.live.isEmpty ? 3 * sin(CGFloat(now.timeIntervalSince(flow.start)) * 3) : 0
            let goal = flow.target(part)
            let rest = goal[0]
            let tip = flow.live.last ?? CGPoint(x: rest.x, y: rest.y + bob)
            drawPencil(tip: tip, along: Self.pencilDirection(goal), in: &context)
        }
    }

    /// 張開眼睛：描完之後 0.25 秒張開。位置和真的火柴人一樣（往看的方向偏一點）。
    private func drawEyes(flow: WelcomeFlow, center: CGPoint, scale: CGFloat, opened: CGFloat,
                          in context: inout GraphicsContext) {
        let open = smoothstep(0.25, 0.45, opened)
        guard open > 0 else { return }
        let skeleton = world.stickman.skeleton(groundY: layout.groundY)
        let gaze = world.stickman.gaze(from: skeleton.head)
        var shift = CGVector(dx: gaze.dx * 2.6, dy: gaze.dy * 2.6)
        let reach = hypot(shift.dx, shift.dy)
        if reach > 3.2 { shift = CGVector(dx: shift.dx / reach * 3.2, dy: shift.dy / reach * 3.2) }
        let eyesAt = CGPoint(x: center.x + shift.dx * scale, y: center.y + shift.dy * scale)
        for side in [-1.0, 1.0] {
            let r = 1.3 * scale
            let eye = CGRect(x: eyesAt.x + side * 2.3 * scale - r, y: eyesAt.y - r * open, width: 2 * r, height: 2 * r * open)
            context.fill(Path(ellipseIn: eye), with: .color(.ink))
        }
    }

    /// 鉛筆筆身從筆尖往哪個方向伸出去（單位向量）：和這一段起筆的方向錯開 120 度，
    /// 兩個可能的方向裡選比較偏右的（拿筆的手在右邊），筆身才不會蓋住要描的虛線
    static func pencilDirection(_ goal: [CGPoint]) -> CGVector {
        let a = goal[0], b = goal[min(goal.count - 1, max(1, goal.count / 4))]
        let len = max(hypot(b.x - a.x, b.y - a.y), 0.001)
        let back = CGVector(dx: -(b.x - a.x) / len, dy: -(b.y - a.y) / len)
        func turn(_ v: CGVector, _ angle: CGFloat) -> CGVector {
            CGVector(dx: v.dx * cos(angle) - v.dy * sin(angle), dy: v.dx * sin(angle) + v.dy * cos(angle))
        }
        let one = turn(back, .pi / 3), other = turn(back, -.pi / 3)
        return one.dx >= other.dx ? one : other
    }

    /// 鉛筆：筆尖在 tip，筆身往 direction 伸出去
    private func drawPencil(tip: CGPoint, along direction: CGVector, in context: inout GraphicsContext) {
        let length: CGFloat = 96, width: CGFloat = 13
        // u 是從筆的尾端指向筆尖的方向
        let ux: CGFloat = -direction.dx, uy: CGFloat = -direction.dy
        let px = -uy, py = ux
        let base = CGPoint(x: tip.x - ux * length, y: tip.y - uy * length)
        func at(_ along: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: base.x + ux * along + px * side, y: base.y + uy * along + py * side)
        }
        let w = width / 2, cone = width * 1.3, eraser = width * 0.7
        var rubber = Path(); rubber.addLines([at(0, -w), at(eraser, -w), at(eraser, w), at(0, w)]); rubber.closeSubpath()
        var body = Path(); body.addLines([at(eraser, -w), at(length - cone, -w), at(length - cone, w), at(eraser, w)]); body.closeSubpath()
        var wood = Path(); wood.addLines([at(length - cone, -w), at(length, 0), at(length - cone, w)]); wood.closeSubpath()
        var lead = Path(); lead.addLines([at(length - cone * 0.35, -w * 0.35), at(length, 0), at(length - cone * 0.35, w * 0.35)]); lead.closeSubpath()
        context.fill(rubber, with: .color(Color(red: 0.93, green: 0.55, blue: 0.6)))
        context.fill(body, with: .color(AppIcon.grid[1].color))
        context.fill(wood, with: .color(Color(red: 0.96, green: 0.85, blue: 0.68)))
        context.fill(lead, with: .color(.ink))
        let outline = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
        for part in [rubber, body, wood] { context.stroke(part, with: .color(.ink), style: outline) }
    }

    private func path(_ points: [CGPoint], closed: Bool = false) -> Path {
        var path = Path()
        path.addLines(points)
        if closed { path.closeSubpath() }
        return path
    }

    // MARK: 對話泡泡

    @ViewBuilder
    private func bubble(flow: WelcomeFlow, now: Date) -> some View {
        switch flow.phase {
        case .talking(let line, let start):
            bubbleView(line: line, amount: smoothstep(0, 1, CGFloat(now.timeIntervalSince(start) / 0.25)),
                       pulse: line == WelcomeText.modeLine, now: now)
        case .closing(let start):
            // 最後一句點掉，或說話中按跳過：那一句收起來。描的時候按跳過沒有泡泡。
            if let line = flow.skipped == nil ? WelcomeFlow.lineCount - 1 : flow.skipped?.line {
                bubbleView(line: line,
                           amount: 1 - smoothstep(0, 1, CGFloat(now.timeIntervalSince(start) / WelcomeFlow.closeTime)),
                           pulse: false, now: now)
            }
        case .tracing, .alive:
            EmptyView()
        }
    }

    /// 右上角的「跳過」，開場的每個階段都在（最後一句點掉之後跟著收起來）
    @ViewBuilder
    private func skipButton(opening: CGFloat) -> some View {
        if world.welcome.map({ $0.skipped != nil || !isClosing($0.phase) }) == true {
            let frame = layout.welcomeSkipFrame
            Text(WelcomeText.skip)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.ink.opacity(0.7))
                .frame(width: frame.width, height: frame.height)
                .background(Color.ink.opacity(0.07), in: Capsule())
                .position(x: frame.midX, y: frame.midY)
                .opacity(opening)
        }
    }

    private func isClosing(_ phase: WelcomeFlow.Phase) -> Bool {
        if case .closing = phase { return true }
        return false
    }

    private func bubbleView(line: Int, amount: CGFloat, pulse: Bool, now: Date) -> some View {
        let head = world.stickman.skeleton(groundY: layout.groundY).head
        let frame = layout.welcomeBubbleFrame(head: head)
        // 尾巴指向頭，但不超出泡泡圓角
        let tailX = min(max(head.x, frame.minX + 24), frame.maxX - 24)
        let pill = layout.pageDotsFrame
        let ring = CGFloat(now.timeIntervalSince(world.welcome?.start ?? now).truncatingRemainder(dividingBy: 1.6) / 1.6)
        return ZStack(alignment: .topLeading) {
            if pulse {
                Capsule()
                    .stroke(Color.newDot.opacity((1 - ring) * 0.9 * amount), lineWidth: 2)
                    .frame(width: pill.width + 6 + 18 * ring, height: pill.height + 6 + 18 * ring)
                    .position(x: pill.midX, y: pill.midY)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(WelcomeText.lines[line])
                    .font(.system(size: 15, weight: .medium))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(WelcomeText.next)
                    .font(.system(size: 11, weight: .medium))
                    .opacity(0.45)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(width: frame.width)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.ink.opacity(0.12), lineWidth: 1) }
            .shadow(color: Color.ink.opacity(0.18 * amount), radius: 14, y: 6)
            // 泡泡的下緣固定在 frame 的下緣，往上長
            .frame(width: frame.width, height: frame.height, alignment: .bottom)
            .position(x: frame.midX, y: frame.midY + 6 * (1 - amount))
            .opacity(amount)
            // 尾巴從泡泡下緣伸到頭的上方
            let tipY = head.y - StickmanSkeleton.headRadius - 5
            BubbleTail(tip: CGPoint(x: head.x - tailX + 9, y: max(10, tipY - frame.maxY)))
                .fill(Color.paper, style: FillStyle())
                .overlay {
                    BubbleTail(tip: CGPoint(x: head.x - tailX + 9, y: max(10, tipY - frame.maxY)), open: true)
                        .stroke(Color.ink.opacity(0.12), lineWidth: 1)
                }
                .frame(width: 18, height: max(10, tipY - frame.maxY))
                .position(x: tailX, y: frame.maxY - 1 + max(10, tipY - frame.maxY) / 2)
                .opacity(amount)
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }
}

/// 泡泡下面的尾巴：上緣寬 18 點接在泡泡上，尖端在 tip（以這個形狀的左上角為原點）。
/// open 為 true 時只畫兩條斜邊，用來描邊（上緣和泡泡相接，不畫線）。
private struct BubbleTail: Shape {
    var tip: CGPoint
    var open = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let end = CGPoint(x: rect.minX + tip.x, y: rect.minY + tip.y)
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: end, control: CGPoint(x: rect.minX + 6, y: rect.minY + tip.y * 0.6))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - 4, y: rect.minY + tip.y * 0.5))
        if !open { path.closeSubpath() }
        return path
    }
}
