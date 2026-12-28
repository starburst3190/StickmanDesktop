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

    /// dock 離螢幕左、右、下三邊的距離。三邊一樣，圓角才會和螢幕的圓角同心。
    static let dockInset: CGFloat = 12
    /// 沒有圓角的螢幕（有 home 鍵的機型）dock 也保留一點圓角
    static let dockMinimumRadius: CGFloat = 12
    /// 火柴人身體中心到外側那隻腳的距離（站著時兩腳張開的一半）
    static let footReach: CGFloat = 8
    /// dock 上緣兩端往下彎的寬度和圓角半徑的比例。從 .continuous 圓角矩形的實際路徑量的：
    /// 半徑 38 到 48.5 時，離邊緣 0.82 倍半徑以外的上緣比 groundY 低不到 1.5 點。
    static let curveShare: CGFloat = 0.82

    /// dock 上緣的高度。火柴人站的地面和存起來的筆畫都以這個高度為準，任何機型都不能改。
    private var dockTop: CGFloat {
        let height = iconSize + 28
        let bottomInset = max(safeBottom - 14, 10)
        return size.height - bottomInset - height
    }

    /// 上緣固定在 dockTop，左右和下面離螢幕邊緣都是 dockInset
    var dockFrame: CGRect {
        let inset = Self.dockInset
        return CGRect(x: inset, y: dockTop, width: size.width - 2 * inset, height: size.height - inset - dockTop)
    }

    /// dock 圓角最多是 dock 高度的這個比例。實機的 dock 高 108 點、圓角約 40 點；
    /// 這裡的 dock 只有 96 點高，用同心的圓角兩端會變成半圓，看起來太圓。
    static let dockRadiusShare: CGFloat = 0.4

    /// dock 四個角的圓角：螢幕圓角減掉 dock 離邊緣的距離（和螢幕同心），
    /// 最多 dock 高度的 dockRadiusShare 倍，也不小於 dockMinimumRadius。
    var dockCornerRadius: CGFloat {
        min(max(screenCornerRadius - Self.dockInset, Self.dockMinimumRadius), dockFrame.height * Self.dockRadiusShare)
    }

    /// dock 上緣兩端因為圓角往下彎的寬度：離 dock 左右邊緣這麼近的地方不能站、不能放東西
    var dockCurveInset: CGFloat { Self.curveShare * dockCornerRadius }

    /// dock 上緣平的部分。球和箱子只能待在這個範圍裡，不然靠兩端的東西會懸空。
    var floorRange: ClosedRange<CGFloat> {
        (dockFrame.minX + dockCurveInset)...(dockFrame.maxX - dockCurveInset)
    }

    /// dock 裡的 icon 放在 dock 的垂直中間
    func dockIconFrame(_ index: Int) -> CGRect {
        CGRect(x: columnX(index), y: (dockFrame.midY - iconSize / 2).rounded(), width: iconSize, height: iconSize)
    }

    /// 螢幕的圓角半徑（點）。系統沒有公開的 API，依螢幕大小查表；查不到的大小用 fallbackCornerRadius。
    var screenCornerRadius: CGFloat {
        let short = min(size.width, size.height), long = max(size.width, size.height)
        // iPad 的螢幕比較大，圓角比較小
        if short >= 700 { return 18 }
        for entry in Self.cornerRadii where abs(entry.short - short) < 1 && abs(entry.long - long) < 1 {
            return entry.radius
        }
        return Self.fallbackCornerRadius
    }

    static let fallbackCornerRadius: CGFloat = 47

    /// 已知的螢幕大小（直向的寬和高，點）和它的圓角
    private static let cornerRadii: [(short: CGFloat, long: CGFloat, radius: CGFloat)] = [
        (393, 852, 55), (402, 874, 62), (430, 932, 55), (440, 956, 62), (420, 912, 62),
        (390, 844, 47.33), (428, 926, 53.33), (375, 812, 44), (414, 896, 41.5),
        // 有 home 鍵的機型，螢幕是直角
        (375, 667, 0), (414, 736, 0), (320, 568, 0),
    ]

    /// 狀態列上電池的中心
    var batteryCenter: CGPoint { CGPoint(x: size.width * 0.83, y: statusBarMidY) }

    /// 通知的中心高度：在狀態列下面，不蓋到電池
    var bannerMidY: CGFloat { statusBarMidY + 44 }

    // MARK: 模式切換

    /// 切換沙盒和對抗的按鈕，在 dock 上方、火柴人頭頂以上
    var pageDotsFrame: CGRect {
        CGRect(x: size.width / 2 - 48, y: dockFrame.minY - 112, width: 96, height: 30)
    }

    /// 對抗進行中收合的模式切換按鈕：只剩兩個點，中心不變
    var pageDotsCollapsedFrame: CGRect {
        CGRect(x: pageDotsFrame.midX - 20, y: pageDotsFrame.minY, width: 40, height: pageDotsFrame.height)
    }

    /// 時間暫停按鈕，在模式切換按鈕右邊。暫停中是「完成」。
    var pauseButtonFrame: CGRect {
        CGRect(x: pageDotsFrame.maxX + 10, y: pageDotsFrame.minY, width: 84, height: 30)
    }

    /// 沙盒的「清空」按鈕，和對抗的時間暫停按鈕在同一個位置
    var clearButtonFrame: CGRect { pauseButtonFrame }

    /// 開場時火柴人說話的泡泡能用的範圍：泡泡寬度固定，下緣在模式切換按鈕上方（不蓋住按鈕），往上長。
    /// 左右不超出螢幕；尾巴從下緣伸到火柴人頭上。
    func welcomeBubbleFrame(head: CGPoint) -> CGRect {
        let width = min(size.width - 32, 270), height: CGFloat = 170
        let bottom = min(head.y - StickmanSkeleton.headRadius - 16, pageDotsFrame.minY - 18)
        let x = min(max(head.x - width / 2, 16), size.width - 16 - width)
        return CGRect(x: x, y: bottom - height, width: width, height: height)
    }

    /// 開場右上角的「跳過」：在狀態列和第一排 icon 中間
    var welcomeSkipFrame: CGRect {
        let width: CGFloat = 64, height: CGFloat = 30
        let midY = (statusBarMidY + gridTop) / 2
        return CGRect(x: size.width - 20 - width, y: midY - height / 2, width: width, height: height)
    }

    /// 長按選取時的「刪除」按鈕：在按的位置上方，太靠近螢幕上緣時放到下方
    func deleteButtonFrame(near point: CGPoint) -> CGRect {
        let width: CGFloat = 84, height: CGFloat = 36, gap: CGFloat = 36
        let x = min(max(point.x - width / 2, 16), size.width - 16 - width)
        var y = point.y - gap - height
        if y < safeTop + 8 { y = point.y + gap }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// 點 icon 之後展開的面板，在 icon 區的中間（時鐘用這個大小，其他面板只有高度不同）
    var panelFrame: CGRect {
        let width = min(size.width - 40, 330)
        return CGRect(x: (size.width - width) / 2, y: gridTop + 36, width: width, height: 318)
    }

    /// 筆記面板的高度。文字比較多，比其他面板高。
    static let storyPanelHeight: CGFloat = 470

    /// 收藏面板上「你畫的它」的高度，和下面那行日期的高度
    static let statsDrawingHeight: CGFloat = 128
    static let statsCaptionHeight: CGFloat = 26
    /// 還沒有圖時那句說明（兩行）的高度
    static let statsEmptyHeight: CGFloat = 38
    /// 圖（或說明）和下面第一列之間的距離
    static let statsDrawingGap: CGFloat = 6

    /// 收藏面板上圖的高度。螢幕比較矮、面板放不下時縮小。
    var statsDrawingHeight: CGFloat {
        let wanted = panelFrame.height + Self.statsDrawingHeight + Self.statsCaptionHeight + Self.statsDrawingGap
        return max(40, Self.statsDrawingHeight - (wanted - panelFrame(for: .stats, hasDrawing: true).height))
    }

    /// 各個 icon 展開的面板。筆記、影片和收藏比較高，設定比較矮，下緣至少離 dock 20 點。
    /// hasDrawing 是有沒有「你畫的它」，只影響收藏。
    func panelFrame(for feature: DeskWorld.IconFeature, hasDrawing: Bool = false) -> CGRect {
        var frame = panelFrame
        let height: CGFloat? = switch feature {
        case .story: Self.storyPanelHeight
        case .video: Self.videoPanelHeight
        case .settings: Self.settingsPanelHeight
        case .stats: frame.height + Self.statsDrawingGap
            + (hasDrawing ? Self.statsDrawingHeight + Self.statsCaptionHeight : Self.statsEmptyHeight)
        case .away: nil
        }
        if let height {
            frame.size.height = min(height, dockFrame.minY - 20 - frame.minY)
        }
        return frame
    }

    /// 筆記面板右上角的「重看開場」按鈕，和標題同一列
    var storyReplayFrame: CGRect {
        let panel = panelFrame(for: .story)
        let width: CGFloat = 92, height: CGFloat = 30
        return CGRect(x: panel.maxX - 18 - width, y: panel.minY + 18 + (40 - height) / 2, width: width, height: height)
    }

    /// 影片面板的高度
    static let videoPanelHeight: CGFloat = 372

    /// 影片面板下方的「在 YouTube 看」，在「點其他地方關閉」上面
    var videoWatchFrame: CGRect {
        let panel = panelFrame(for: .video)
        let height: CGFloat = 44
        return CGRect(x: panel.minX + 20, y: panel.maxY - 14 - 14 - 12 - height, width: panel.width - 40, height: height)
    }

    /// 設定面板的高度
    static let settingsPanelHeight: CGFloat = 266

    /// 設定面板的「音效」那一列，整列都可以點
    var settingsSoundFrame: CGRect {
        let panel = panelFrame(for: .settings)
        return CGRect(x: panel.minX + 20, y: panel.minY + 74, width: panel.width - 40, height: 52)
    }

    /// 設定面板的「音量」那一列，在「音效」下面。按在這一列的任何地方都是調音量。
    var settingsVolumeFrame: CGRect {
        let sound = settingsSoundFrame
        return CGRect(x: sound.minX, y: sound.maxY + 10, width: sound.width, height: 52)
    }

    /// 音量滑桿的圓鈕半徑
    static let volumeKnobRadius: CGFloat = 12

    /// 音量滑桿圓鈕的中心能到的範圍：最左是最小聲，最右是最大聲。左邊留給「音量」兩個字。
    var settingsVolumeTrack: CGRect {
        let row = settingsVolumeFrame
        let left: CGFloat = 78, right: CGFloat = 14 + Self.volumeKnobRadius
        return CGRect(x: row.minX + left, y: row.midY - 3, width: row.width - left - right, height: 6)
    }

    /// 時鐘面板上「假裝離開了多久」那一排按鈕的第 index 個（順序和 PretendAway.allCases 一樣），在面板下半部
    func awayChoiceFrame(_ index: Int) -> CGRect {
        let count = PretendAway.allCases.count
        let panel = panelFrame
        let side: CGFloat = 20, gap: CGFloat = 8
        let width = (panel.width - 2 * side - CGFloat(count - 1) * gap) / CGFloat(count)
        return CGRect(x: panel.minX + side + CGFloat(index) * (width + gap), y: panel.minY + 204,
                      width: width, height: 36)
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

    /// 還在半空中的東西可以到達的 x 範圍：高過圓角時是 outer，越接近地面越往 inner 縮，落地時等於 inner。
    /// 掉在 dock 兩端上方的東西會沿著這條斜線往內移，不會停在圓角上。
    func fallRange(height: CGFloat, outer: ClosedRange<CGFloat>, inner: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        let corner = dockCurveInset
        let share = corner > 0 ? min(max(1 - height / corner, 0), 1) : 1
        let lower = outer.lowerBound + (inner.lowerBound - outer.lowerBound) * share
        let upper = outer.upperBound + (inner.upperBound - outer.upperBound) * share
        return lower...max(lower, upper)
    }

    /// 火柴人在 dock 上可以走到的 x 範圍：外側那隻腳也要踩在上緣平的部分，
    /// 而且離 dock 邊緣至少 18 點（圓角很小的機型）
    var walkRange: ClosedRange<CGFloat> {
        let inset = max(18, dockCurveInset + Self.footReach)
        return (dockFrame.minX + inset)...(dockFrame.maxX - inset)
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
