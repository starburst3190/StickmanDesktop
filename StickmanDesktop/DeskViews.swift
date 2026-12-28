import SwiftUI

/// 桌布：紙張底色加淡格線
struct WallpaperView: View {
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 24
            var grid = Path()
            var x: CGFloat = spacing
            while x < size.width {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
                x += spacing
            }
            var y: CGFloat = spacing
            while y < size.height {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                y += spacing
            }
            context.stroke(grid, with: .color(Color.ink.opacity(0.06)), lineWidth: 1)
        }
        .background(Color.paper)
    }
}

/// 自己畫的狀態列。對抗模式把時間換成存活的時間、把電量換成墨水量。
struct StatusBarView: View {
    let layout: DeskLayout
    let game: ChallengeGame
    /// 時間暫停中還能畫多少；不在暫停時是 nil
    var pauseInk: CGFloat? = nil
    /// 每次改變，電池就左右抖一下（墨水用盡）
    var shake = 0

    var body: some View {
        let isPlaying = game.phase != .idle
        ZStack(alignment: .topLeading) {
            Group {
                if isPlaying {
                    let seconds = Int(game.elapsed)
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                } else {
                    TimelineView(.everyMinute) { timeline in
                        Text(timeline.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits))
                    }
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Color.ink)
            .position(x: layout.size.width * 0.17, y: layout.statusBarMidY)

            BatteryView(level: pauseInk ?? (isPlaying ? game.ink : 1))
                .keyframeAnimator(initialValue: CGFloat(0), trigger: shake) { battery, offset in
                    battery.offset(x: offset)
                } keyframes: { _ in
                    LinearKeyframe(4, duration: 0.05)
                    LinearKeyframe(-4, duration: 0.1)
                    LinearKeyframe(3, duration: 0.1)
                    LinearKeyframe(0, duration: 0.08)
                }
                .position(x: layout.batteryCenter.x, y: layout.batteryCenter.y)
        }
    }
}

struct BatteryView: View {
    let level: CGFloat

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .stroke(Color.ink.opacity(0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(level < 0.2 ? Color(hex: 0xD8452F) : Color.ink)
                    .frame(width: max(0, min(1, level)) * 21)
                    .padding(2)
            }
            .frame(width: 25, height: 12)

            Capsule()
                .fill(Color.ink.opacity(0.45))
                .frame(width: 1.5, height: 4)
        }
    }
}

/// 格線上的 icon 和名稱。位置和是否還在由 ChallengeGame 決定。
struct IconGridView: View {
    let layout: DeskLayout
    let game: ChallengeGame
    /// 這一格的 icon 正展開成面板，格線上先不畫（名稱照常）
    var hiddenSlot: Int? = nil
    /// 名稱前面加一個小圓點的格子：點了會有東西的 icon（只在遊樂場）
    var dotSlots: Set<Int> = []
    /// 每一格顯示多少（0...1）。少給的當成 1。開場描完之後 icon 依序出現時用。
    var reveals: [CGFloat] = []

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(game.icons) { state in
                let frame = layout.iconFrame(slot: state.slot)
                let reveal = reveals.indices.contains(state.slot) ? reveals[state.slot] : 1
                if state.isAlive {
                    IconView(icon: state.icon, size: frame.width)
                        .overlay {
                            // 彈孔
                            ForEach(Array(state.holes.enumerated()), id: \.offset) { _, hole in
                                Circle()
                                    .fill(Color.ink)
                                    .overlay { Circle().stroke(Color.white.opacity(0.7), lineWidth: 1.5) }
                                    .frame(width: 8, height: 8)
                                    .position(x: hole.x * frame.width, y: hole.y * frame.height)
                            }
                        }
                        .overlay {
                            // 被踢出來的裂痕：深色的線，旁邊一條白色的反光
                            ForEach(Array(state.cracks.enumerated()), id: \.offset) { _, crack in
                                CrackShape(crack: crack)
                                    .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
                                    .offset(x: 1, y: 1)
                                CrackShape(crack: crack)
                                    .stroke(Color.ink.opacity(0.85), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: frame.width * 0.225, style: .continuous))
                        }
                        .overlay(alignment: .topTrailing) {
                            // 最佳紀錄（秒）顯示成最後一個 icon 上的紅色數字
                            if state.slot == AppIcon.grid.count - 1, game.bestScore > 0 {
                                BadgeView(text: "\(game.bestScore)")
                                    .offset(x: 8, y: -8)
                            }
                        }
                        .scaleEffect(0.8 + 0.2 * reveal)
                        .opacity(state.slot == hiddenSlot ? 0 : Double(reveal))
                        .position(x: frame.midX + state.shake, y: frame.midY)
                    Text(state.icon.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.ink.opacity(0.85))
                        // 圓點掛在名稱左邊，名稱本身維持置中
                        .overlay(alignment: .leading) {
                            if dotSlots.contains(state.slot) {
                                Circle()
                                    .fill(Color.newDot)
                                    .frame(width: 6, height: 6)
                                    .offset(x: -10)
                            }
                        }
                        .opacity(Double(reveal))
                        .position(x: frame.midX, y: frame.maxY + 11)
                }
            }
        }
    }
}

