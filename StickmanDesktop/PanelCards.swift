import SwiftUI

/// 「筆記」面板上的文字，一個元素是一段。這是草稿，之後直接改這裡的文字就好。
enum NotebookStory {
    static let lines: [String] = [
        "小時候恰逢個人電腦日漸發達的時代，常在遊戲天堂等 Flash 遊戲平台玩小品遊戲。",
        "其中包括了不少以火柴人為主角的遊戲，這些解謎、動作遊戲都陪伴了我的童年。",
        "除此之外，YouTube 也剛起飛，有一個動畫師 Alan Becker 繪製了火柴人，這些火柴人卻與動畫師開啟對戰。",
        "動畫的絲滑以當時的技術而言，令我非常驚豔。",
        "這個 App 在手機桌面上放了一個你親手畫出來的火柴人，你可以畫東西給它玩，或是跟它打一場桌面保衛戰。",
        "它會一直在這裡等你，想到了就打開來看看它。",
    ]
}

/// 「影片」面板的內容：啟發這個 App 的動畫
enum VideoLink {
    static let url = URL(string: "https://www.youtube.com/watch?v=npTC6b5-yvM")!
    static let title = "Animator vs. Animation"
    static let author = "Alan Becker"
    static let line = "筆記裡提到的那部動畫：動畫師畫了一個火柴人，火柴人反過來跟他打起來。"
    static let button = "在 YouTube 看"
}

/// 面板最上面一列：左邊留 40 點給從格線移過來的 icon，右邊是標題（和小字說明）
struct PanelHeader: View {
    let title: String
    var subtitle: String? = nil
    let amount: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .opacity(0.55)
                }
            }
            .modifier(PanelAppear(amount: amount))
            Spacer(minLength: 0)
        }
    }
}

/// 面板最下面的一行小字
struct PanelFooter: View {
    let text: String
    let amount: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .opacity(0.45)
            .frame(maxWidth: .infinity)
            .modifier(PanelAppear(amount: amount))
    }
}

/// 「時鐘」面板：上次離開的時間和離開了多久，以及「假裝離開了多久」的四個按鈕。
/// 按鈕畫在 DeskLayout.awayChoiceFrame 的位置，點擊由 DeskWorld 依同一個位置判斷。
struct AwayCardView: View {
    let title: String
    let layout: DeskLayout
    let world: DeskWorld
    var reveal: CGFloat = 1
    var hide: CGFloat = 0

    var body: some View {
        let panel = layout.panelFrame
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                PanelHeader(title: title, subtitle: "你不在的時候", amount: shown(0))
                    .padding(.bottom, 12)
                PanelRow(label: "上次離開", value: lastLeftText, amount: shown(1))
                PanelRow(label: "離開了", value: awayText, note: pretendNote, isLast: true, amount: shown(2))
                Spacer(minLength: 0)
                PanelFooter(text: "點其他地方關閉", amount: shown(5))
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            let first = layout.awayChoiceFrame(0)
            Text("假裝離開了多久")
                .font(.system(size: 13, weight: .semibold))
                .opacity(0.7)
                .modifier(PanelAppear(amount: shown(3)))
                .position(x: panel.width / 2, y: first.minY - panel.minY - 16)

            ForEach(Array(PretendAway.allCases.enumerated()), id: \.offset) { index, choice in
                let frame = layout.awayChoiceFrame(index)
                let isChosen = world.pretendAway == choice
                Text(choice.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isChosen ? Color.paper : Color.ink.opacity(0.75))
                    .frame(width: frame.width, height: frame.height)
                    .background(isChosen ? Color.ink.opacity(0.85) : Color.white.opacity(0.7),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.ink.opacity(0.12), lineWidth: 1)
                    }
                    .modifier(PanelAppear(amount: shown(4)))
                    .position(x: frame.midX - panel.minX, y: frame.midY - panel.minY)
            }
        }
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
        .foregroundStyle(Color.ink)
    }

    private var lastLeftText: String {
        guard let left = world.lastLeft else { return "這是第一次打開" }
        return AwayText.moment(left, now: world.now)
    }

    private var awayText: String {
        guard let away = world.lastAway else { return "—" }
        return AwayText.duration(away)
    }

    /// 選了假裝的時間時，在「離開了」下面說明現在用的是哪一個
    private var pretendNote: String? {
        world.pretendAway == .real ? nil : "現在假裝離開了 \(world.pretendAway.title)"
    }

    private func shown(_ index: Int) -> CGFloat {
        PanelAppear.shown(index, reveal: reveal, hide: hide)
    }
}

