import SwiftUI

/// 火柴人的一個姿勢，用關節角度表示（單位：弧度）。
/// 四肢的角度從「垂直向下」算起，正值代表往面對的方向擺。
/// 用角度而不是座標，肢體長度在任何姿勢下都不會變。
struct StickmanPose {
    /// 身體前傾的角度，負值是後仰
    var lean: CGFloat = 0

    var frontThigh: CGFloat = 0
    var frontShin: CGFloat = 0
    var backThigh: CGFloat = 0
    var backShin: CGFloat = 0

    var frontUpperArm: CGFloat = 0
    var frontForearm: CGFloat = 0
    var backUpperArm: CGFloat = 0
    var backForearm: CGFloat = 0

    /// 站立。breath 在 -1...1 之間變化，讓手臂有輕微起伏。
    static func standing(breath: CGFloat) -> StickmanPose {
        StickmanPose(lean: 0,
                     frontThigh: 0.26, frontShin: 0.26,
                     backThigh: -0.26, backShin: -0.26,
                     frontUpperArm: 0.5 + 0.04 * breath, frontForearm: 0.22,
                     backUpperArm: -0.5 - 0.04 * breath, backForearm: -0.22)
    }

    /// 走路。phase 每增加 2π 是完整的一個循環（左右腳各一步）。
    static func walking(phase: CGFloat) -> StickmanPose {
        func leg(_ p: CGFloat) -> (thigh: CGFloat, shin: CGFloat) {
            let thigh = 0.55 * sin(p)
            // 腿往前擺的時候（cos > 0）膝蓋彎曲，小腿落在大腿後面
            let kneeBend = 0.8 * max(0, cos(p))
            return (thigh, thigh - kneeBend)
        }
        let front = leg(phase)
        let back = leg(phase + .pi)
        let swing = 0.5 * sin(phase)
        return StickmanPose(lean: 0.08,
                            frontThigh: front.thigh, frontShin: front.shin,
                            backThigh: back.thigh, backShin: back.shin,
                            // 手臂和同側的腿反向擺動
                            frontUpperArm: -swing, frontForearm: -swing + 0.35,
                            backUpperArm: swing, backForearm: swing + 0.35)
    }

    /// 跑一個循環（左右腳各一步）前進的距離。用來讓腳步和移動速度對上。
    static let runStride: CGFloat = 84

    /// 跑步。和走路相比：步幅大、膝蓋抬得高、身體前傾、手肘彎曲。
    static func running(phase: CGFloat) -> StickmanPose {
        func leg(_ p: CGFloat) -> (thigh: CGFloat, shin: CGFloat) {
            let thigh = 0.95 * sin(p)
            let kneeBend = 0.3 + 1.2 * max(0, cos(p))
            return (thigh, thigh - kneeBend)
        }
        let front = leg(phase)
        let back = leg(phase + .pi)
        let swing = 0.9 * sin(phase)
        return StickmanPose(lean: 0.32,
                            frontThigh: front.thigh, frontShin: front.shin,
                            backThigh: back.thigh, backShin: back.shin,
                            frontUpperArm: -swing, frontForearm: -swing + 1.3,
                            backUpperArm: swing, backForearm: swing + 1.3)
    }

    /// 坐著：前腳伸直，後腳屈膝，前手搭在膝蓋上，後手往後撐地。
    /// 兩腳的腳底都只比髖部低一點，所以髖部（屁股）會落在地面上。
    static func sitting(breath: CGFloat) -> StickmanPose {
        StickmanPose(lean: -0.12 + 0.02 * breath,
                     frontThigh: 1.45, frontShin: 1.5,
                     backThigh: 2.1, backShin: 0.75,
                     frontUpperArm: 0.75, frontForearm: 1.5,
                     backUpperArm: -0.55, backForearm: -0.45)
    }

    /// 側躺：身體往前倒成接近水平，頭比髖部高一點，前手伸到頭下面當枕頭，腳往後伸。
    /// 身體不能完全水平，否則頭的中心會落在地面上。
    static func lying(breath: CGFloat) -> StickmanPose {
        StickmanPose(lean: 1.25 + 0.015 * breath,
                     frontThigh: -1.35, frontShin: -1.5,
                     backThigh: -1.32, backShin: -1.72,
                     frontUpperArm: 1.62, frontForearm: 1.72,
                     backUpperArm: -1.3, backForearm: -1.1 + 0.03 * breath)
    }

