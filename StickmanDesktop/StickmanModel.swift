import SwiftUI

/// 火柴人正在做的動作。每個動作會把基本姿勢（站立或走路）改成對應的姿勢。
enum StickmanAction: Equatable {
    case none
    /// 揮劍。progress 從 0 到 1，中間揮三下。
    case swing(progress: CGFloat)
    /// 踢。progress 從 0 到 1：先往後拉、再往前踢、最後收腳。
    case kick(progress: CGFloat)
    /// 推東西。腿照常走路，身體前傾、雙手往前。
    case push
    /// 舉起雙手。time 是經過的秒數，用來讓手臂擺動。
    case cheer(time: CGFloat)
    /// 跳。progress 從 0 到 1，中間縮腿。
    case jump(progress: CGFloat)
    /// 被打下來往下掉，手腳亂揮。time 是經過的秒數。
    case fall(time: CGFloat)
    /// 落地後蹲著起不來
    case stunned
    /// 被方框困住，雙手往兩側推。time 是經過的秒數。
    case trapped(time: CGFloat)
    /// 在空中撲過去揮劍。progress 從 0 到 1：先舉過頭，後半往下砍。
    case slash(progress: CGFloat)
    /// 前手舉槍指向正上方。腿照常站立或跑步。
    case aim
    /// 沿著陡的線往上或往下爬。phase 隨著移動的距離增加，手腳輪流動。
    case climb(phase: CGFloat)
    /// 坐在地上或線上，一腳伸直一腳屈起，後手撐地。time 是坐下之後的秒數，身體跟著呼吸起伏。
    case sit(time: CGFloat)
    /// 歡呼完坐下：從舉手站著慢慢變成坐姿。time 是經過的秒數，整段 sitDownDuration 秒。
    case sitDown(time: CGFloat)
    /// 從坐姿慢慢站起來。time 是經過的秒數，整段 standUpDuration 秒。
    case standUp(time: CGFloat)
    /// 側躺睡覺，眼睛閉著。time 是經過的秒數，用來呼吸起伏。
    case sleep(time: CGFloat)
    /// 睡醒：先從躺著起身，再雙手往上伸懶腰，最後放下。time 是經過的秒數，整段 wakeDuration 秒。
    case wake(time: CGFloat)
    /// 舉起前手揮動。fromSitting 為 true 時，一開始從坐姿站起來。
    case wave(time: CGFloat, fromSitting: Bool)
    /// 搖頭：眼睛和頭左右擺。time 是經過的秒數，整段 headShakeDuration 秒。
    case headShake(time: CGFloat)
}

extension StickmanAction {
    /// 睡醒起身加伸懶腰的總長度
    static let wakeDuration: CGFloat = 1.3
    /// 搖頭的總長度：轉過去看、搖三下、停一下
    static let headShakeDuration: CGFloat = 1.1
    /// 從坐姿站起來要多久
    static let riseDuration: CGFloat = 0.4
    /// 歡呼完坐下要多久
    static let sitDownDuration: CGFloat = 0.6
    /// 坐著站起來（之後要走開）要多久
    static let standUpDuration: CGFloat = 0.5
    /// cheer 動作在這個時間結束，sitDown 從這時的姿勢開始
    static let cheerDuration: CGFloat = 1.4
}

/// 火柴人的身體：位置、朝向和姿勢。要做什麼由 DeskWorld 決定，這裡只負責做出來。
@Observable
final class StickmanModel {
    /// 身體中心的 x 座標
    private(set) var x: CGFloat = 0
    /// 腳底高於地面的距離，站在箱子上或跳起來時大於 0
    private(set) var elevation: CGFloat = 0
    /// 1 面向右，-1 面向左
    private(set) var facing: CGFloat = 1
    /// 0 是站立，1 是走路，中間是兩者的補間
    private(set) var walkAmount: CGFloat = 0
    /// 0 是沒在看任何東西，1 是完全看著 lookPoint
    private(set) var attention: CGFloat = 0
    private(set) var lookPoint: CGPoint = .zero
    /// 手上拿著劍。拿著時前手固定舉在身前。
    var isHoldingSword = false
    /// 0 是走路或站立，1 是跑步
    private(set) var runAmount: CGFloat = 0
    /// 對抗模式的激烈程度（0...1）。超過 0.3 會畫出豎起的眉毛。
    var anger: CGFloat = 0

