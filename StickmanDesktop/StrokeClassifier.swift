import SwiftUI
import os

/// 一筆畫被辨識成的種類
enum StrokeKind: String {
    case shortLine        // 短線：劍
    case longHorizontal   // 長橫線：橋（之後的步驟）
    case longVertical     // 長直線：梯子（之後的步驟）
    case circle           // 圓：球
    case box              // 方框：箱子
    case lShape           // L 形：槍
    case unknown
}

/// 用三個數字判斷筆畫種類：
/// - 路徑長度：手指實際走過的距離
/// - 頭尾距離：起點到終點的直線距離
/// - 填滿比例：筆畫圍出的面積 ÷ 外框面積（圓約 0.79，方框接近 1）
enum StrokeClassifier {
    /// 路徑比這個短就不算一筆，只算點一下
    static let minimumLength: CGFloat = 14
    /// 直線短於這個長度是劍，超過是橋或梯子
    static let shortLineLimit: CGFloat = 100

    private static let logger = Logger(subsystem: "StickmanDesktop", category: "stroke")

    static func classify(_ points: [CGPoint]) -> StrokeKind {
        guard points.count >= 3, let first = points.first, let last = points.last else { return .unknown }

        let length = pathLength(points)
        let gap = hypot(last.x - first.x, last.y - first.y)
        // 用最貼合的外框來量，方框畫歪了也能得到接近 1 的填滿比例
        let fit = bestFit(points)
        let bounds = CGRect(origin: .zero, size: fit.size)
        let fill = polygonArea(points) / max(bounds.width * bounds.height, 1)
        let aspect = min(bounds.width, bounds.height) / max(bounds.width, bounds.height, 1)

        let kind: StrokeKind
        if length > 70, gap < max(22, length * 0.18) {
            // 頭尾接近：封閉圖形
            let size = max(bounds.width, bounds.height)
            if min(bounds.width, bounds.height) < 20 || size > 130 {
                kind = .unknown
            } else if fill >= 0.87 {
                // 實測：圓約 0.80，方框 0.95 以上，門檻取中間
                kind = .box
            } else if fill >= 0.6, aspect > 0.6 {
                kind = .circle
            } else {
                kind = .unknown
            }
        } else if lCorner(points) != nil {
            // 要排在直線之前：握把短或夾角較開的 L，頭尾距離也接近路徑長度
            kind = .lShape
        } else if gap / length > 0.82 {
            // 頭尾距離接近路徑長度：直線
            if gap <= shortLineLimit {
                kind = .shortLine
            } else {
                kind = abs(last.x - first.x) >= abs(last.y - first.y) ? .longHorizontal : .longVertical
            }
        } else {
            kind = .unknown
        }

        // 在 Xcode 的 console 可以看到每一筆的判斷依據，調整門檻時使用
        var summary = String(format: "kind=%@ length=%.0f gap=%.0f fill=%.2f aspect=%.2f size=%.0fx%.0f tilt=%.0f",
                             kind.rawValue, length, gap, fill, aspect, bounds.width, bounds.height,
                             fit.angle * 180 / .pi)
        if let bend = bend(points) {
            summary += String(format: " arms=%.0f/%.0f angle=%.0f straight=%.2f dev=%.2f",
                              bend.firstArm, bend.lastArm, bend.angle, bend.straightness, bend.deviation)
        }
        logger.info("\(summary, privacy: .public)")
        return kind
    }

    /// 把筆畫在離頭尾連線最遠的那一點分成兩段之後量到的數字
    struct Bend {
        /// 轉角在 points 裡的位置
        var corner: Int
        /// 兩段各自的頭尾距離
        var firstArm: CGFloat
        var lastArm: CGFloat
        /// 兩段的夾角（度）
        var angle: CGFloat
        /// 兩段的「頭尾距離 ÷ 路徑長度」取較小的，直線接近 1
        var straightness: CGFloat
        /// 兩段的「離連線最遠的距離 ÷ 頭尾距離」取較大的，直線接近 0
        var deviation: CGFloat
    }

