import SwiftUI

/// 每一格更新 DeskWorld 並畫出火柴人、物件和筆畫
struct WorldView: View {
    let world: DeskWorld
    let layout: DeskLayout

    private let inkStyle = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, _ in
                // 火柴人畫的記號在最底下，物件和火柴人都蓋在上面
                if world.mode == .sandbox { drawTally(in: &context) }
                drawFadingStrokes(in: &context)
                if world.mode == .challenge { drawHints(in: &context) }
                drawItems(in: &context, held: false)
                // 開場描火柴人的時候，真的火柴人還沒出現
                if !world.hidesStickman {
                    drawStickman(in: &context)
                    drawSleepMarks(in: &context)
                }
                if world.mode == .challenge { drawShield(in: &context) }
                // 拿在手上的劍畫在火柴人前面
                drawItems(in: &context, held: true)
                // 長按選取的東西蓋在所有東西上面
                drawSelection(in: &context)
                if world.mode == .challenge { drawBattle(in: &context) }
                drawShots(in: &context)
                drawBlasts(in: &context)
                drawFingerRing(in: &context)
                drawRipples(in: &context)
                drawPauseStrokes(in: &context)
                drawLiveStroke(in: &context)
            }
            .onChange(of: timeline.date) { _, now in
                world.update(now: now, layout: layout)
            }
        }
        .allowsHitTesting(false)
    }

    private func path(through points: [CGPoint], closed: Bool = false) -> Path {
        var path = Path()
        path.addLines(points)
        if closed { path.closeSubpath() }
        return path
    }

    private func drawItems(in context: inout GraphicsContext, held: Bool) {
        // 選取的東西另外畫在最上面
        for item in world.items where (item.holder == .stickman) == held && item.id != world.selection?.id {
            // 擋板擋到子彈時閃紅色
            let color = item.flash > 0.05 ? Color.warning : Color.ink
            for stroke in item.worldStrokes {
                context.stroke(path(through: stroke.points, closed: stroke.isClosed),
                               with: .color(color), style: inkStyle)
            }
        }
    }

    /// 長按選取的東西：其他東西變暗，它放大一點、加上陰影
    private func drawSelection(in context: inout GraphicsContext) {
        guard let selection = world.selection,
              let item = world.items.first(where: { $0.id == selection.id }) else { return }
        let amount = world.selectionAmount
        context.fill(Path(CGRect(origin: .zero, size: layout.size)), with: .color(Color.ink.opacity(0.12 * max(0, amount))))

        let points = item.worldStrokes.flatMap(\.points)
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return }
        let center = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        let scale = 1 + 0.08 * amount
        context.drawLayer { layer in
            let lift = max(0, amount)
            layer.addFilter(.shadow(color: Color.ink.opacity(0.35 * lift), radius: 8 * lift, y: 4 * lift))
            for stroke in item.worldStrokes {
                let scaled = stroke.points.map {
                    CGPoint(x: center.x + ($0.x - center.x) * scale, y: center.y + ($0.y - center.y) * scale)
                }
                layer.stroke(path(through: scaled, closed: stroke.isClosed), with: .color(.ink), style: inkStyle)
            }
        }
    }

    /// 時間暫停時已經畫好、還沒變成物件的筆畫
    private func drawPauseStrokes(in context: inout GraphicsContext) {
        for points in world.pauseStrokes {
            context.stroke(path(through: points), with: .color(.ink), style: inkStyle)
        }
    }

    /// 墨水用盡等提示用的漣漪
    private func drawRipples(in context: inout GraphicsContext) {
        for ripple in world.ripples {
            let t = min(1, max(0, CGFloat(world.now.timeIntervalSince(ripple.start) / Ripple.duration)))
            let radius = 6 + (ripple.reach - 6) * (1 - (1 - t) * (1 - t))
            let frame = CGRect(x: ripple.center.x - radius, y: ripple.center.y - radius,
                               width: radius * 2, height: radius * 2)
            let color = ripple.isWarning ? Color.warning : Color.ink
            context.stroke(Path(ellipseIn: frame), with: .color(color.opacity(0.8 * (1 - t))),
                           lineWidth: 2.5 * (1 - 0.5 * t))
        }
    }

    /// 炸彈爆炸：一個往外擴大、逐漸變淡的圓圈
    private func drawBlasts(in context: inout GraphicsContext) {
        for blast in world.blasts {
            let progress = min(max(world.now.timeIntervalSince(blast.start) / Blast.duration, 0), 1)
            let radius = DeskItem.blastRadius * (0.25 + 0.75 * progress)
            let circle = Path(ellipseIn: CGRect(x: blast.center.x - radius, y: blast.center.y - radius,
                                                width: radius * 2, height: radius * 2))
            context.fill(circle, with: .color(Color(hex: 0xF0A030).opacity(0.25 * (1 - progress))))
            context.stroke(circle, with: .color(Color.ink.opacity(0.7 * (1 - progress))), lineWidth: 3)
        }
    }

    /// 玩家的槍射出的子彈：沿著飛行方向的短線
    private func drawShots(in context: inout GraphicsContext) {
        guard !world.shots.isEmpty else { return }
        var path = Path()
        for shot in world.shots {
            let speed = max(hypot(shot.velocity.dx, shot.velocity.dy), 0.001)
            path.move(to: shot.position)
            path.addLine(to: CGPoint(x: shot.position.x - shot.velocity.dx / speed * 9,
                                     y: shot.position.y - shot.velocity.dy / speed * 9))
        }
        context.stroke(path, with: .color(.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }

    private func drawLiveStroke(in context: inout GraphicsContext) {
        guard world.liveStroke.count > 1 else { return }
        context.stroke(path(through: world.liveStroke), with: .color(Color.ink.opacity(0.6)), style: inkStyle)
    }

    private func drawFadingStrokes(in context: inout GraphicsContext) {
        for stroke in world.fadingStrokes {
            let progress = world.now.timeIntervalSince(stroke.start) / FadingStroke.duration
            let opacity = 0.6 * (1 - min(max(progress, 0), 1))
            context.stroke(path(through: stroke.points), with: .color(Color.ink.opacity(opacity)), style: inkStyle)
        }
    }

    private func drawStickman(in context: inout GraphicsContext) {
        let stickman = world.stickman
        let skeleton = stickman.skeleton(groundY: layout.groundY)

        var limbs = Path()
        limbs.addLines([skeleton.shoulder, skeleton.backElbow, skeleton.backHand])
        limbs.addLines([skeleton.hip, skeleton.backKnee, skeleton.backFoot])
        limbs.addLines([skeleton.hip, skeleton.neck])
        limbs.addLines([skeleton.hip, skeleton.frontKnee, skeleton.frontFoot])
        limbs.addLines([skeleton.shoulder, skeleton.frontElbow, skeleton.frontHand])
        context.stroke(limbs, with: .color(.ink), style: inkStyle)

        let radius = StickmanSkeleton.headRadius
        // 搖頭時頭左右偏一點，眼睛偏得比較多，看起來像轉頭
        let turn = stickman.headTurn
        let headCenter = CGPoint(x: skeleton.head.x + turn * 1.2, y: skeleton.head.y)
        let head = Path(ellipseIn: CGRect(x: headCenter.x - radius, y: headCenter.y - radius,
                                          width: radius * 2, height: radius * 2))
        context.fill(head, with: .color(.paper))
        context.stroke(head, with: .color(.ink), lineWidth: 3)

        // 兩個眼睛一起往視線方向偏移
        let gaze = stickman.gaze(from: skeleton.head)
        // 視線和搖頭的偏移加起來不超過 eyeReach，眼睛才不會壓到頭的外框線
        var eyeShift = CGVector(dx: gaze.dx * 2.6 + turn * 2.4, dy: gaze.dy * 2.6)
        let shiftLength = hypot(eyeShift.dx, eyeShift.dy), eyeReach: CGFloat = 3.2
        if shiftLength > eyeReach {
            eyeShift = CGVector(dx: eyeShift.dx / shiftLength * eyeReach, dy: eyeShift.dy / shiftLength * eyeReach)
        }
        let center = CGPoint(x: headCenter.x + eyeShift.dx, y: headCenter.y + eyeShift.dy)
        if stickman.eyesClosed {
            // 閉著眼：兩條往下彎的短線
            var lids = Path()
            for side in [-1.0, 1.0] {
                let x = center.x + side * 2.4
                lids.move(to: CGPoint(x: x - 1.6, y: center.y))
                lids.addQuadCurve(to: CGPoint(x: x + 1.6, y: center.y), control: CGPoint(x: x, y: center.y + 1.6))
            }
            context.stroke(lids, with: .color(.ink), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        } else {
            for side in [-1.0, 1.0] {
                let eye = CGRect(x: center.x + side * 2.3 - 1.3, y: center.y - 1.3, width: 2.6, height: 2.6)
                context.fill(Path(ellipseIn: eye), with: .color(.ink))
            }
        }

        // 對抗越激烈，眉毛壓得越低
        if stickman.anger > 0.3 {
            let tilt = 1 + 2 * min(1, (stickman.anger - 0.3) / 0.5)
            var brows = Path()
            for side in [-1.0, 1.0] {
                brows.move(to: CGPoint(x: center.x + side * 4.6, y: center.y - 2.6 - tilt))
                brows.addLine(to: CGPoint(x: center.x + side * 0.9, y: center.y - 2.6))
            }
            context.stroke(brows, with: .color(.ink), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
    }

    /// 睡著時從頭上往上飄的 z：三個輪流出現，越往上越大、越淡
    private func drawSleepMarks(in context: inout GraphicsContext) {
        guard let start = world.sleepingSince else { return }
        let head = world.stickman.skeleton(groundY: layout.groundY).head
        let elapsed = CGFloat(world.now.timeIntervalSince(start))
        let cycle: CGFloat = 2.4
        // 往臉的反方向（頭頂那一側）飄
        let away = -world.stickman.facing
        for index in 0..<3 {
            let t = (elapsed + CGFloat(index) * cycle / 3).truncatingRemainder(dividingBy: cycle) / cycle
            let opacity = smoothstep(0, 0.15, t) * (1 - smoothstep(0.65, 1, t))
            guard opacity > 0.01 else { continue }
            let size = 5 + 4 * t
            let middle = CGPoint(x: head.x + away * (6 + 10 * t) + 2 * sin(t * 6), y: head.y - 12 - 30 * t)
            var z = Path()
            z.move(to: CGPoint(x: middle.x - size / 2, y: middle.y - size / 2))
            z.addLine(to: CGPoint(x: middle.x + size / 2, y: middle.y - size / 2))
            z.addLine(to: CGPoint(x: middle.x - size / 2, y: middle.y + size / 2))
            z.addLine(to: CGPoint(x: middle.x + size / 2, y: middle.y + size / 2))
            context.stroke(z, with: .color(Color.ink.opacity(0.75 * opacity)),
                           style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }

    /// 離開好幾天時火柴人在桌布上畫的記號：比玩家的筆畫細、淡，像鉛筆
    private func drawTally(in context: inout GraphicsContext) {
        guard world.tallyCount > 0 else { return }
        var marks = Path()
        for stroke in TallyMarks.strokes(count: world.tallyCount, layout: layout) {
            marks.addLines(stroke)
        }
        context.stroke(marks, with: .color(Color.ink.opacity(0.7)),
                       style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
    }

    // MARK: 對抗模式

    /// 免疫時間內火柴人身上的護盾：包住頭、身體和腳的橢圓。
    /// 最後 0.4 秒逐漸消失；打在護盾上的那一下會變亮。
    private func drawShield(in context: inout GraphicsContext) {
        let game = world.game
        let amount = game.shield
        guard amount > 0 else { return }
        let skeleton = world.stickman.skeleton(groundY: layout.groundY)
        let radius = StickmanSkeleton.headRadius
        let points = [skeleton.hip, skeleton.neck, skeleton.frontKnee, skeleton.backKnee,
                      skeleton.frontFoot, skeleton.backFoot,
                      CGPoint(x: skeleton.head.x - radius, y: skeleton.head.y - radius),
                      CGPoint(x: skeleton.head.x + radius, y: skeleton.head.y + radius)]
        let frame = StrokeClassifier.boundingBox(points).insetBy(dx: -13, dy: -9)
        let fade = min(1, amount * ChallengeGame.knockImmunity / 0.4)
        let flash = game.shieldFlash
        let colour = Color(hex: 0x3F8FE0)
        let bubble = Path(ellipseIn: frame)
        context.fill(bubble, with: .color(colour.opacity((0.1 + 0.25 * flash) * fade)))
        context.stroke(bubble, with: .color(colour.opacity((0.55 + 0.45 * flash) * fade)),
                       lineWidth: 2.5 + 1.5 * flash)
    }

    /// 教學時的進攻預告：劍的目標和路線、槍會掃過的範圍
    private func drawHints(in context: inout GraphicsContext) {
        let game = world.game
        guard game.isTutorialAttack else { return }
        let dashed = StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 7])

        if let slot = game.targetSlot {
            let frame = layout.iconFrame(slot: slot).insetBy(dx: -6, dy: -6)
            context.stroke(Path(roundedRect: frame, cornerRadius: 18, style: .continuous),
                           with: .color(Color.warning.opacity(0.8)), style: dashed)
        }
        if game.routeHint.count > 1 {
            context.stroke(path(through: game.routeHint), with: .color(Color.warning.opacity(0.5)), style: dashed)
        }
        if let lanes = game.gunLanes {
            // 子彈會經過的範圍：一塊淡色區域，左右各一條虛線
            let top = layout.gridTop
            let bottom = layout.groundY - 84
            let area = CGRect(x: lanes.lowerBound, y: top, width: lanes.upperBound - lanes.lowerBound, height: bottom - top)
            context.fill(Path(area), with: .color(Color.warning.opacity(0.07)))
            var edges = Path()
            edges.move(to: CGPoint(x: area.minX, y: bottom))
            edges.addLine(to: CGPoint(x: area.minX, y: top))
            edges.move(to: CGPoint(x: area.maxX, y: bottom))
            edges.addLine(to: CGPoint(x: area.maxX, y: top))
            context.stroke(edges, with: .color(Color.warning.opacity(0.4)), style: dashed)
        }
    }

    /// 武器、子彈和 icon 的碎片
    private func drawBattle(in context: inout GraphicsContext) {
        let game = world.game
        guard game.phase != .idle else { return }

        for fragment in game.fragments {
            var piece = context
            piece.opacity = 1 - fragment.age / Fragment.lifetime
            piece.translateBy(x: fragment.position.x, y: fragment.position.y)
            piece.rotate(by: .radians(fragment.rotation))
            let rect = CGRect(x: -fragment.size / 2, y: -fragment.size / 2, width: fragment.size, height: fragment.size)
            piece.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(fragment.color))
        }

        var shots = Path()
        for bullet in game.bullets {
            shots.move(to: bullet.position)
            shots.addLine(to: CGPoint(x: bullet.position.x, y: bullet.position.y + 9))
        }
        context.stroke(shots, with: .color(.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))

        // 武器接在前手上，方向沿著前臂
        let skeleton = world.stickman.skeleton(groundY: layout.groundY)
        let hand = skeleton.frontHand
        let dx = hand.x - skeleton.frontElbow.x
        let dy = hand.y - skeleton.frontElbow.y
        let norm = max(hypot(dx, dy), 0.001)
        let along = CGVector(dx: dx / norm, dy: dy / norm)
        let across = CGVector(dx: -along.dy, dy: along.dx)
        func point(_ forward: CGFloat, _ side: CGFloat = 0) -> CGPoint {
            CGPoint(x: hand.x + along.dx * forward + across.dx * side,
                    y: hand.y + along.dy * forward + across.dy * side)
        }

        // 撿來的武器是場上的物件，由 drawItems 畫；這裡只畫它原本的武器
        guard game.holdsOwnWeapon else {
            if game.muzzleFlash > 0,
               let held = world.items.first(where: { $0.holder == .stickman }), case .gun = held.shape {
                let muzzle = held.muzzle
                context.fill(Path(ellipseIn: CGRect(x: muzzle.x - 5, y: muzzle.y - 5, width: 10, height: 10)),
                             with: .color(Color(hex: 0xF0A030)))
            }
            return
        }
        switch game.weapon {
        case .fists:
            break
        case .sword:
            var sword = Path()
            sword.move(to: point(-4))
            sword.addLine(to: point(30))
            sword.move(to: point(4, -6))
            sword.addLine(to: point(4, 6))
            context.stroke(sword, with: .color(.ink), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        case .gun:
            // 槍管沿前臂方向，握把朝向身體後方
            let back = -world.stickman.facing
            var gun = Path()
            gun.move(to: point(-1))
            gun.addLine(to: point(13))
            context.stroke(gun, with: .color(.ink), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
            var grip = Path()
            grip.move(to: point(1))
            grip.addLine(to: point(1, 7 * back * (along.dy < 0 ? 1 : -1)))
            context.stroke(grip, with: .color(.ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            if game.muzzleFlash > 0 {
                let muzzle = point(18)
                context.fill(Path(ellipseIn: CGRect(x: muzzle.x - 5, y: muzzle.y - 5, width: 10, height: 10)),
                             with: .color(Color(hex: 0xF0A030)))
            }
        }
    }

    /// 手指按著不動時顯示的圓圈
    private func drawFingerRing(in context: inout GraphicsContext) {
        guard world.ringOpacity > 0.01 else { return }
        let point = world.fingerPoint
        let ring = Path(ellipseIn: CGRect(x: point.x - 20, y: point.y - 20, width: 40, height: 40))
        context.stroke(ring, with: .color(Color.ink.opacity(0.28 * world.ringOpacity)), lineWidth: 2)
    }
}