/// 一道裂痕的形狀
struct CrackShape: Shape {
    let crack: Crack

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for branch in crack.branches {
            path.addLines(branch.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) })
        }
        return path
    }
}

struct BadgeView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(Color(hex: 0xD8452F), in: Capsule())
    }
}

/// 沙盒的「清空」按鈕，有畫東西時才出現。
/// 按第一下變成「確定清空？」，幾秒內再按一下才會清掉。點擊由 DeskWorld 依位置判斷。
struct ClearButtonView: View {
    let layout: DeskLayout
    let world: DeskWorld

    var body: some View {
        if world.hasDrawings {
            let frame = layout.clearButtonFrame
            let armed = world.isClearArmed
            Text(armed ? "確定清空？" : "清空")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(armed ? Color.paper : Color.ink.opacity(0.7))
                .frame(width: frame.width, height: frame.height)
                .background(armed ? Color.warning : Color.white.opacity(0.6), in: Capsule())
                .overlay { Capsule().stroke(Color.ink.opacity(0.1), lineWidth: 1) }
                .opacity(Double(world.reveal.buttons))
                .position(x: frame.midX, y: frame.midY)
        }
    }
}

/// 長按選取時出現的「刪除」按鈕。點擊由 DeskWorld 依位置判斷。
struct DeleteButtonView: View {
    let layout: DeskLayout
    let world: DeskWorld

    var body: some View {
        if let selection = world.selection {
            let frame = layout.deleteButtonFrame(near: selection.point)
            let amount = world.selectionAmount
            HStack(spacing: 5) {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                Text("刪除")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(Color.warning)
            .frame(width: frame.width, height: frame.height)
            .background(Color.paper, in: Capsule())
            .overlay { Capsule().stroke(Color.ink.opacity(0.12), lineWidth: 1) }
            .shadow(color: Color.ink.opacity(0.18), radius: 10, y: 4)
            .scaleEffect(0.6 + 0.4 * amount)
            .opacity(Double(min(1, max(0, amount))))
            .position(x: frame.midX, y: frame.midY)
        }
    }
}

/// 模式切換按鈕：兩個點加上目前模式的名稱。點擊由 DeskWorld 依位置判斷。
struct PageDotsView: View {
    let layout: DeskLayout
    let mode: DeskWorld.Mode
    /// 對抗進行中收合：只剩兩個點
    var isCollapsed = false
    /// 顯示多少（0...1），開場描完之後最後才出現
    var reveal: CGFloat = 1

    var body: some View {
        let frame = isCollapsed ? layout.pageDotsCollapsedFrame : layout.pageDotsFrame
        HStack(spacing: 7) {
            Circle().fill(Color.ink.opacity(mode == .sandbox ? 0.85 : 0.25)).frame(width: 7, height: 7)
            Circle().fill(Color.ink.opacity(mode == .challenge ? 0.85 : 0.25)).frame(width: 7, height: 7)
            if !isCollapsed {
                Text(mode == .sandbox ? "遊樂場" : "對抗")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.ink.opacity(0.7))
                    .fixedSize()
                    .transition(.opacity)
            }
        }
        .frame(width: frame.width, height: frame.height)
        .background(Color.white.opacity(isCollapsed ? 0.45 : 0.6), in: Capsule())
        .overlay { Capsule().stroke(Color.ink.opacity(0.1), lineWidth: 1) }
        .opacity(Double(reveal))
        .position(x: frame.midX, y: frame.midY)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: isCollapsed)
    }
}

