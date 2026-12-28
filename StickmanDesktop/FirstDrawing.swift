import SwiftUI

/// 玩家在開場親手描的火柴人：六筆照原本畫的樣子（還沒被拉正）和畫的日期。
struct FirstDrawing: Codable, Equatable {
    /// 每一筆的點，每個點是 [x, y]，範圍 0...1。
    /// 整張圖等比例縮放、置中放進邊長 1 的正方形，所以放大到任何大小都不會變形，也不會超出去。
    var strokes: [[[Double]]]
    var date: Date

    /// strokes 是螢幕座標的筆畫。沒有任何點時回傳 nil。
    init?(strokes: [[CGPoint]], date: Date) {
        let points = strokes.flatMap { $0 }
        guard let first = points.first else { return nil }
        var box = CGRect(origin: first, size: .zero)
        for point in points { box = box.union(CGRect(origin: point, size: .zero)) }
        let side = max(box.width, box.height)
        guard side > 0 else { return nil }
        // 所有的點本來就在正方形裡，夾在 0...1 只是去掉小數的誤差
        func unit(_ value: CGFloat, _ middle: CGFloat) -> Double {
            Double(min(max(0.5 + (value - middle) / side, 0), 1))
        }
        self.strokes = strokes.map { stroke in
            stroke.map { [unit($0.x, box.midX), unit($0.y, box.midY)] }
        }
        self.date = date
    }

    /// 放進 rect 中間最大的正方形之後的筆畫
    func strokes(in rect: CGRect) -> [[CGPoint]] {
        let side = min(rect.width, rect.height)
        return strokes.map { stroke in
            stroke.compactMap { point in
                guard point.count == 2 else { return nil }
                return CGPoint(x: rect.midX + (point[0] - 0.5) * side, y: rect.midY + (point[1] - 0.5) * side)
            }
        }
    }

    /// 「2026/12/5」。固定用西元年，手機設成民國曆也一樣。
    func dateText(timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)/\(parts.month ?? 0)/\(parts.day ?? 0)"
    }
}

/// 玩家描的火柴人的存檔。只留第一次描完的那一張，之後重看開場不會蓋掉。
///
/// 沒有給檔案位置時只留在記憶體裡（測試用）。
final class FirstDrawingStore {
    private(set) var drawing: FirstDrawing?
    private let url: URL?

    /// App 的存檔位置。不是從 App 執行時（沒有 bundle identifier）回傳 nil。
    static var defaultURL: URL? {
        guard Bundle.main.bundleIdentifier != nil,
              let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return folder.appendingPathComponent("first-drawing.json")
    }

    init(url: URL? = FirstDrawingStore.defaultURL) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url) {
            drawing = try? JSONDecoder().decode(FirstDrawing.self, from: data)
        }
    }

    /// 還沒有存過才存
    func saveIfEmpty(_ new: FirstDrawing?) {
        guard drawing == nil, let new else { return }
        drawing = new
        guard let url, let data = try? JSONEncoder().encode(new) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// 「收藏」面板最上面：玩家描的火柴人和日期。還沒有時是一句說明。
/// 高度和 DeskLayout 算面板高度時用的一樣。
struct FirstDrawingView: View {
    static let emptyText = "還沒有你畫的它。到「筆記」點「重看開場」，把它畫出來。"
    private static let lineWidth: CGFloat = 3

    let drawing: FirstDrawing?
    /// 圖的高度，不含日期
    let height: CGFloat

    var body: some View {
        if let drawing {
            VStack(spacing: 0) {
                Canvas { context, size in
                    // 線有粗細，往內縮才不會被切到
                    let rect = CGRect(origin: .zero, size: size).insetBy(dx: Self.lineWidth, dy: Self.lineWidth)
                    for stroke in drawing.strokes(in: rect) {
                        var path = Path()
                        path.addLines(stroke)
                        context.stroke(path, with: .color(.ink),
                                       style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round, lineJoin: .round))
                    }
                }
                .frame(height: height)
                Text("你畫的它 · \(drawing.dateText())")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .opacity(0.55)
                    .frame(maxWidth: .infinity)
                    .frame(height: DeskLayout.statsCaptionHeight, alignment: .center)
            }
        } else {
            Text(Self.emptyText)
                .font(.system(size: 13, weight: .medium))
                .lineSpacing(3)
                .opacity(0.6)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: DeskLayout.statsEmptyHeight, alignment: .top)
        }
    }
}