    static func bend(_ points: [CGPoint]) -> Bend? {
        guard points.count >= 5, let first = points.first, let last = points.last else { return nil }
        let chord = hypot(last.x - first.x, last.y - first.y)
        guard chord > 1 else { return nil }

        var corner = 0
        var farthest: CGFloat = 0
        for (index, point) in points.enumerated() {
            let distance = abs((last.x - first.x) * (first.y - point.y) - (first.x - point.x) * (last.y - first.y)) / chord
            if distance > farthest {
                farthest = distance
                corner = index
            }
        }
        guard corner > 0, corner < points.count - 1 else { return nil }

        let turn = points[corner]
        let firstArm = Array(points[...corner])
        let lastArm = Array(points[corner...])
        let a = hypot(turn.x - first.x, turn.y - first.y)
        let b = hypot(last.x - turn.x, last.y - turn.y)
        guard a > 1, b > 1 else { return nil }
        let cosine = ((first.x - turn.x) * (last.x - turn.x) + (first.y - turn.y) * (last.y - turn.y)) / (a * b)
        return Bend(corner: corner, firstArm: a, lastArm: b,
                    angle: acos(min(max(cosine, -1), 1)) * 180 / .pi,
                    straightness: min(a / pathLength(firstArm), b / pathLength(lastArm)),
                    deviation: max(maxDeviation(firstArm) / a, maxDeviation(lastArm) / b))
    }

    /// L 形：兩段直線以接近直角相接。回傳轉角在 points 裡的位置，不是 L 形就回傳 nil。
    /// 弧線會因為兩段不夠直或夾角太大而被排除；偏差門檻再放寬的話，小弧線會被當成 L 形。
    static func lCorner(_ points: [CGPoint]) -> Int? {
        guard let bend = bend(points) else { return nil }
        let short = min(bend.firstArm, bend.lastArm)
        let long = max(bend.firstArm, bend.lastArm)
        guard short >= 20, long <= 170, short / long >= 0.25,
              bend.straightness >= 0.86, bend.deviation <= 0.145,
              bend.angle >= 66, bend.angle <= 114 else { return nil }
        return bend.corner
    }

    /// 各點離頭尾連線的最大距離
    static func maxDeviation(_ points: [CGPoint]) -> CGFloat {
        guard let first = points.first, let last = points.last else { return 0 }
        let chord = max(hypot(last.x - first.x, last.y - first.y), 0.001)
        return points.map {
            abs((last.x - first.x) * (first.y - $0.y) - (first.x - $0.x) * (last.y - first.y)) / chord
        }.max() ?? 0
    }

    static func pathLength(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    static func boundingBox(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 最貼合筆畫的外框：把筆畫每 3 度轉一次，取外框面積最小的角度。
    /// - angle：筆畫相對於正向的傾斜角（弧度），範圍 -45° 到 45°
    /// - size：轉正之後的外框大小
    /// - center：外框中心的螢幕座標
    static func bestFit(_ points: [CGPoint]) -> (angle: CGFloat, size: CGSize, center: CGPoint) {
        var best: (angle: CGFloat, bounds: CGRect) = (0, boundingBox(points))
        for degrees in stride(from: 3.0, to: 90.0, by: 3.0) {
            let angle = CGFloat(degrees) * .pi / 180
            let bounds = boundingBox(points.map { rotate($0, by: -angle) })
            if bounds.width * bounds.height < best.bounds.width * best.bounds.height * 0.98 {
                best = (angle, bounds)
            }
        }
        // 外框中心在轉過的座標系裡，轉回螢幕座標
        let center = rotate(CGPoint(x: best.bounds.midX, y: best.bounds.midY), by: best.angle)
        if best.angle > .pi / 4 {
            // 超過 45 度時改成往另一邊轉，寬高互換
            return (best.angle - .pi / 2, CGSize(width: best.bounds.height, height: best.bounds.width), center)
        }
        return (best.angle, best.bounds.size, center)
    }

    static func rotate(_ point: CGPoint, by angle: CGFloat) -> CGPoint {
        CGPoint(x: point.x * cos(angle) - point.y * sin(angle),
                y: point.x * sin(angle) + point.y * cos(angle))
    }

    /// 把筆畫頭尾相連當成多邊形，用鞋帶公式算面積
    static func polygonArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count >= 3 else { return 0 }
        var sum: CGFloat = 0
        for index in points.indices {
            let a = points[index]
            let b = points[(index + 1) % points.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }
}
