import SwiftUI
import os

/// 時間暫停時畫的幾筆，辨識成的進階武器
struct ComplexWeapon {
    let kind: DeskItem.Special
    /// 決定物件形狀的那一筆（螢幕座標）。劍類從握柄那一端開始。
    let primary: [CGPoint]
    let primaryKind: StrokeKind
    /// 其他筆畫（螢幕座標）
    let extras: [DeskItem.ExtraStroke]
    /// 用掉了第幾筆和第幾筆
    let used: [Int]
}

/// 看兩筆的種類和相對位置，判斷是不是進階武器：
/// - 大劍：一條長線加一條短線交叉（劍身和護手）
/// - 錘：一條線，一端接著方框或圓
/// - 炸彈：一個圓加一條比圓還短的線（引信，可以是彎的）
/// - 機槍：L 形加上旁邊的一筆（彈匣）
///
/// 線加圓同時符合錘和炸彈，用線的長度分：線比圓的直徑的 0.9 倍長是錘，比較短是炸彈。
enum ComplexRecogniser {
    private static let logger = Logger(subsystem: "StickmanDesktop", category: "complex")

    /// strokes 和 kinds 一一對應。回傳第一組配得起來的兩筆。
    static func recognise(_ strokes: [[CGPoint]], kinds: [StrokeKind]) -> ComplexWeapon? {
        guard strokes.count == kinds.count else { return nil }
        for i in strokes.indices {
            for j in strokes.indices where j > i {
                let a = (strokes[i], kinds[i]), b = (strokes[j], kinds[j])
                if let weapon = pair(a, b, used: [i, j]) ?? pair(b, a, used: [i, j]) {
                    return weapon
                }
            }
        }
        return nil
    }

    private static func isLine(_ kind: StrokeKind) -> Bool {
        kind == .shortLine || kind == .longHorizontal || kind == .longVertical
    }

    private static func isClosed(_ kind: StrokeKind) -> Bool {
        kind == .circle || kind == .box
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private static func pair(_ first: ([CGPoint], StrokeKind), _ second: ([CGPoint], StrokeKind),
                             used: [Int]) -> ComplexWeapon? {
        if first.1 == .lShape {
            return machineGun(gun: first.0, other: second, used: used)
        }
        if isLine(first.1), isLine(second.1) {
            return greatsword(blade: first.0, crossGuard: second.0, used: used)
        }
        if isClosed(second.1), !isClosed(first.1) {
            // 引信常常畫得彎彎的，不要求是直線；錘的握柄要是直線
            return hammerOrBomb(line: first.0, isStraight: isLine(first.1),
                                head: second.0, headKind: second.1, used: used)
        }
        return nil
    }

    /// 劍身要比護手長；護手的中點落在劍身上，兩條線的夾角至少 55 度
    private static func greatsword(blade: [CGPoint], crossGuard: [CGPoint], used: [Int]) -> ComplexWeapon? {
        guard let b0 = blade.first, let b1 = blade.last,
              let g0 = crossGuard.first, let g1 = crossGuard.last else { return nil }
        let bladeLength = distance(b0, b1)
        let guardLength = distance(g0, g1)
        guard bladeLength >= guardLength, bladeLength > 1, guardLength > 1 else { return nil }

        let bx = (b1.x - b0.x) / bladeLength, by = (b1.y - b0.y) / bladeLength
        let cosine = abs(bx * (g1.x - g0.x) + by * (g1.y - g0.y)) / guardLength
        let angle = acos(min(cosine, 1)) * 180 / .pi
        // 護手中點在劍身上的位置（0 是起點，1 是終點）和離劍身多遠
        let middle = CGPoint(x: (g0.x + g1.x) / 2, y: (g0.y + g1.y) / 2)
        let along = ((middle.x - b0.x) * bx + (middle.y - b0.y) * by) / bladeLength
        let offset = abs((middle.x - b0.x) * by - (middle.y - b0.y) * bx)

        let matches = bladeLength >= 60 && bladeLength <= 230
            && guardLength >= 14 && guardLength <= bladeLength * 0.8
            && angle >= 55 && along >= -0.05 && along <= 1.05
            && offset <= max(10, guardLength * 0.4)
        logger.info("greatsword=\(matches) blade=\(Int(bladeLength)) guard=\(Int(guardLength)) angle=\(Int(angle)) along=\(String(format: "%.2f", along), privacy: .public) offset=\(Int(offset))")
        guard matches else { return nil }

        // 握柄在離護手比較近的那一端
        return ComplexWeapon(kind: .greatsword,
                             primary: along <= 0.5 ? blade : Array(blade.reversed()),
                             primaryKind: .shortLine,
                             extras: [DeskItem.ExtraStroke(points: crossGuard, isClosed: false)],
                             used: used)
    }

    /// 線的一端要接在方框或圓上，另一端伸出去
    private static func hammerOrBomb(line: [CGPoint], isStraight: Bool, head: [CGPoint], headKind: StrokeKind,
                                     used: [Int]) -> ComplexWeapon? {
        guard let e0 = line.first, let e1 = line.last else { return nil }
        let frame = StrokeClassifier.boundingBox(head)
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        let radius = (frame.width + frame.height) / 4
        let nearIsFirst = distance(e0, centre) <= distance(e1, centre)
        let near = nearIsFirst ? e0 : e1
        let far = nearIsFirst ? e1 : e0
        let length = distance(e0, e1)
        let touches = distance(near, centre) <= radius + 16 && distance(far, centre) >= radius + 6
        // 引信：頭尾距離和整筆的大小都比圓的直徑的 0.9 倍小
        let lineFrame = StrokeClassifier.boundingBox(line)
        let isFuse = headKind == .circle && length < radius * 1.8
            && max(lineFrame.width, lineFrame.height) < radius * 1.8

        logger.info("line+head touches=\(touches) length=\(Int(length)) radius=\(Int(radius)) head=\(headKind.rawValue, privacy: .public) fuse=\(isFuse)")
        guard touches else { return nil }
        if isFuse {
            return ComplexWeapon(kind: .bomb, primary: head, primaryKind: .circle,
                                 extras: [DeskItem.ExtraStroke(points: line, isClosed: false)], used: used)
        }
        guard isStraight, length >= 30, length <= 200 else { return nil }
        // 握柄在離錘頭比較遠的那一端
        return ComplexWeapon(kind: .hammer,
                             primary: nearIsFirst ? Array(line.reversed()) : line,
                             primaryKind: .shortLine,
                             extras: [DeskItem.ExtraStroke(points: head, isClosed: true)],
                             used: used)
    }

    /// 另一筆的中心要在 L 形外框往外 26 點以內
    private static func machineGun(gun: [CGPoint], other: ([CGPoint], StrokeKind), used: [Int]) -> ComplexWeapon? {
        let gunFrame = StrokeClassifier.boundingBox(gun).insetBy(dx: -26, dy: -26)
        let frame = StrokeClassifier.boundingBox(other.0)
        let matches = gunFrame.contains(CGPoint(x: frame.midX, y: frame.midY))
            && max(frame.width, frame.height) <= 90
            && StrokeClassifier.pathLength(other.0) >= StrokeClassifier.minimumLength
        logger.info("machinegun=\(matches) other=\(other.1.rawValue, privacy: .public) size=\(Int(frame.width))x\(Int(frame.height))")
        guard matches else { return nil }
        return ComplexWeapon(kind: .machineGun, primary: gun, primaryKind: .lShape,
                             extras: [DeskItem.ExtraStroke(points: other.0, isClosed: isClosed(other.1))],
                             used: used)
    }
}
