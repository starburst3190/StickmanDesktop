import SwiftUI

/// 桌面上的一個 App icon。圖案全部用程式畫，沒有使用任何現有 App 的圖示。
struct AppIcon: Identifiable {
    let id: Int
    let name: String
    let glyph: IconGlyph
    let color: Color
}

extension AppIcon {
    /// 格線上的 icon，順序就是位置（由左到右、由上到下）
    static let grid: [AppIcon] = [
        AppIcon(id: 0, name: "筆記", glyph: .note, color: Color(hex: 0xF0B429)),
        AppIcon(id: 1, name: "天氣", glyph: .sun, color: Color(hex: 0x3B94E0)),
        AppIcon(id: 2, name: "音樂", glyph: .bars, color: Color(hex: 0xE5484D)),
        AppIcon(id: 3, name: "相簿", glyph: .mountain, color: Color(hex: 0x46A97A)),
        AppIcon(id: 4, name: "地圖", glyph: .pin, color: Color(hex: 0x2FA8A0)),
        AppIcon(id: 5, name: "時鐘", glyph: .clock, color: Color(hex: 0x2B2B2E)),
        AppIcon(id: 6, name: "計算機", glyph: .keypad, color: Color(hex: 0x6E6E76)),
        AppIcon(id: 7, name: "日曆", glyph: .calendar, color: Color(hex: 0xE8633A)),
        AppIcon(id: 8, name: "設定", glyph: .sliders, color: Color(hex: 0x8A8F98)),
        AppIcon(id: 9, name: "影片", glyph: .play, color: Color(hex: 0x7A5AE0)),
        AppIcon(id: 10, name: "書", glyph: .book, color: Color(hex: 0xC9772B)),
        AppIcon(id: 11, name: "健康", glyph: .heart, color: Color(hex: 0xE5539B)),
        AppIcon(id: 12, name: "商店", glyph: .bag, color: Color(hex: 0x2F7FE6)),
        AppIcon(id: 13, name: "收藏", glyph: .star, color: Color(hex: 0xD9A21B)),
    ]

    static let dock: [AppIcon] = [
        AppIcon(id: 100, name: "訊息", glyph: .bubble, color: Color(hex: 0x3FB950)),
        AppIcon(id: 101, name: "信箱", glyph: .envelope, color: Color(hex: 0x2F86E8)),
        AppIcon(id: 102, name: "瀏覽", glyph: .compass, color: Color(hex: 0x20A4B8)),
        AppIcon(id: 103, name: "相機", glyph: .camera, color: Color(hex: 0x55565C)),
    ]
}

struct IconView: View {
    let icon: AppIcon
    let size: CGFloat

    var body: some View {
        Canvas { context, canvasSize in
            let inset = canvasSize.width * 0.24
            let rect = CGRect(origin: .zero, size: canvasSize).insetBy(dx: inset, dy: inset)
            icon.glyph.draw(in: &context, rect: rect)
        }
        .frame(width: size, height: size)
        .background(icon.color, in: RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
    }
}

enum IconGlyph {
    case note, sun, bars, mountain, pin, clock, keypad, calendar, sliders
    case play, book, heart, bag, star, bubble, envelope, compass, camera