    private var ranThisFrame = false
    private var walkPhase: CGFloat = 0
    private var breathPhase: CGFloat = 0
    private var action: StickmanAction = .none
    private var actionAmount: CGFloat = 0
    private var wantsAction = false
    private var walkedThisFrame = false
    private var watchedThisFrame = false

    static let walkSpeed: CGFloat = 48          // 每秒移動的點數
    private let walkCadence: CGFloat = 5.6      // 每秒增加的走路相位，和 walkSpeed 搭配才不會滑步
    private let reachDistance: CGFloat = 120    // 目標在這個距離內會完全舉手

    // MARK: DeskWorld 每格呼叫的指令

    func place(x: CGFloat, elevation: CGFloat = 0) {
        self.x = x
        self.elevation = elevation
    }

    func face(toward targetX: CGFloat) {
        if abs(targetX - x) > 4 { facing = targetX > x ? 1 : -1 }
    }

    func face(direction: CGFloat) {
        facing = direction >= 0 ? 1 : -1
    }

    /// 往 targetX 走一格的距離。回傳 true 表示已經到達。
    func walk(toward targetX: CGFloat, speed: CGFloat = StickmanModel.walkSpeed, dt: CGFloat) -> Bool {
        let dx = targetX - x
        if abs(dx) < 2 { return true }
        facing = dx > 0 ? 1 : -1
        walkedThisFrame = true
        x += facing * min(abs(dx), speed * walkAmount * dt)
        walkPhase += walkCadence * (speed / Self.walkSpeed) * walkAmount * dt
        return false
    }

    /// 這一格用走路姿勢。位置由呼叫的人用 place 設定（沿著線走的時候），這裡只更新腳步。
    func stride(speed: CGFloat, dt: CGFloat) {
        walkedThisFrame = true
        walkPhase += walkCadence * (speed / Self.walkSpeed) * dt
    }

    /// 這一格用跑步姿勢。位置由呼叫的人用 place 設定，這裡只更新朝向和腳步。
    func run(direction: CGFloat, speed: CGFloat, dt: CGFloat) {
        facing = direction >= 0 ? 1 : -1
        ranThisFrame = true
        walkPhase += speed / StickmanPose.runStride * 2 * .pi * dt
    }

    /// 這一格看著 point
    func watch(_ point: CGPoint) {
        lookPoint = point
        watchedThisFrame = true
    }

    func setAction(_ newAction: StickmanAction) {
        if newAction == .none {
            // 保留最後的動作姿勢，讓它淡出而不是瞬間消失
            wantsAction = false
        } else {
            action = newAction
            wantsAction = true
        }
    }

    /// 直接換成這個動作的姿勢，不從原本的姿勢慢慢變過去。
    /// App 打開時火柴人「本來就」坐著或睡著，不能讓玩家看到它坐下去或躺下去。
    func snapAction(_ newAction: StickmanAction) {
        action = newAction
        wantsAction = true
        actionAmount = 1
        walkAmount = 0
        runAmount = 0
    }

    /// 直接回到站好的姿勢：沒有動作、沒在走、沒在看東西。開場要把描好的火柴人換成真的火柴人時用。
    func resetPose() {
        wantsAction = false
        actionAmount = 0
        walkAmount = 0
        runAmount = 0
        attention = 0
    }

    /// 眼睛閉著：睡覺時，以及剛醒來起身的前一小段
    var eyesClosed: Bool {
        guard actionAmount > 0.5 else { return false }
        switch action {
        case .sleep: return true
        case .wake(let time): return time < 0.3
        default: return false
        }
    }

