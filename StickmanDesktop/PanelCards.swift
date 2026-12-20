import SwiftUI

/// 「筆記」面板上的文字，一個元素是一段。這是草稿，之後直接改這裡的文字就好。
enum NotebookStory {
    static let lines: [String] = [
        "小時候恰逢個人電腦日漸發達的時代，常在遊戲天堂等 Flash 遊戲平台玩小品遊戲。",
        "其中包括了不少以火柴人為主角的遊戲，這些解謎、動作遊戲都陪伴了我的童年。",
        "除此之外，YouTube 也剛起飛，有一個動畫師 Alan Becker 繪製了火柴人，這些火柴人卻與動畫師開啟對戰。",
        "動畫的絲滑以當時的技術而言，令我非常驚豔。",
        "這個 App 把那個火柴人放到手機桌面上，你可以畫東西給它玩，或是跟它打一場桌面保衛戰。",
        "它會一直在這裡等你，想到了就打開來看看它。",
    ]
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
            PanelFooter(text: "點一下關閉", amount: shown(NotebookStory.lines.count + 1))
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

/// 第一次打開時歡迎畫面上的文字
enum WelcomeText {
    static let title = "歡迎來到火柴人桌面"
    static let subtitle = "這裡是遊樂場，畫東西給火柴人玩"
    /// 每一列的圖示（SF Symbol 名稱，nil 是 icon 名稱前的藍點）和說明
    static let rows: [(symbol: String?, text: String)] = [
        ("scribble", "畫的線會留在桌面上，火柴人會爬上去走走"),
        ("circle", "畫個圓會變成球，畫個方框會變成箱子，可以拖著走或丟出去"),
        ("hand.tap", "長按畫好的東西就能刪掉"),
        (nil, "名稱前有藍點的 icon，點了火柴人會去幫你打開"),
    ]
    static let callout = "點「遊樂場」可以換到對抗模式"
    static let footer = "點一下開始"
}

/// 第一次打開時的歡迎畫面：一張卡片說明遊樂場的玩法，下面有指向模式切換按鈕的提示。
/// 碰一下關閉，由 DeskWorld 判斷。
struct WelcomeView: View {
    let layout: DeskLayout
    let world: DeskWorld

    var body: some View {
        if let welcome = world.welcome {
            let reveal = CGFloat(min(1, max(0, world.now.timeIntervalSince(welcome.start) / DeskWorld.Welcome.openTime)))
            let hide = CGFloat(welcome.closing.map {
                min(1, max(0, world.now.timeIntervalSince($0) / DeskWorld.Welcome.closeTime))
            } ?? 0)
            // 卡片本身在前一半時間淡入，關閉時淡出
            let cardShown = smoothstep(0, 0.45, reveal) * (1 - smoothstep(0, 1, hide))
            let card = layout.welcomeFrame
            let callout = layout.welcomeCalloutFrame
            let pill = layout.pageDotsFrame
            // 模式切換按鈕外面一圈一直往外擴散，提示可以按
            let pulse = CGFloat(world.now.timeIntervalSince(welcome.start).truncatingRemainder(dividingBy: 1.6) / 1.6)

            ZStack(alignment: .topLeading) {
                Color.ink.opacity(0.28 * cardShown)
                    .frame(width: layout.size.width, height: layout.size.height)

                content(reveal: reveal, hide: hide)
                    .frame(width: card.width, height: card.height, alignment: .topLeading)
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.ink.opacity(0.12), lineWidth: 1) }
                    .shadow(color: Color.ink.opacity(0.2 * cardShown), radius: 22, y: 10)
                    .scaleEffect(0.94 + 0.06 * cardShown)
                    .opacity(cardShown)
                    .position(x: card.midX, y: card.midY)

                // 模式切換按鈕畫在變暗的那一層上面，才看得清楚
                PageDotsView(layout: layout, mode: world.mode)
                    .opacity(cardShown)
                Capsule()
                    .stroke(Color.newDot.opacity((1 - pulse) * 0.9 * cardShown), lineWidth: 2)
                    .frame(width: pill.width + 6 + 18 * pulse, height: pill.height + 6 + 18 * pulse)
                    .position(x: pill.midX, y: pill.midY)

                VStack(spacing: 0) {
                    Text(WelcomeText.callout)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.ink.opacity(0.85))
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(Color.paper, in: Capsule())
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.paper)
                        .offset(y: -3)
                }
                .frame(width: callout.width, height: callout.height)
                .modifier(PanelAppear(amount: shown(WelcomeText.rows.count + 2, reveal: reveal, hide: hide)))
                .position(x: callout.midX, y: callout.midY)
            }
            .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        }
    }

    private func content(reveal: CGFloat, hide: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(WelcomeText.title)
                    .font(.system(size: 20, weight: .bold))
                Text(WelcomeText.subtitle)
                    .font(.system(size: 13, weight: .medium))
                    .opacity(0.6)
            }
            .modifier(PanelAppear(amount: shown(0, reveal: reveal, hide: hide)))
            .padding(.bottom, 18)

            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(WelcomeText.rows.enumerated()), id: \.offset) { index, row in
                    HStack(alignment: .top, spacing: 12) {
                        Group {
                            if let symbol = row.symbol {
                                Image(systemName: symbol)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Color.ink.opacity(0.75))
                            } else {
                                Circle().fill(Color.newDot).frame(width: 8, height: 8)
                            }
                        }
                        .frame(width: 24, height: 22)
                        Text(row.text)
                            .font(.system(size: 15, weight: .medium))
                            .lineSpacing(3)
                            .opacity(0.85)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .modifier(PanelAppear(amount: shown(index + 1, reveal: reveal, hide: hide)))
                }
            }
            Spacer(minLength: 0)
            PanelFooter(text: WelcomeText.footer, amount: shown(WelcomeText.rows.count + 1, reveal: reveal, hide: hide))
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 14)
    }

    private func shown(_ index: Int, reveal: CGFloat, hide: CGFloat) -> CGFloat {
        PanelAppear.shown(index, reveal: reveal, hide: hide)
    }
}