/// 時間暫停的按鈕和暫停中的畫面。點擊由 DeskWorld 依位置判斷。
/// - 教學關：同一個位置是「略過」。
/// - 平常：一顆「暫停 ×次數」的按鈕。
/// - 暫停中：整個畫面蓋一層淡藍色，按鈕變成「完成」和倒數，另外有「重畫」、目前會變成什麼的說明，
///   以及一排四種進階武器的圖示。圖示只提示有哪些武器和大概的樣子，不說明筆畫順序；
///   目前畫好的筆畫配成哪一種，那一種就反白。
struct PauseView: View {
    let layout: DeskLayout
    let world: DeskWorld

    var body: some View {
        let game = world.game
        ZStack(alignment: .topLeading) {
            if world.mode == .challenge, game.phase == .playing {
                let button = layout.pauseButtonFrame
                if game.isTutorial {
                    label("略過", isStrong: false)
                        .position(x: button.midX, y: button.midY)
                } else if let seconds = world.pauseSecondsLeft {
                    Color(hex: 0x2F4A8A).opacity(0.1)
                    label("完成 \(seconds)", isStrong: true)
                        .position(x: button.midX, y: button.midY)
                    label("重畫", isStrong: false)
                        .position(x: layout.redrawButtonFrame.midX, y: layout.redrawButtonFrame.midY)
                    Text(message)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.paper.opacity(0.9), in: Capsule())
                        .position(x: layout.size.width / 2, y: layout.pageDotsFrame.minY - 26)
                    HStack(spacing: 8) {
                        ForEach(DeskItem.Special.allCases, id: \.self) { kind in
                            WeaponChip(kind: kind, isMatched: world.pausePreview == kind)
                        }
                    }
                    .position(x: layout.size.width / 2, y: layout.pageDotsFrame.minY - 74)
                } else {
                    label("暫停 ×\(game.pauseCharges)", isStrong: false)
                        .opacity(game.pauseCharges > 0 ? 1 : 0.35)
                        .position(x: button.midX, y: button.midY)
                }
            }
        }
    }

    private var message: String {
        if let kind = world.pausePreview { return "會變成：\(kind.name)" }
        return world.pauseStrokes.isEmpty ? "時間暫停，畫一把更強的武器" : "會變成：一般的東西"
    }

    private func label(_ text: String, isStrong: Bool) -> some View {
        let frame = layout.pauseButtonFrame
        return Text(text)
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(isStrong ? Color.paper : Color.ink.opacity(0.7))
            .frame(width: frame.width, height: frame.height)
            .background(isStrong ? Color.ink.opacity(0.85) : Color.white.opacity(0.6), in: Capsule())
            .overlay { Capsule().stroke(Color.ink.opacity(0.1), lineWidth: 1) }
    }
}

/// 一種進階武器的圖示和名稱
struct WeaponChip: View {
    let kind: DeskItem.Special
    let isMatched: Bool

    var body: some View {
        let color = isMatched ? Color.paper : Color.ink.opacity(0.7)
        VStack(spacing: 2) {
            Canvas { context, _ in
                context.stroke(glyph, with: .color(color),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 28, height: 20)
            Text(kind.name)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(color)
        }
        .frame(width: 62, height: 44)
        .background(isMatched ? Color.ink.opacity(0.85) : Color.white.opacity(0.6),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.ink.opacity(0.1), lineWidth: 1)
        }
    }

    /// 28×20 範圍內的簡圖，筆畫數和辨識用的組合一樣
    private var glyph: Path {
        var path = Path()
        switch kind {
        case .greatsword:
            path.move(to: CGPoint(x: 2, y: 10))
            path.addLine(to: CGPoint(x: 26, y: 10))
            path.move(to: CGPoint(x: 8, y: 4))
            path.addLine(to: CGPoint(x: 8, y: 16))
        case .hammer:
            path.move(to: CGPoint(x: 2, y: 10))
            path.addLine(to: CGPoint(x: 15, y: 10))
            path.addRect(CGRect(x: 15, y: 4, width: 10, height: 12))
        case .machineGun:
            path.move(to: CGPoint(x: 25, y: 5))
            path.addLine(to: CGPoint(x: 6, y: 5))
            path.addLine(to: CGPoint(x: 6, y: 16))
            path.move(to: CGPoint(x: 15, y: 7))
            path.addLine(to: CGPoint(x: 14, y: 14))
        case .bomb:
            path.addEllipse(in: CGRect(x: 8, y: 7, width: 12, height: 12))
            path.move(to: CGPoint(x: 14, y: 7))
            path.addLine(to: CGPoint(x: 17, y: 2))
        }
        return path
    }
}