    /// 搖頭時頭和眼睛往左右偏的量，-1...1。沒在搖頭時是 0。
    var headTurn: CGFloat {
        guard case .headShake(let time) = action else { return 0 }
        // 前 0.15 秒先轉過去看，最後 0.15 秒停住
        let envelope = smoothstep(0.1, 0.25, time) * (1 - smoothstep(0.8, 0.95, time))
        return sin((time - 0.15) * 2 * .pi * 3.4) * envelope * actionAmount
    }

    /// 每格最後呼叫，更新各種補間的進度
    func finishFrame(dt: CGFloat) {
        walkAmount = approach(walkAmount, walkedThisFrame ? 1 : 0, by: 7 * dt)
        attention = approach(attention, watchedThisFrame ? 1 : 0, by: 6 * dt)
        actionAmount = approach(actionAmount, wantsAction ? 1 : 0, by: 9 * dt)
        runAmount = approach(runAmount, ranThisFrame ? 1 : 0, by: 10 * dt)
        ranThisFrame = false
        walkedThisFrame = false
        watchedThisFrame = false
        breathPhase += 2 * dt
    }

    private func approach(_ value: CGFloat, _ target: CGFloat, by step: CGFloat) -> CGFloat {
        value < target ? min(value + step, target) : max(value - step, target)
    }

    // MARK: 輸出給畫面

    /// 目前的骨架座標
    func skeleton(groundY: CGFloat) -> StickmanSkeleton {
        let feet = CGPoint(x: x, y: groundY - elevation)
        var pose = StickmanPose.standing(breath: sin(breathPhase))
            .blended(with: .walking(phase: walkPhase), amount: walkAmount)
            .blended(with: .running(phase: walkPhase), amount: runAmount)

        if isHoldingSword {
            pose.frontUpperArm = 0.45
            pose.frontForearm = 2.0
        }
        if actionAmount > 0.001 {
            pose = pose.blended(with: actionPose(from: pose), amount: actionAmount)
        }

        // 做動作的時候不分心去指東西
        let focus = attention * (1 - actionAmount)
        if focus > 0.01 {
            // 先用目前姿勢算出肩膀位置，再求肩膀到目標的方向
            let base = StickmanSkeleton(pose: pose, feet: feet, facing: facing)
            let forward = (lookPoint.x - base.shoulder.x) * facing
            let down = lookPoint.y - base.shoulder.y
            let aim = atan2(forward, down)   // 0 向下，π/2 向前，π 向上
            let near = 1 - smoothstep(reachDistance, reachDistance + 100, hypot(forward, down))

            pose.frontUpperArm = lerp(pose.frontUpperArm, aim, focus * near)
            pose.frontForearm = lerp(pose.frontForearm, aim, focus * near)
            // 目標在上方時身體略往後仰，在下方時略往前傾
            pose.lean = lerp(pose.lean, down < 0 ? -0.07 : 0.1, focus)
        }
        return StickmanSkeleton(pose: pose, feet: feet, facing: facing)
    }

    /// 眼睛看的方向，長度不超過 1。沒在看東西時看向前方。
    func gaze(from head: CGPoint) -> CGVector {
        let dx = lookPoint.x - head.x
        let dy = lookPoint.y - head.y
        let length = max(hypot(dx, dy), 0.001)
        return CGVector(dx: lerp(facing, dx / length, attention),
                        dy: lerp(0, dy / length, attention))
    }

    /// 把基本姿勢改成目前動作的姿勢
    /// 舉起雙手歡呼的姿勢
    private static func cheering(_ base: StickmanPose, time: CGFloat) -> StickmanPose {
        var pose = base
        let wave = 0.15 * sin(time * 9)
        pose.lean = 0
        pose.frontThigh = 0.26; pose.frontShin = 0.26
        pose.backThigh = -0.26; pose.backShin = -0.26
        pose.frontUpperArm = 2.6 + wave
        pose.frontForearm = 2.85 + wave
        pose.backUpperArm = -2.6 + wave
        pose.backForearm = -2.85 + wave
        return pose
    }