    /// 伸懶腰：站直，身體往後仰，雙手往頭頂兩側張開成 V 字。
    /// 雙手直直往上會被頭蓋住，看起來像耳朵。
    static let stretching = StickmanPose(lean: -0.14,
                                         frontThigh: 0.2, frontShin: 0.2,
                                         backThigh: -0.2, backShin: -0.2,
                                         frontUpperArm: 2.45, frontForearm: 2.65,
                                         backUpperArm: -2.45, backForearm: -2.65)

    /// 兩個姿勢之間的補間。amount 為 0 時是自己，1 時是 other。
    func blended(with other: StickmanPose, amount: CGFloat) -> StickmanPose {
        StickmanPose(lean: lerp(lean, other.lean, amount),
                     frontThigh: lerp(frontThigh, other.frontThigh, amount),
                     frontShin: lerp(frontShin, other.frontShin, amount),
                     backThigh: lerp(backThigh, other.backThigh, amount),
                     backShin: lerp(backShin, other.backShin, amount),
                     frontUpperArm: lerp(frontUpperArm, other.frontUpperArm, amount),
                     frontForearm: lerp(frontForearm, other.frontForearm, amount),
                     backUpperArm: lerp(backUpperArm, other.backUpperArm, amount),
                     backForearm: lerp(backForearm, other.backForearm, amount))
    }
}

/// 由姿勢算出的各關節螢幕座標
struct StickmanSkeleton {
    static let headRadius: CGFloat = 8.5
    static let torsoLength: CGFloat = 22
    static let thighLength: CGFloat = 13
    static let shinLength: CGFloat = 13
    static let upperArmLength: CGFloat = 10.5
    static let forearmLength: CGFloat = 10.5

    var hip: CGPoint
    var shoulder: CGPoint
    var neck: CGPoint
    var head: CGPoint

    var frontKnee: CGPoint
    var frontFoot: CGPoint
    var backKnee: CGPoint
    var backFoot: CGPoint

    var frontElbow: CGPoint
    var frontHand: CGPoint
    var backElbow: CGPoint
    var backHand: CGPoint

    /// - Parameters:
    ///   - feet: 腳底的位置。x 是身體中心，y 是地面。
    ///   - facing: 1 面向右，-1 面向左
    init(pose: StickmanPose, feet: CGPoint, facing: CGFloat) {
        // 從 origin 往 angle 方向延伸 length 的端點
        func swing(_ origin: CGPoint, _ angle: CGFloat, _ length: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + sin(angle) * length * facing,
                    y: origin.y + cos(angle) * length)
        }

        // 先以髖部為原點算出雙腳，再把較低的那隻腳對齊地面
        let origin = CGPoint.zero
        let frontKnee = swing(origin, pose.frontThigh, Self.thighLength)
        let frontFoot = swing(frontKnee, pose.frontShin, Self.shinLength)
        let backKnee = swing(origin, pose.backThigh, Self.thighLength)
        let backFoot = swing(backKnee, pose.backShin, Self.shinLength)
        let hip = CGPoint(x: feet.x, y: feet.y - max(frontFoot.y, backFoot.y))

        func placed(_ point: CGPoint) -> CGPoint {
            CGPoint(x: hip.x + point.x, y: hip.y + point.y)
        }

        self.hip = hip
        self.frontKnee = placed(frontKnee)
        self.frontFoot = placed(frontFoot)
        self.backKnee = placed(backKnee)
        self.backFoot = placed(backFoot)

        // 身體往上：角度 π 是垂直向上，減去 lean 讓正值往前傾
        let up = CGFloat.pi - pose.lean
        shoulder = swing(hip, up, Self.torsoLength * 0.86)
        neck = swing(hip, up, Self.torsoLength)
        head = swing(hip, up, Self.torsoLength + Self.headRadius)

        frontElbow = swing(shoulder, pose.frontUpperArm, Self.upperArmLength)
        frontHand = swing(frontElbow, pose.frontForearm, Self.forearmLength)
        backElbow = swing(shoulder, pose.backUpperArm, Self.upperArmLength)
        backHand = swing(backElbow, pose.backForearm, Self.forearmLength)
    }
}

func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

/// value 小於 low 時回傳 0，大於 high 時回傳 1，中間平滑過渡
func smoothstep(_ low: CGFloat, _ high: CGFloat, _ value: CGFloat) -> CGFloat {
    let t = min(max((value - low) / (high - low), 0), 1)
    return t * t * (3 - 2 * t)
}
