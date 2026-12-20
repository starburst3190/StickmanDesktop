// 畫出 App 圖示（1024×1024，不含透明度）：一支鉛筆正在收尾火柴人的頭，它已經一腳把一格 icon 踢裂。
// 顏色和火柴人的比例取自 App 本身，所以要和 AppIcon.swift 一起編譯。在專案根目錄執行：
//
//   swiftc -O -o /tmp/make-app-icon tools/make-app-icon.swift StickmanDesktop/AppIcon.swift
//   /tmp/make-app-icon StickmanDesktop/Assets.xcassets/AppIcon.appiconset/AppIcon.png

import SwiftUI
import AppKit

let S: CGFloat = 1024
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
/// 一排的格子數
let gridCells: CGFloat = 4

struct Pose {
    var hip = CGPoint.zero
    var neck: CGPoint, head: CGPoint
    var fElbow: CGPoint, fHand: CGPoint, bElbow: CGPoint, bHand: CGPoint
    var fKnee: CGPoint, fFoot: CGPoint, bKnee: CGPoint, bFoot: CGPoint
    var gaze = CGVector(dx: 0.6, dy: -0.3)
    var angry = false
    /// 頭還沒畫完：缺口的中心角度和寬度（度，0 是右邊、90 是下面）
    var headGap: (center: Double, width: Double)? = nil
}

/// 以 App 裡火柴人的比例畫：origin 是髖部在畫布上的位置，scale 是 App 的 1 點等於幾個像素
func drawStickman(_ c: inout GraphicsContext, pose p: Pose, origin o: CGPoint, scale s: CGFloat, weight w: CGFloat = 1.3, line: Color, face: Color) {
    func pt(_ q: CGPoint) -> CGPoint { CGPoint(x: o.x + q.x * s, y: o.y + q.y * s) }
    let style = StrokeStyle(lineWidth: 3.5 * s * w, lineCap: .round, lineJoin: .round)
    var limbs = Path()
    limbs.addLines([pt(p.neck), pt(p.bElbow), pt(p.bHand)])
    limbs.addLines([pt(p.hip), pt(p.bKnee), pt(p.bFoot)])
    limbs.addLines([pt(p.hip), pt(p.neck)])
    limbs.addLines([pt(p.hip), pt(p.fKnee), pt(p.fFoot)])
    limbs.addLines([pt(p.neck), pt(p.fElbow), pt(p.fHand)])
    c.stroke(limbs, with: .color(line), style: style)
    let r = 8.5 * s, h = pt(p.head)
    let head = Path(ellipseIn: CGRect(x: h.x - r, y: h.y - r, width: r * 2, height: r * 2))
    c.fill(head, with: .color(face))
    if let gap = p.headGap {
        var arc = Path()
        arc.addArc(center: h, radius: r, startAngle: .degrees(gap.center + gap.width / 2), endAngle: .degrees(gap.center + 360 - gap.width / 2), clockwise: false)
        c.stroke(arc, with: .color(line), style: StrokeStyle(lineWidth: 3 * s * w, lineCap: .round))
    } else {
        c.stroke(head, with: .color(line), lineWidth: 3 * s * w)
    }
    let e = CGPoint(x: h.x + p.gaze.dx * 2.2 * s, y: h.y + p.gaze.dy * 2.2 * s)
    for side in [-1.0, 1.0] {
        let eye = CGRect(x: e.x + side * 2.5 * s - 1.6 * s, y: e.y - 1.6 * s, width: 3.2 * s, height: 3.2 * s)
        c.fill(Path(ellipseIn: eye), with: .color(line))
    }
    if p.angry {
        var brows = Path()
        for side in [-1.0, 1.0] {
            brows.move(to: CGPoint(x: e.x + side * 5.0 * s, y: e.y - 5.6 * s))
            brows.addLine(to: CGPoint(x: e.x + side * 1.0 * s, y: e.y - 3.2 * s))
        }
        c.stroke(brows, with: .color(line), style: StrokeStyle(lineWidth: 1.9 * s, lineCap: .round))
    }
}

