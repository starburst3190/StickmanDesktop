import SwiftUI

/// 桌面上各元件的座標。版面、火柴人和之後的畫線功能都讀這一份。
/// 原點在螢幕左上角，包含安全區域以外的範圍。
struct DeskLayout {
    static let columns = 4
    static let rows = 5

    let size: CGSize
    let safeTop: CGFloat
    let safeBottom: CGFloat

    var iconSize: CGFloat { (size.width * 0.152).rounded() }

    /// 相鄰兩欄 icon 之間、以及 icon 到螢幕邊緣的水平間距
    var columnGap: CGFloat {
        (size.width - CGFloat(Self.columns) * iconSize) / CGFloat(Self.columns + 1)
    }

    // MARK: 狀態列

    /// 時間和電池的垂直中心。有動態島的機型會落在動態島兩側。
    var statusBarMidY: CGFloat { max(safeTop - 30, safeTop / 2, 16) }

    // MARK: Dock

    var dockFrame: CGRect {
        let height = iconSize + 28
        let bottomInset = max(safeBottom - 14, 10)
        return CGRect(x: 12,
                      y: size.height - bottomInset - height,
                      width: size.width - 24,
                      height: height)
    }

    func dockIconFrame(_ index: Int) -> CGRect {
        CGRect(x: columnX(index), y: dockFrame.minY + 14, width: iconSize, height: iconSize)
    }

    /// 狀態列上電池的中心
    var batteryCenter: CGPoint { CGPoint(x: size.width * 0.83, y: statusBarMidY) }

    /// 通知的中心高度：在狀態列下面，不蓋到電池
    var bannerMidY: CGFloat { statusBarMidY + 44 }

    // MARK: 模式切換

    /// 切換沙盒和對抗的按鈕，在 dock 上方、火柴人頭頂以上
    var pageDotsFrame: CGRect {
        CGRect(x: size.width / 2 - 48, y: dockFrame.minY - 112, width: 96, height: 30)
    }

    /// 時間暫停按鈕，在模式切換按鈕右邊。暫停中是「完成」。
    var pauseButtonFrame: CGRect {
        CGRect(x: pageDotsFrame.maxX + 10, y: pageDotsFrame.minY, width: 84, height: 30)
    }

    /// 沙盒的「清空」按鈕，和對抗的時間暫停按鈕在同一個位置
    var clearButtonFrame: CGRect { pauseButtonFrame }

    /// 點 icon 之後展開的面板，在 icon 區的中間
    var panelFrame: CGRect {
        let width = min(size.width - 40, 330)
        return CGRect(x: (size.width - width) / 2, y: gridTop + 36, width: width, height: 318)
    }

    /// 暫停中的「重畫」按鈕，在模式切換按鈕左邊
    var redrawButtonFrame: CGRect {
        CGRect(x: pageDotsFrame.minX - 94, y: pageDotsFrame.minY, width: 84, height: 30)
    }

    /// 結束畫面上的「重看教學」按鈕，在成績下面
    var replayButtonFrame: CGRect {
        CGRect(x: size.width / 2 - 48, y: size.height * 0.36 + 62, width: 96, height: 30)
    }

    // MARK: 火柴人

    /// 火柴人腳踩的高度：dock 上緣
    var groundY: CGFloat { dockFrame.minY }

    /// 火柴人在 dock 上可以走到的 x 範圍
    var walkRange: ClosedRange<CGFloat> {
        (dockFrame.minX + 18)...(dockFrame.maxX - 18)
    }

    // MARK: Icon 格線

    var gridTop: CGFloat { max(safeTop, 32) + 26 }

    /// 相鄰兩列 icon 上緣的距離。保留 dock 上方 110 點給火柴人活動。
    var rowPitch: CGFloat {
        let available = dockFrame.minY - 110 - gridTop
        return min(iconSize + 44, available / CGFloat(Self.rows))
    }

    func columnX(_ column: Int) -> CGFloat {
        columnGap + CGFloat(column) * (iconSize + columnGap)
    }

    func iconFrame(row: Int, column: Int) -> CGRect {
        CGRect(x: columnX(column),
               y: gridTop + CGFloat(row) * rowPitch,
               width: iconSize,
               height: iconSize)
    }

    /// 第 index 個 icon 的位置，由左到右、由上到下排列
    func iconFrame(slot index: Int) -> CGRect {
        iconFrame(row: index / Self.columns, column: index % Self.columns)
    }
}