/// 「筆記」面板：這個 App 的由來，一段一段出現
struct StoryCardView: View {
    let title: String
    var reveal: CGFloat = 1
    var hide: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(title: title, amount: shown(0))
                // 右上角的「重看開場」：大小、位置和 DeskLayout.storyReplayFrame 一樣，點擊由 DeskWorld 依那個位置判斷
                .overlay(alignment: .trailing) {
                    Text("重看開場")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 92, height: 30)
                        .background(Color.ink.opacity(0.07), in: Capsule())
                        .modifier(PanelAppear(amount: shown(0)))
                        .padding(.trailing, -2)
                }
                .padding(.bottom, 16)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(NotebookStory.lines.enumerated()), id: \.offset) { index, line in
                    Text(line)
                        .font(.system(size: 15, weight: .medium))
                        .lineSpacing(4)
                        .opacity(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                        .modifier(PanelAppear(amount: shown(index + 1)))
                }
            }
            Spacer(minLength: 0)
            PanelFooter(text: "點其他地方關閉", amount: shown(NotebookStory.lines.count + 1))
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 14)
    }

    private func shown(_ index: Int) -> CGFloat {
        PanelAppear.shown(index, reveal: reveal, hide: hide)
    }
}

/// 「影片」面板：影片名稱、作者、一句說明，和連到 YouTube 的按鈕。
/// 按鈕畫在 DeskLayout.videoWatchFrame 的位置，點擊由 DeskWorld 依同一個位置判斷。
struct VideoCardView: View {
    let title: String
    let layout: DeskLayout
    var reveal: CGFloat = 1
    var hide: CGFloat = 0

    var body: some View {
        let panel = layout.panelFrame(for: .video)
        let button = layout.videoWatchFrame
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                PanelHeader(title: title, amount: shown(0))
                    .padding(.bottom, 16)
                // 播放畫面：深色的框和播放鍵，用程式畫，不用影片的截圖
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.ink.opacity(0.88))
                    Circle()
                        .fill(Color.paper)
                        .frame(width: 44, height: 44)
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.ink)
                        .offset(x: 2)
                }
                .frame(height: 96)
                .modifier(PanelAppear(amount: shown(1)))
                .padding(.bottom, 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(VideoLink.title)
                        .font(.system(size: 16, weight: .bold))
                    Text(VideoLink.author)
                        .font(.system(size: 12, weight: .medium))
                        .opacity(0.55)
                }
                .modifier(PanelAppear(amount: shown(2)))
                .padding(.bottom, 10)
                Text(VideoLink.line)
                    .font(.system(size: 14, weight: .medium))
                    .lineSpacing(3)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(PanelAppear(amount: shown(3)))
                Spacer(minLength: 0)
                PanelFooter(text: "點其他地方關閉", amount: shown(5))
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            // 會離開 App，所以加上往外的箭頭
            HStack(spacing: 6) {
                Text(VideoLink.button)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .bold))
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.paper)
            .frame(width: button.width, height: button.height)
            .background(Color.ink.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .modifier(PanelAppear(amount: shown(4)))
            .position(x: button.midX - panel.minX, y: button.midY - panel.minY)
        }
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
        .foregroundStyle(Color.ink)
    }

    private func shown(_ index: Int) -> CGFloat {
        PanelAppear.shown(index, reveal: reveal, hide: hide)
    }
}

/// 「設定」面板：音效的開關和音量。
/// 兩列畫在 DeskLayout.settingsSoundFrame、settingsVolumeFrame 的位置，觸控由 DeskWorld 依同樣的位置判斷。
struct SettingsCardView: View {
    let title: String
    let layout: DeskLayout
    let isSoundOn: Bool
    /// 音量滑桿的位置，0 到 1
    let volume: Double
    var reveal: CGFloat = 1
    var hide: CGFloat = 0