/// 桌布的格線。cells 是一排有幾格，線落在離邊緣半格的位置。
func grid(_ c: inout GraphicsContext, color: Color) {
    let step = S / gridCells
    var g = Path()
    var v = step / 2
    while v < S { g.move(to: CGPoint(x: v, y: 0)); g.addLine(to: CGPoint(x: v, y: S)); g.move(to: CGPoint(x: 0, y: v)); g.addLine(to: CGPoint(x: S, y: v)); v += step }
    c.stroke(g, with: .color(color), lineWidth: 5)
}

/// 從 origin 往外的裂痕，畫在 shape 裡面
func crack(_ c: inout GraphicsContext, in shape: Path, branches: [[CGPoint]], width: CGFloat = 16) {
    var path = Path()
    for b in branches { path.addLines(b) }
    var clipped = c
    clipped.clip(to: shape)
    clipped.stroke(path, with: .color(Color.white.opacity(0.55)), style: StrokeStyle(lineWidth: width * 0.75, lineCap: .round, lineJoin: .round))
    clipped.translateBy(x: -6, y: -6)
    clipped.stroke(path, with: .color(Color.ink.opacity(0.9)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
}

func piece(_ c: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ turn: Double, _ color: Color) {
    var p = c
    p.translateBy(x: x, y: y)
    p.rotate(by: .radians(turn))
    p.fill(Path(roundedRect: CGRect(x: -size / 2, y: -size / 2, width: size, height: size), cornerRadius: size * 0.24, style: .continuous), with: .color(color))
}

func tilePath(_ r: CGRect) -> Path { Path(roundedRect: r, cornerRadius: r.width * 0.23, style: .continuous) }

/// 一支鉛筆：從 base 往 dir 方向，總長 length，粗 width
func pencil(_ c: inout GraphicsContext, base: CGPoint, dir: CGVector, length: CGFloat, width: CGFloat) {
    let n = hypot(dir.dx, dir.dy), ux = dir.dx / n, uy = dir.dy / n, px = -uy, py = ux
    func at(_ along: CGFloat, _ side: CGFloat) -> CGPoint { CGPoint(x: base.x + ux * along + px * side, y: base.y + uy * along + py * side) }
    let w = width / 2, cone = width * 1.3, eraser = width * 0.7
    var rubber = Path(); rubber.addLines([at(0, -w), at(eraser, -w), at(eraser, w), at(0, w)]); rubber.closeSubpath()
    var body = Path(); body.addLines([at(eraser, -w), at(length - cone, -w), at(length - cone, w), at(eraser, w)]); body.closeSubpath()
    var wood = Path(); wood.addLines([at(length - cone, -w), at(length, 0), at(length - cone, w)]); wood.closeSubpath()
    var lead = Path(); lead.addLines([at(length - cone * 0.35, -w * 0.35), at(length, 0), at(length - cone * 0.35, w * 0.35)]); lead.closeSubpath()
    c.fill(rubber, with: .color(Color(red: 0.93, green: 0.55, blue: 0.6)))
    c.fill(body, with: .color(AppIcon.grid[1].color))
    c.fill(wood, with: .color(Color(red: 0.96, green: 0.85, blue: 0.68)))
    c.fill(lead, with: .color(.ink))
    let outline = StrokeStyle(lineWidth: 14, lineCap: .round, lineJoin: .round)
    for p in [rubber, body, wood] { c.stroke(p, with: .color(.ink), style: outline) }
}

func canvasPt(_ hip: CGPoint, _ s: CGFloat, _ q: CGPoint) -> CGPoint { CGPoint(x: hip.x + q.x * s, y: hip.y + q.y * s) }
/// 從 tip 往反方向放一支鉛筆（筆尖在 tip）
func pencilAt(_ c: inout GraphicsContext, tip: CGPoint, from dir: CGVector, length: CGFloat, width: CGFloat) {
    let n = hypot(dir.dx, dir.dy)
    let base = CGPoint(x: tip.x - dir.dx / n * length, y: tip.y - dir.dy / n * length)
    pencil(&c, base: base, dir: dir, length: length, width: width)
}

/// 頭的缺口末端（筆尖停的位置）
func headTip(_ p: Pose, hip: CGPoint, s: CGFloat) -> CGPoint {
    let h = canvasPt(hip, s, p.head), g = p.headGap!
    let a = (g.center + 360 - g.width / 2) * .pi / 180
    return CGPoint(x: h.x + cos(a) * 8.5 * s, y: h.y + sin(a) * 8.5 * s)
}

/// 鉛筆從左上伸進來收尾火柴人的頭，它已經一腳把一格 icon 踢裂
func appIcon(_ c: inout GraphicsContext) {
    c.fill(Path(CGRect(x: 0, y: 0, width: S, height: S)), with: .color(.paper))
    grid(&c, color: Color.ink.opacity(0.06))
    let amber = AppIcon.grid[AppIcon.grid.count - 1].color
    let tile = CGRect(x: 640, y: 450, width: 320, height: 320)
    var t = c
    t.translateBy(x: tile.midX, y: tile.midY); t.rotate(by: .radians(0.14)); t.translateBy(x: -tile.midX, y: -tile.midY)
    let shape = tilePath(tile)
    t.fill(shape, with: .color(amber))
    crack(&t, in: shape, branches: [
        [CGPoint(x: tile.minX, y: tile.midY + 30), CGPoint(x: tile.minX + 100, y: tile.midY), CGPoint(x: tile.minX + 170, y: tile.midY + 60), CGPoint(x: tile.maxX, y: tile.midY + 20)],
        [CGPoint(x: tile.minX + 100, y: tile.midY), CGPoint(x: tile.minX + 140, y: tile.minY)],
        [CGPoint(x: tile.minX + 170, y: tile.midY + 60), CGPoint(x: tile.minX + 150, y: tile.maxY)]])
    piece(&c, 700, 870, 48, 0.5, amber)
    piece(&c, 860, 920, 38, -0.4, amber)
    let s: CGFloat = 11.5, hip = CGPoint(x: 380, y: 660)
    let pose = Pose(neck: CGPoint(x: -5, y: -21), head: CGPoint(x: -7, y: -30),
                    fElbow: CGPoint(x: 4, y: -24), fHand: CGPoint(x: 9, y: -31),
                    bElbow: CGPoint(x: -14, y: -19), bHand: CGPoint(x: -22, y: -14),
                    fKnee: CGPoint(x: 13, y: -2), fFoot: CGPoint(x: 25, y: 0),
                    bKnee: CGPoint(x: -3, y: 12), bFoot: CGPoint(x: -6, y: 25),
                    gaze: CGVector(dx: 0.9, dy: -0.1), angry: true, headGap: (center: -125, width: 70))
    drawStickman(&c, pose: pose, origin: hip, scale: s, line: .ink, face: .paper)
    pencilAt(&c, tip: headTip(pose, hip: hip, s: s), from: CGVector(dx: 0.62, dy: 0.78), length: 520, width: 72)
}

@MainActor func render(_ draw: @escaping (inout GraphicsContext) -> Void) -> Bool {
    let view = Canvas { context, _ in var c = context; draw(&c) }.frame(width: S, height: S)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 1
    guard let image = renderer.cgImage else { return false }
    // App 圖示不能有透明度：重畫到不含 alpha 的點陣圖
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: S, height: S))
    guard let flat = ctx.makeImage(),
          let data = NSBitmapImageRep(cgImage: flat).representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: URL(fileURLWithPath: output))) != nil
}

@main
struct MakeAppIcon {
    @MainActor static func main() {
        print(render(appIcon) ? "wrote \(output)" : "failed")
    }
}
