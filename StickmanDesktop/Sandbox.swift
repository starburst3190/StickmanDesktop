import SwiftUI

/// 沙盒裡畫的東西的存檔，App 關掉再打開時還在。
///
/// 只存每樣東西的種類和筆跡的螢幕座標，讀回來時重新建立物件。
/// 沒有給檔案位置時只留在記憶體裡（測試用）。
final class SandboxStore {
    struct Record: Codable {
        enum Kind: String, Codable { case line, ball, box }
        var kind: Kind
        /// 筆跡的螢幕座標，每個點是 [x, y]
        var points: [[Double]]

        init?(_ item: DeskItem) {
            switch item.shape {
            case .ink: kind = .line
            case .ball: kind = .ball
            case .box: kind = .box
            case .sword, .gun, .barrier: return nil
            }
            points = item.worldPoints.map { [Double($0.x), Double($0.y)] }
        }

        /// 讀回來的東西都當成火柴人已經玩過，它之後想到才會再去玩
        var item: DeskItem? {
            let stroke = points.compactMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
            var item: DeskItem?
            switch kind {
            case .line: item = DeskItem(fixedLine: stroke)
            case .ball: item = DeskItem(points: stroke, kind: .circle)
            case .box: item = DeskItem(points: stroke, kind: .box)
            }
            item?.isThreat = false
            item?.isDone = true
            return item
        }
    }

    private struct File: Codable {
        var width: Double
        var height: Double
        var records: [Record]
    }

    private let url: URL?
    private var memory: File?

    /// App 的存檔位置。不是從 App 執行時（沒有 bundle identifier）回傳 nil。
    static var defaultURL: URL? {
        guard Bundle.main.bundleIdentifier != nil,
              let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return folder.appendingPathComponent("sandbox.json")
    }

    init(url: URL? = SandboxStore.defaultURL) {
        self.url = url
    }

    /// 存檔時的螢幕大小和現在不一樣就不讀：座標會對不上。
    func load(size: CGSize) -> [Record] {
        var file = memory
        if file == nil, let url, let data = try? Data(contentsOf: url) {
            file = try? JSONDecoder().decode(File.self, from: data)
        }
        guard let file, abs(file.width - size.width) < 1, abs(file.height - size.height) < 1 else { return [] }
        return file.records
    }

    func save(_ records: [Record], size: CGSize) {
        let file = File(width: size.width, height: size.height, records: records)
        memory = file
        guard let url, let data = try? JSONEncoder().encode(file) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