/// 從螢幕上方滑下來的通知：遊戲中的單句說明
struct BannerView: View {
    let layout: DeskLayout
    let world: DeskWorld

    var body: some View {
        if let banner = world.banner {
            let age = world.now.timeIntervalSince(banner.start)
            let entering = min(1, max(0, age / Banner.slide))
            let leaving = min(1, max(0, (Banner.duration - age) / Banner.slide))
            let shown = CGFloat(min(entering, leaving))
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.ink)
                    .frame(width: 30, height: 30)
                    .overlay {
                        Image(systemName: "pencil.tip")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.paper)
                    }
                Text(banner.text)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(width: layout.size.width - 28, height: 52)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.ink.opacity(0.12), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
            .opacity(shown)
            .position(x: layout.size.width / 2, y: layout.bannerMidY - (1 - shown) * 90)
        }
    }
}

/// 教學關的畫面：這一步的說明、對玩家剛才那一筆的回應，以及開始前的倒數
struct HintView: View {
    let layout: DeskLayout
    let game: ChallengeGame

    var body: some View {
        if let text = game.lessonText {
            ZStack(alignment: .topLeading) {
                capsule(text, color: .ink)
                    .position(x: layout.size.width / 2, y: layout.pageDotsFrame.minY - 26)
                if let note = game.lessonNote {
                    capsule(note, color: .warning)
                        .position(x: layout.size.width / 2, y: layout.pageDotsFrame.minY - 60)
                }
                if let seconds = game.lessonCountdown {
                    Text("\(seconds)")
                        .font(.system(size: 64, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.ink.opacity(0.8))
                        .position(x: layout.size.width / 2, y: layout.pageDotsFrame.minY - 110)
                }
            }
        }
    }

    private func capsule(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.paper.opacity(0.92), in: Capsule())
            .overlay { Capsule().stroke(Color.ink.opacity(0.1), lineWidth: 1) }
    }
}

/// 對抗結束後顯示的成績
struct GameOverView: View {
    let layout: DeskLayout
    let game: ChallengeGame

    var body: some View {
        if game.phase == .over {
            VStack(spacing: 6) {
                Text("撐了 \(game.lastScore) 秒")
                    .font(.system(size: 30, weight: .bold))
                Text(game.isNewRecord ? "新紀錄" : "最佳 \(game.bestScore) 秒")
                    .font(.system(size: 15, weight: .medium))
                    .opacity(0.7)
                Text("點一下再來一次")
                    .font(.system(size: 13))
                    .opacity(0.5)
                    .padding(.top, 8)
            }
            .foregroundStyle(Color.ink)
            .position(x: layout.size.width / 2, y: layout.size.height * 0.36)

            let replay = layout.replayButtonFrame
            Text("重看教學")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.ink.opacity(0.7))
                .frame(width: replay.width, height: replay.height)
                .background(Color.white.opacity(0.6), in: Capsule())
                .overlay { Capsule().stroke(Color.ink.opacity(0.1), lineWidth: 1) }
                .position(x: replay.midX, y: replay.midY)
        }
    }
}

struct DockView: View {
    let layout: DeskLayout
    let icons: [AppIcon]
    /// 每個 icon 左右晃動的位移（點）。少給的當成 0。
    var shakes: [CGFloat] = []
    /// dock 的底和每個 icon 顯示多少（0...1）。icon 少給的當成 1。
    var reveal: CGFloat = 1
    var iconReveals: [CGFloat] = []

    var body: some View {
        let dock = layout.dockFrame
        // 四個角都和螢幕的圓角同心
        let shape = RoundedRectangle(cornerRadius: layout.dockCornerRadius, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape
                .fill(Color.white.opacity(0.6))
                .overlay { shape.stroke(Color.ink.opacity(0.1), lineWidth: 1) }
                .frame(width: dock.width, height: dock.height)
                .opacity(Double(reveal))
                .position(x: dock.midX, y: dock.midY)

            ForEach(Array(icons.enumerated()), id: \.element.id) { index, icon in
                let frame = layout.dockIconFrame(index)
                let shown = iconReveals.indices.contains(index) ? iconReveals[index] : 1
                IconView(icon: icon, size: frame.width)
                    .scaleEffect(0.8 + 0.2 * shown)
                    .opacity(Double(shown))
                    .position(x: frame.midX + (shakes.indices.contains(index) ? shakes[index] : 0), y: frame.midY)
            }
        }
    }
}

