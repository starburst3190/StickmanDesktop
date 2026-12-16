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

            BatteryView(level: isPlaying ? game.ink : 1)
                .position(x: layout.size.width * 0.83, y: layout.statusBarMidY)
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

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(game.icons) { state in
                let frame = layout.iconFrame(slot: state.slot)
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
                        .overlay(alignment: .topTrailing) {
                            // 最佳紀錄（秒）顯示成最後一個 icon 上的紅色數字
                            if state.slot == AppIcon.grid.count - 1, game.bestScore > 0 {
                                BadgeView(text: "\(game.bestScore)")
                                    .offset(x: 8, y: -8)
                            }
                        }
                        .position(x: frame.midX + state.shake, y: frame.midY)
                    Text(state.icon.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.ink.opacity(0.85))
                        .position(x: frame.midX, y: frame.maxY + 11)
                }
            }
        }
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

/// 模式切換按鈕：兩個點加上目前模式的名稱。點擊由 DeskWorld 依位置判斷。
struct PageDotsView: View {
    let layout: DeskLayout
    let mode: DeskWorld.Mode

    var body: some View {
        let frame = layout.pageDotsFrame
        HStack(spacing: 7) {
            Circle().fill(Color.ink.opacity(mode == .sandbox ? 0.85 : 0.25)).frame(width: 7, height: 7)
            Circle().fill(Color.ink.opacity(mode == .challenge ? 0.85 : 0.25)).frame(width: 7, height: 7)
            Text(mode == .sandbox ? "沙盒" : "對抗")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.ink.opacity(0.7))
        }
        .frame(width: frame.width, height: frame.height)
        .background(Color.white.opacity(0.6), in: Capsule())
        .overlay { Capsule().stroke(Color.ink.opacity(0.1), lineWidth: 1) }
        .position(x: frame.midX, y: frame.midY)
    }
}

/// 每種武器第一次出現時顯示的說明
struct HintView: View {
    let layout: DeskLayout
    let game: ChallengeGame

    var body: some View {
        if let hint = game.hint {
            Text(hint)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.warning)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.paper.opacity(0.9), in: Capsule())
                .position(x: layout.size.width / 2, y: layout.pageDotsFrame.minY - 26)
        }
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
        }
    }
}

struct DockView: View {
    let layout: DeskLayout
    let icons: [AppIcon]

    var body: some View {
        let dock = layout.dockFrame
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color.white.opacity(0.6))
                .overlay {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .stroke(Color.ink.opacity(0.1), lineWidth: 1)
                }
                .frame(width: dock.width, height: dock.height)
                .position(x: dock.midX, y: dock.midY)

            ForEach(Array(icons.enumerated()), id: \.element.id) { index, icon in
                let frame = layout.dockIconFrame(index)
                IconView(icon: icon, size: frame.width)
                    .position(x: frame.midX, y: frame.midY)
            }
        }
    }
}