    /// 在 rect 內畫出白色圖案。座標以 0...1 表示，再換算到 rect。
    /// fills 是白色的部分，holes 是從白色裡挖掉、露出底色的部分。
    func draw(in context: inout GraphicsContext, rect: CGRect) {
        let s = rect.width

        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0.07) -> Path {
            Path(roundedRect: CGRect(x: rect.minX + x * s, y: rect.minY + y * s, width: w * s, height: h * s),
                 cornerRadius: r * s)
        }
        func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: rect.minX + (x - r) * s, y: rect.minY + (y - r) * s,
                                   width: 2 * r * s, height: 2 * r * s))
        }
        func polygon(_ points: [(CGFloat, CGFloat)]) -> Path {
            var path = Path()
            path.addLines(points.map { point($0.0, $0.1) })
            path.closeSubpath()
            return path
        }
        func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ width: CGFloat) -> Path {
            var path = Path()
            path.move(to: point(a.0, a.1))
            path.addLine(to: point(b.0, b.1))
            return path.strokedPath(StrokeStyle(lineWidth: width * s, lineCap: .round))
        }

        var fills: [Path] = []
        var holes: [Path] = []

        switch self {
        case .note:
            fills = [box(0.08, 0.14, 0.84, 0.15), box(0.08, 0.43, 0.84, 0.15), box(0.08, 0.72, 0.52, 0.15)]
        case .sun:
            fills = [dot(0.5, 0.5, 0.2)]
            for index in 0..<8 {
                let angle = CGFloat(index) * .pi / 4
                fills.append(line((0.5 + 0.33 * cos(angle), 0.5 + 0.33 * sin(angle)),
                                  (0.5 + 0.45 * cos(angle), 0.5 + 0.45 * sin(angle)), 0.09))
            }
        case .bars:
            fills = [box(0.07, 0.5, 0.17, 0.42), box(0.3, 0.2, 0.17, 0.72),
                     box(0.53, 0.38, 0.17, 0.54), box(0.76, 0.08, 0.17, 0.84)]
        case .mountain:
            fills = [polygon([(0, 0.9), (0.34, 0.3), (0.58, 0.68), (0.72, 0.5), (1, 0.9)]), dot(0.78, 0.2, 0.11)]
        case .pin:
            fills = [dot(0.5, 0.36, 0.3), polygon([(0.25, 0.53), (0.75, 0.53), (0.5, 0.98)])]
            holes = [dot(0.5, 0.36, 0.11)]
        case .clock:
            fills = [dot(0.5, 0.5, 0.48)]
            holes = [line((0.5, 0.5), (0.5, 0.22), 0.09), line((0.5, 0.5), (0.7, 0.6), 0.09)]
        case .keypad:
            for row in 0..<3 {
                for column in 0..<3 {
                    fills.append(dot(0.18 + 0.32 * CGFloat(column), 0.18 + 0.32 * CGFloat(row), 0.11))
                }
            }
        case .calendar:
            fills = [box(0.06, 0.1, 0.88, 0.84, 0.14)]
            holes = [box(0.06, 0.3, 0.88, 0.07, 0), dot(0.5, 0.65, 0.12)]
        case .sliders:
            fills = [line((0.06, 0.3), (0.94, 0.3), 0.09), line((0.06, 0.7), (0.94, 0.7), 0.09),
                     dot(0.34, 0.3, 0.15), dot(0.66, 0.7, 0.15)]
            holes = [dot(0.34, 0.3, 0.07), dot(0.66, 0.7, 0.07)]
        case .play:
            fills = [polygon([(0.2, 0.08), (0.92, 0.5), (0.2, 0.92)])]
        case .book:
            fills = [box(0.02, 0.14, 0.45, 0.72), box(0.53, 0.14, 0.45, 0.72)]
        case .heart:
            fills = [dot(0.29, 0.34, 0.25), dot(0.71, 0.34, 0.25), polygon([(0.07, 0.46), (0.93, 0.46), (0.5, 0.95)])]
        case .bag:
            var handle = Path()
            handle.addArc(center: point(0.5, 0.32), radius: 0.2 * s,
                          startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            fills = [box(0.08, 0.3, 0.84, 0.66, 0.12),
                     handle.strokedPath(StrokeStyle(lineWidth: 0.08 * s, lineCap: .round))]
        case .star:
            var points: [(CGFloat, CGFloat)] = []
            for index in 0..<10 {
                let radius: CGFloat = index.isMultiple(of: 2) ? 0.5 : 0.21
                let angle = -CGFloat.pi / 2 + CGFloat(index) * .pi / 5
                points.append((0.5 + radius * cos(angle), 0.53 + radius * sin(angle)))
            }
            fills = [polygon(points)]
        case .bubble:
            fills = [box(0.02, 0.1, 0.96, 0.66, 0.22), polygon([(0.22, 0.7), (0.22, 0.96), (0.5, 0.7)])]
        case .envelope:
            fills = [box(0.02, 0.16, 0.96, 0.68, 0.1)]
            holes = [line((0.1, 0.27), (0.5, 0.56), 0.07), line((0.5, 0.56), (0.9, 0.27), 0.07)]
        case .compass:
            fills = [dot(0.5, 0.5, 0.48)]
            holes = [polygon([(0.5, 0.14), (0.62, 0.5), (0.5, 0.86), (0.38, 0.5)])]
        case .camera:
            fills = [box(0.02, 0.22, 0.96, 0.66, 0.14), box(0.3, 0.1, 0.4, 0.2, 0.06)]
            holes = [dot(0.5, 0.55, 0.19)]
        }

        context.drawLayer { layer in
            for path in fills {
                layer.fill(path, with: .color(.white))
            }
            layer.blendMode = .destinationOut
            for path in holes {
                layer.fill(path, with: .color(.black))
            }
        }
    }
}

extension Color {
    /// 用 0xRRGGBB 建立顏色
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// 火柴人和文字共用的墨色
    static let ink = Color(hex: 0x1E1E22)
    /// 桌布的紙張底色
    /// 預告、警示用的紅色
    static let warning = Color(hex: 0xD8452F)
    static let paper = Color(hex: 0xF4EFE4)
    /// icon 名稱前面「這裡有東西」的小圓點
    static let newDot = Color(hex: 0x2F86E8)
}