/// 點 icon 之後展開的面板。
///
/// icon 本身移到面板左上角當標題圖示，底色從 icon 的顏色變成紙的顏色，同時放大到畫面中間；
/// 內容一列一列出現。收合時反過來：內容先消失，面板直接縮回 icon 的位置，不晃動。
/// 碰任何地方關閉，由 DeskWorld 判斷。
struct IconPanelView: View {
    let layout: DeskLayout
    let world: DeskWorld

    var body: some View {
        if let panel = world.panel {
            let opening = CGFloat(min(1, max(0, world.now.timeIntervalSince(panel.opened) / DeskWorld.IconPanel.openTime)))
            let closing = CGFloat(panel.closing.map {
                min(1, max(0, world.now.timeIntervalSince($0) / DeskWorld.IconPanel.closeTime))
            } ?? 0)
            // 展開時稍微衝過頭再回來，收合時先慢後快再慢
            let size = Self.overshoot(opening) * (1 - Self.easeInOut(closing))
            let settled = min(1, max(0, size))
            let state = world.game.icons.first { $0.slot == panel.slot }
            let shake = (state?.shake ?? 0) * (1 - settled)

            let from = layout.iconFrame(slot: panel.slot), to = world.panelFrame(for: panel.feature, layout: layout)
            let card = Self.blend(from, to, size).offsetBy(dx: shake, dy: 0)
            let badge = Self.blend(from, CGRect(x: to.minX + 20, y: to.minY + 18, width: 40, height: 40), size)
                .offsetBy(dx: shake, dy: 0)
            let icon = AppIcon.grid[panel.slot]
            let shape = RoundedRectangle(cornerRadius: lerp(from.width * 0.225, 26, settled), style: .continuous)

            ZStack(alignment: .topLeading) {
                Color.ink.opacity(0.24 * settled)
                    .frame(width: layout.size.width, height: layout.size.height)
                // 底：一開始是 icon 的顏色，放大到一半之前變成紙的顏色
                shape.fill(Color.paper)
                    .overlay { shape.fill(icon.color.opacity(1 - smoothstep(0.05, 0.5, settled))) }
                    .overlay { shape.stroke(Color.ink.opacity(0.12), lineWidth: 1) }
                    .shadow(color: Color.ink.opacity(0.2 * settled), radius: 22 * settled, y: 10 * settled)
                    .frame(width: card.width, height: card.height)
                    .position(x: card.midX, y: card.midY)
                Group {
                    switch panel.feature {
                    case .stats:
                        StatsCardView(title: icon.name, stats: world.stats, bestScore: world.game.bestScore, now: world.now,
                                      drawing: world.firstDrawing.drawing, drawingHeight: layout.statsDrawingHeight,
                                      reveal: opening, hide: closing)
                    case .away:
                        AwayCardView(title: icon.name, layout: layout, world: world, reveal: opening, hide: closing)
                    case .story:
                        StoryCardView(title: icon.name, reveal: opening, hide: closing)
                    case .video:
                        VideoCardView(title: icon.name, layout: layout, reveal: opening, hide: closing)
                    case .settings:
                        SettingsCardView(title: icon.name, layout: layout, isSoundOn: world.isSoundOn, volume: world.soundVolume,
                                         reveal: opening, hide: closing)
                    }
                }
                    .frame(width: to.width, height: to.height)
                    .position(x: to.midX, y: to.midY)
                    // 面板還沒長到那麼大的時候，超出的內容不要露出來
                    .mask {
                        shape.frame(width: card.width, height: card.height)
                            .position(x: card.midX, y: card.midY)
                    }
                // icon 從格線上的位置移到面板左上角
                IconView(icon: icon, size: from.width)
                    .overlay(alignment: .topTrailing) {
                        // 最佳紀錄的紅色數字只在「收藏」上
                        if panel.slot == DeskWorld.pressableSlot, world.game.bestScore > 0 {
                            BadgeView(text: "\(world.game.bestScore)")
                                .offset(x: 8, y: -8)
                                .opacity(1 - smoothstep(0, 0.3, settled))
                        }
                    }
                    .scaleEffect(badge.width / from.width)
                    .position(x: badge.midX, y: badge.midY)
            }
        }
    }

    private static func blend(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(x: lerp(a.minX, b.minX, t), y: lerp(a.minY, b.minY, t),
               width: lerp(a.width, b.width, t), height: lerp(a.height, b.height, t))
    }

    /// 0 到 1，結尾前會超過 1 大約 4% 再回來
    private static func overshoot(_ t: CGFloat) -> CGFloat {
        let back: CGFloat = 1.1, u = t - 1
        return 1 + (back + 1) * u * u * u + back * u * u
    }