    private func actionPose(from base: StickmanPose) -> StickmanPose {
        var pose = base
        switch action {
        case .none:
            break

        case .swing(let progress):
            // 手臂在頭頂（2.8）和身前下方（0.8）之間來回三次
            let down = (1 - cos(progress * 6 * .pi)) / 2
            let arm = lerp(2.8, 0.8, down)
            pose.frontUpperArm = arm
            pose.frontForearm = arm + 0.2
            pose.lean = lerp(-0.05, 0.16, down)

        case .kick(let progress):
            let windUp = smoothstep(0, 0.3, progress)
            let strike = smoothstep(0.3, 0.5, progress)
            let recover = smoothstep(0.7, 1, progress)
            let extended = strike * (1 - recover)

            var thigh = lerp(base.frontThigh, -0.55, windUp)
            thigh = lerp(thigh, 1.15, strike)
            thigh = lerp(thigh, 0.26, recover)
            var shin = lerp(base.frontShin, -1.35, windUp)
            shin = lerp(shin, 1.0, strike)
            shin = lerp(shin, 0.26, recover)

            pose.frontThigh = thigh
            pose.frontShin = shin
            pose.backThigh = lerp(base.backThigh, -0.06, windUp * (1 - recover))
            pose.backShin = lerp(base.backShin, -0.06, windUp * (1 - recover))
            pose.lean = lerp(base.lean, -0.18, extended)
            // 手臂往兩側張開保持平衡
            pose.backUpperArm = lerp(base.backUpperArm, 0.9, extended)
            pose.backForearm = lerp(base.backForearm, 1.1, extended)
            if !isHoldingSword {
                pose.frontUpperArm = lerp(base.frontUpperArm, -0.8, extended)
                pose.frontForearm = lerp(base.frontForearm, -0.6, extended)
            }

        case .push:
            pose.lean = 0.42
            pose.frontUpperArm = 1.2
            pose.frontForearm = 1.45
            pose.backUpperArm = 1.05
            pose.backForearm = 1.35

        case .cheer(let time):
            pose = Self.cheering(base, time: time)

        case .sitDown(let time):
            // 手放下、膝蓋彎下去、身體往後坐
            let amount = smoothstep(0, StickmanAction.sitDownDuration, time)
            pose = Self.cheering(base, time: StickmanAction.cheerDuration)
                .blended(with: StickmanPose.sitting(breath: 0), amount: amount)

        case .standUp(let time):
            let amount = smoothstep(0, StickmanAction.standUpDuration, time)
            pose = StickmanPose.sitting(breath: 0).blended(with: base, amount: amount)

        case .jump(let progress):
            let tuck = sin(progress * .pi)
            pose.frontThigh = lerp(base.frontThigh, 0.9, tuck)
            pose.frontShin = lerp(base.frontShin, -0.3, tuck)
            pose.backThigh = lerp(base.backThigh, 0.3, tuck)
            pose.backShin = lerp(base.backShin, -0.9, tuck)
            pose.backUpperArm = lerp(base.backUpperArm, -2.0, tuck)
            pose.backForearm = lerp(base.backForearm, -2.3, tuck)
            if !isHoldingSword {
                pose.frontUpperArm = lerp(base.frontUpperArm, 2.0, tuck)
                pose.frontForearm = lerp(base.frontForearm, 2.3, tuck)
            }

        case .fall(let time):
            pose.lean = -0.35
            pose.frontUpperArm = 2.4 + 0.5 * sin(time * 14)
            pose.frontForearm = 2.7 + 0.5 * sin(time * 14)
            pose.backUpperArm = -2.4 + 0.5 * sin(time * 14 + 2)
            pose.backForearm = -2.7 + 0.5 * sin(time * 14 + 2)
            pose.frontThigh = 0.7 + 0.3 * sin(time * 12)
            pose.frontShin = 0.2
            pose.backThigh = -0.5 + 0.3 * sin(time * 12 + 1.5)
            pose.backShin = -0.9

        case .stunned:
            // 膝蓋彎曲蹲低，身體前傾，手垂著
            pose.lean = 0.5
            pose.frontThigh = 1.25; pose.frontShin = -0.5
            pose.backThigh = 1.05; pose.backShin = -0.7
            pose.frontUpperArm = 0.3; pose.frontForearm = 0.1
            pose.backUpperArm = 0.1; pose.backForearm = -0.1

        case .trapped(let time):
            let shake = 0.12 * sin(time * 20)
            pose.lean = 0
            pose.frontThigh = 0.26; pose.frontShin = 0.26
            pose.backThigh = -0.26; pose.backShin = -0.26
            pose.frontUpperArm = 1.57 + shake
            pose.frontForearm = 1.57 + shake
            pose.backUpperArm = -1.57 + shake
            pose.backForearm = -1.57 + shake

        case .slash(let progress):
            let chop = smoothstep(0.55, 0.95, progress)
            let arm = lerp(2.9, 0.9, chop)
            pose.frontUpperArm = arm
            pose.frontForearm = arm + 0.15
            pose.backUpperArm = -1.2
            pose.backForearm = -1.6
            pose.lean = lerp(-0.1, 0.35, chop)
            pose.frontThigh = 0.7; pose.frontShin = -0.1
            pose.backThigh = -0.5; pose.backShin = -1.0

        case .aim:
            pose.frontUpperArm = .pi
            pose.frontForearm = .pi
            pose.lean = min(base.lean, 0.12)

        case .climb(let phase):
            // 雙手輪流往上抓，膝蓋彎著輪流往上蹬
            let reach = sin(phase)
            pose.lean = 0.1
            pose.frontUpperArm = 1.9 + 0.45 * reach
            pose.frontForearm = 2.35 + 0.45 * reach
            pose.backUpperArm = 1.9 - 0.45 * reach
            pose.backForearm = 2.35 - 0.45 * reach
            pose.frontThigh = 0.95 - 0.35 * reach
            pose.frontShin = pose.frontThigh - 1.2
            pose.backThigh = 0.95 + 0.35 * reach
            pose.backShin = pose.backThigh - 1.2

        case .sit(let time):
            pose = StickmanPose.sitting(breath: sin(time * 2))

        case .sleep(let time):
            pose = StickmanPose.lying(breath: sin(time * 1.6))

        case .wake(let time):
            // 0～0.45 秒從躺著起身，接著伸懶腰到 1.0 秒，最後 0.3 秒把手放下
            let rise = smoothstep(0, 0.45, time)
            let lower = smoothstep(1.0, StickmanAction.wakeDuration, time)
            let stretch = StickmanPose.stretching.blended(with: base, amount: lower)
            pose = StickmanPose.lying(breath: 0).blended(with: stretch, amount: rise)

        case .wave(let time, let fromSitting):
            var waving = base
            // 前手舉高，前臂左右擺
            let arm = smoothstep(0, 0.25, time)
            waving.lean = 0
            waving.frontUpperArm = lerp(base.frontUpperArm, 2.35, arm)
            waving.frontForearm = lerp(base.frontForearm, 2.75 + 0.5 * sin(time * 11), arm)
            if fromSitting {
                let rise = smoothstep(0, StickmanAction.riseDuration, time)
                pose = StickmanPose.sitting(breath: 0).blended(with: waving, amount: rise)
            } else {
                pose = waving
            }

        case .headShake:
            // 身體不動，頭的擺動由 headTurn 給畫面
            pose.lean = 0.04
        }
        return pose
    }
}