    var body: some View {
        let panel = layout.panelFrame(for: .settings)
        let row = layout.settingsSoundFrame
        let volumeRow = layout.settingsVolumeFrame
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                PanelHeader(title: title, subtitle: "這個 App 的聲音", amount: shown(0))
                Spacer(minLength: 0)
                PanelFooter(text: "點其他地方關閉", amount: shown(4))
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            HStack {
                Text("音效")
                    .font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 8)
                SwitchShape(isOn: isSoundOn)
            }
            .padding(.horizontal, 14)
            .frame(width: row.width, height: row.height)
            .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.ink.opacity(0.12), lineWidth: 1)
            }
            .modifier(PanelAppear(amount: shown(1)))
            .position(x: row.midX - panel.minX, y: row.midY - panel.minY)

            HStack {
                Text("音量")
                    .font(.system(size: 15, weight: .semibold))
                    // 音效關著時也能調，只是顏色變淡、放手時不出聲
                    .opacity(isSoundOn ? 1 : 0.4)
                Spacer(minLength: 8)
                SliderShape(value: volume, travel: layout.settingsVolumeTrack.width, isDimmed: !isSoundOn)
            }
            .padding(.horizontal, 14)
            .frame(width: volumeRow.width, height: volumeRow.height)
            .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.ink.opacity(0.12), lineWidth: 1)
            }
            .modifier(PanelAppear(amount: shown(2)))
            .position(x: volumeRow.midX - panel.minX, y: volumeRow.midY - panel.minY)

            Text("手機切到靜音時不會出聲")
                .font(.system(size: 12, weight: .medium))
                .opacity(0.55)
                .modifier(PanelAppear(amount: shown(3)))
                .position(x: panel.width / 2, y: volumeRow.maxY - panel.minY + 18)
        }
        .frame(width: panel.width, height: panel.height, alignment: .topLeading)
        .foregroundStyle(Color.ink)
    }

    private func shown(_ index: Int) -> CGFloat {
        PanelAppear.shown(index, reveal: reveal, hide: hide)
    }
}

/// 滑桿的樣子：圓鈕左邊的軌道是墨水色，右邊是灰色。只負責畫，不處理觸控。
struct SliderShape: View {
    /// 圓鈕的位置，0（最左）到 1（最右）
    let value: Double
    /// 圓鈕中心從最左到最右的距離，和 DeskLayout.settingsVolumeTrack 的寬度一樣
    let travel: CGFloat
    /// 顏色變淡。圓鈕本身不透明，軌道才不會從圓鈕後面透出來。
    var isDimmed = false

    var body: some View {
        let fade: Double = isDimmed ? 0.4 : 1
        let radius = DeskLayout.volumeKnobRadius
        let x = travel * CGFloat(min(max(value, 0), 1))
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.gray.opacity(0.4 * fade))
                .frame(height: 6)
            Capsule()
                .fill(Color.ink.opacity(0.85 * fade))
                .frame(width: radius + x, height: 6)
            Circle()
                .fill(Color.white)
                .overlay { Circle().stroke(Color.ink.opacity(0.55 * fade), lineWidth: 1.5) }
                .frame(width: radius * 2, height: radius * 2)
                .offset(x: x)
        }
        .frame(width: travel + radius * 2, height: radius * 2)
    }
}

/// 開關的樣子：開是墨水色、圓鈕在右邊，關是灰色、圓鈕在左邊。只負責畫，不處理點擊。
struct SwitchShape: View {
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? Color.ink.opacity(0.85) : Color.gray.opacity(0.4))
            .frame(width: 50, height: 30)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(Color.white)
                    .frame(width: 24, height: 24)
                    .padding(3)
            }
            .animation(.easeOut(duration: 0.15), value: isOn)
    }
}

/// 面板裡的一列：左邊名稱，右邊數值，下面可以有一行小字，列和列之間有分隔線
struct PanelRow: View {
    let label: String
    let value: String
    var note: String? = nil
    var isLast = false
    let amount: CGFloat

    var body: some View {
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
        .modifier(PanelAppear(amount: amount))
    }
}