    private static func easeInOut(_ t: CGFloat) -> CGFloat {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}

/// 「收藏」面板的內容：玩家描的火柴人、最高紀錄和其他累計的數字。
/// 左上角留 40 點給從格線移過來的 icon。
struct StatsCardView: View {
    let title: String
    let stats: StatsStore
    let bestScore: Int
    let now: Date
    /// 開場時玩家描的火柴人，還沒有是 nil
    let drawing: FirstDrawing?
    let drawingHeight: CGFloat
    /// 展開的進度（0...1）：標題、圖和每一列依序出現
    var reveal: CGFloat = 1
    /// 收合的進度（0...1）：內容在前四成就全部消失
    var hide: CGFloat = 0

    /// 一列紀錄
    struct Row: Equatable {
        var label: String
        var value: String
        var note: String? = nil
    }

    /// 由上到下的每一列
    static func rows(stats: StatsStore, bestScore: Int, now: Date) -> [Row] {
        [
            Row(label: "認識它", value: "第 \(stats.dayNumber(now: now)) 天"),
            // 沒有紀錄時 icon 上沒有紅色數字，那行說明也不顯示
            Row(label: "對抗最久撐住", value: bestScore > 0 ? "\(bestScore) 秒" : "還沒有紀錄",
                note: bestScore > 0 ? "icon 右上角的紅色數字就是這個" : nil),
            Row(label: "對抗玩過", value: "\(stats.games) 場"),
            Row(label: "總共撐了", value: duration(stats.secondsSurvived)),
            Row(label: "畫過", value: "\(stats.strokes) 筆"),
        ]
    }

    var body: some View {
        let rows = Self.rows(stats: stats, bestScore: bestScore, now: now)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Color.clear.frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                    Text("到目前為止的紀錄")
                        .font(.system(size: 12, weight: .medium))
                        .opacity(0.55)
                }
                .modifier(PanelAppear(amount: shown(0)))
                Spacer(minLength: 0)
            }
            .padding(.bottom, 12)

            FirstDrawingView(drawing: drawing, height: drawingHeight)
                .modifier(PanelAppear(amount: shown(1)))
                .padding(.bottom, DeskLayout.statsDrawingGap)

            ForEach(Array(rows.enumerated()), id: \.offset) { index, item in
                row(index + 2, item.label, item.value, note: item.note, isLast: index == rows.count - 1)
            }

            Spacer(minLength: 0)
            Text("點一下關閉")
                .font(.system(size: 11, weight: .medium))
                .opacity(0.45)
                .frame(maxWidth: .infinity)
                // 和最後一列一起出現：再晚的話展開結束時還沒完全顯示
                .modifier(PanelAppear(amount: shown(rows.count + 1)))
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private func shown(_ index: Int) -> CGFloat {
        PanelAppear.shown(index, reveal: reveal, hide: hide)
    }

    private func row(_ index: Int, _ label: String, _ value: String, note: String? = nil,
                     isLast: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                    .font(.system(size: 14, weight: .medium))
                    .opacity(0.7)
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 15, weight: .bold))
                    .monospacedDigit()
            }
            if let note {
                Text(note)
                    .font(.system(size: 11, weight: .medium))
                    .opacity(0.45)
            }
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            if !isLast { Color.ink.opacity(0.08).frame(height: 1) }
        }
        .modifier(PanelAppear(amount: shown(index)))
    }

    /// 秒數寫成「3 分 20 秒」這種形式
    static func duration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) 秒" }
        if seconds < 3600 { return "\(seconds / 60) 分 \(seconds % 60) 秒" }
        return "\(seconds / 3600) 小時 \(seconds % 3600 / 60) 分"
    }
}

/// 面板內容一列一列出現：從下面一點點的位置淡入
struct PanelAppear: ViewModifier {
    let amount: CGFloat

    func body(content: Content) -> some View {
        content.opacity(amount).offset(y: (1 - amount) * 10)
    }

    /// 第 index 個項目現在顯示多少（0...1）。越後面的越晚出現；收合時在前四成就全部消失。
    static func shown(_ index: Int, reveal: CGFloat, hide: CGFloat) -> CGFloat {
        let start = 0.38 + 0.05 * CGFloat(index)
        return smoothstep(start, start + 0.3, reveal) * (1 - smoothstep(0, 0.4, hide))
    }
}
