import SwiftUI
import os

/// 辨識不出來的筆畫，在原地淡出
struct FadingStroke: Identifiable {
    static let duration: TimeInterval = 0.7
    let id = UUID()
    let points: [CGPoint]
    let start: Date
}

/// 炸彈爆炸的圓圈，在原地擴大後消失
struct Blast: Identifiable {
    static let duration: TimeInterval = 0.4
    let id = UUID()
    let center: CGPoint
    let start: Date
}

/// 桌面上會動的東西：火柴人、畫出來的物件、正在畫的筆畫。
/// 手勢把手指位置送進來，每一格呼叫一次 update。
///
/// 火柴人的行為：
/// - 手指按著時停下來看手指（正在揮、踢、跳的動作會先做完）。
/// - 有還沒玩過的物件時，走過去使用最新的那一個：踢球、推箱子、爬到線上。
/// - 其他時候在 dock 上隨機走動，偶爾回去玩已經玩過的東西。
///
/// 沙盒裡畫的東西都留著，關掉 App 再打開也還在，直到玩家按「清空」。
/// 封口的圓和方框變成球和箱子，其他筆畫留在畫的位置。
///
/// 手指落在球、箱子或武器上是抓起來：物件跟著手指移動，放開時照當時的速度丟出去。
/// 物件移動得夠快時碰到火柴人，會把它打退。
///
/// 對抗模式下火柴人改由 ChallengeGame 控制，畫出來的筆畫變成擋板。
///
/// 時間暫停（只在對抗模式）：物件、子彈、火柴人和計時都停住，玩家有幾秒可以畫好幾筆。
/// 結束時其中兩筆配得成進階武器就變成一個物件，其他筆畫照平常的規則各自變成東西。
@Observable
final class DeskWorld {
    enum Mode { case sandbox, challenge }

    let stickman = StickmanModel()
    let game: ChallengeGame

    /// - Parameters:
    ///   - tips: 哪些說明已經出現過的紀錄。測試時換成只留在記憶體的版本。
    ///   - sandbox: 沙盒的存檔。
    ///   - soundSettings: 音效的開關。
    ///   - firstDrawing: 開場時玩家描的火柴人。
    init(tips: TipStore = TipStore(), sandbox: SandboxStore = SandboxStore(), stats: StatsStore = StatsStore(),
         soundSettings: SoundSettings = SoundSettings(), firstDrawing: FirstDrawingStore = FirstDrawingStore()) {
        game = ChallengeGame(tips: tips)
        sandboxStore = sandbox
        self.stats = stats
        self.soundSettings = soundSettings
        self.firstDrawing = firstDrawing
        isSoundOn = soundSettings.isOn
        soundVolume = soundSettings.volume
    }

    private let sandboxStore: SandboxStore
    /// 場數、筆畫數這些紀錄，顯示在「收藏」展開的面板裡
    let stats: StatsStore
    /// 開場時玩家描的火柴人，顯示在「收藏」展開的面板裡
    let firstDrawing: FirstDrawingStore

    // MARK: 音效

    private let soundSettings: SoundSettings
    /// 音效開著。內容和 soundSettings 一樣，放在這裡設定面板的開關才會跟著更新。
    private(set) var isSoundOn = true
    /// 音量滑桿的位置，0 到 1。內容和 soundSettings 一樣，放在這裡滑桿才會跟著更新。
    private(set) var soundVolume: Double = 1
    /// 有音效要播時呼叫，第二個值是音量的倍率（0 到 1）。播放由 iOS 的畫面負責，這裡只說發生了什麼。
    @ObservationIgnored var onSound: ((Sound, Double) -> Void)?

    private func emit(_ sound: Sound) {
        guard soundSettings.isOn else { return }
        onSound?(sound, soundSettings.gain)
    }

    /// 手指在音量滑桿上：圓鈕跟到手指的橫向位置，超出兩端就停在兩端
    private func dragVolume(to point: CGPoint, layout: DeskLayout) {
        let track = layout.settingsVolumeTrack
        soundSettings.setVolume(Double((point.x - track.minX) / track.width))
        soundVolume = soundSettings.volume
    }

    /// 切換音效。打開時播一聲讓玩家確認。
    private func toggleSound() {
        soundSettings.toggle()
        isSoundOn = soundSettings.isOn
        emit(.select)
    }

    /// 點 icon 之後展開的面板
    struct IconPanel {
        let slot: Int
        var opened: Date
        /// 開始關閉的時間。還開著是 nil。
        var closing: Date?

        static let openTime: TimeInterval = 0.4
        static let closeTime: TimeInterval = 0.4

        /// 這個面板顯示什麼
        var feature: IconFeature { DeskWorld.iconFeatures[slot] ?? .stats }
    }

    /// 有作用的 icon 點開之後顯示的內容
    enum IconFeature {
        /// 「收藏」：累計的紀錄
        case stats
        /// 「時鐘」：上次離開多久，以及假裝離開了多久
        case away
        /// 「筆記」：這個 App 的由來
        case story
        /// 「影片」：啟發這個 App 的動畫，按鈕連到 YouTube
        case video
        /// 「設定」：音效的開關
        case settings
    }

    /// 在沙盒裡點了會讓火柴人去按的 icon（格線上的位置）和按到之後打開的面板。其他 icon 點了只會晃一下。
    static let iconFeatures: [Int: IconFeature] = [
        0: .story,
        5: .away,
        8: .settings,
        9: .video,
        AppIcon.grid.count - 1: .stats,
    ]
    /// 「收藏」那一格
    static let pressableSlot = AppIcon.grid.count - 1

    private(set) var panel: IconPanel?
    /// 要用系統打開的網址（影片面板的「在 YouTube 看」）。畫面打開之後呼叫 linkOpened() 清掉。
    private(set) var linkToOpen: URL?
    func linkOpened() { linkToOpen = nil }
    /// 玩家點了這一格的 icon，火柴人還沒按到
    @ObservationIgnored private var pendingPress: Int?
    /// 過了這個時間還沒按到（例如一直被打下來），面板直接打開
    @ObservationIgnored private var pressDeadline: Date = .distantFuture
    /// 這一場已經記進場數了
    @ObservationIgnored private var gameCounted = false

    // MARK: 離開多久

    /// 上一次離開 App 的時間，回到 App 時從紀錄讀出來。之後每隔幾秒寫入的時間不影響它。
    /// 這次打開之前沒有紀錄（第一次打開）是 nil。
    private(set) var lastLeft: Date?
    /// 上一次離開了多久（秒）
    private(set) var lastAway: TimeInterval?
    /// 時鐘面板上選的「假裝離開了多久」。只在這次打開時有效，不存起來。
    private(set) var pretendAway: PretendAway = .real
    /// 火柴人在桌布上畫的記號數
    private(set) var tallyCount = 0
    /// 這次打開時真正離開的時間（不到 5 分鐘的那幾次不算）。選「實際」時照它重新反應一次。
    @ObservationIgnored private var realAway: TimeInterval = 0
    /// 真正離開的時間得到的記號數。假裝的時間不改它。
    @ObservationIgnored private var realTally = 0
    /// App 剛打開或剛回到前景，下一次 update 要先算離開了多久，之後才能寫入現在的時間
    @ObservationIgnored private var awayCheckPending = true
    /// App 在前景。不在前景時不寫入時間，也不算離開多久。
    @ObservationIgnored private var isActive = true
    /// 上一次寫入「最近還開著」的時間
    @ObservationIgnored private var lastSeenWrite: Date = .distantPast
    /// 開著的時候每隔這麼久寫一次現在的時間，App 被直接關掉時也有接近的紀錄
    private let lastSeenInterval: TimeInterval = 5
    /// 坐著被發現之後，過這麼久才注意到玩家、站起來
    private let noticeDelay: TimeInterval = 1.0
    /// 站起來或醒來之後揮手多久
    private let greetDuration: TimeInterval = 1.5
    /// 對抗打完回到遊樂場之後揮手（或歡呼）多久
    static let makeUpDuration = TimeInterval(StickmanAction.cheerDuration)
    /// 睡著之後沒被碰到，過這麼久自己醒來
    private let sleepTimeout: TimeInterval = 4
    /// 在線上揮完手之後，照平常停在線上的流程再停多久才下來（平常停 2.8 秒，前 1.4 秒是歡呼）
    private let restAfterGreet: TimeInterval = 1.4

    // MARK: 點了沒作用的 icon

    /// 沒作用的 icon 被點時晃動的幅度（點）。比火柴人按到時（4）大一點。
    private let refuseShake: CGFloat = 6
    /// dock 上四個 icon 左右晃動的位移。格線上的 icon 由 ChallengeGame 管。
    private(set) var dockShakes: [CGFloat] = Array(repeating: 0, count: AppIcon.dock.count)
    @ObservationIgnored private var dockShakeAmounts: [CGFloat] = Array(repeating: 0, count: AppIcon.dock.count)
    @ObservationIgnored private var dockShakeClock: CGFloat = 0
    /// 火柴人開始搖頭的時間，以及在看哪裡
    @ObservationIgnored private var headShakeStart: Date = .distantPast
    @ObservationIgnored private var headShakeTarget: CGPoint = .zero
    /// 離 icon 下方這麼近就起跳，不用走到正下方
    private let pressRunUp: CGFloat = 50
    /// 點了 icon 之後最多等多久（再加上路程的時間）
    private let pressPatience: TimeInterval = 6
    /// 已經在線上時，離碰得到 icon 的位置這麼近的地方都可以當起跳點
    private let pressHopFromLine: CGFloat = 110

    /// 火柴人從哪個方向碰 icon
    enum PressKind {
        /// 從下面跳起來用頭頂
        case below
        /// 從旁邊用腳踢
        case side
        /// 從上面跳下去踩
        case above
    }
    /// 跳到最高點時腳離 icon 下緣多遠：差不多是身高，頭頂剛好碰到
    private let pressBodyHeight: CGFloat = 62

    private(set) var mode: Mode = .sandbox
    /// 玩家的東西打中火柴人的次數
    private(set) var hitCount = 0
    private(set) var shots: [Shot] = []
    private(set) var items: [DeskItem] = []
    /// 正在畫、還沒放開的筆畫
    private(set) var liveStroke: [CGPoint] = []
    private(set) var fadingStrokes: [FadingStroke] = []
    private(set) var fingerPoint: CGPoint = .zero
    /// 手指圓圈的不透明度。只有按著不動（沒有在畫線）時顯示。
    private(set) var ringOpacity: CGFloat = 0
    /// 最近一次 update 的時間，畫面用它計算淡出進度
    private(set) var now: Date = .now
    private(set) var blasts: [Blast] = []
    /// 正在顯示的通知
    private(set) var banner: Banner?
    private(set) var ripples: [Ripple] = []
    /// 墨水用盡的次數。每次增加，狀態列的電池就抖一下。
    private(set) var inkOutCount = 0

    /// 時間暫停還剩幾秒（無條件進位）；nil 表示沒有在暫停
    private(set) var pauseSecondsLeft: Int?
    /// 暫停時已經畫好的筆畫
    private(set) var pauseStrokes: [[CGPoint]] = []
    /// 暫停時還能畫多少，0...1。和平常的墨水分開算。
    private(set) var pauseInk: CGFloat = 1
    /// 目前畫好的筆畫會變成哪一種進階武器
    private(set) var pausePreview: DeskItem.Special?

    var isPaused: Bool { pauseSecondsLeft != nil }

    /// 沙盒裡最多留幾樣東西。滿了就不能再畫，要先清空。
    private let maxDrawings = 60
    /// 一顆球最多踢幾次
    private let maxKicks = 4
    /// 在線上走和爬的速度（點/秒）
    private let lineWalkSpeed: CGFloat = 44
    private let lineClimbSpeed: CGFloat = 28
    /// 走到下一個地方之前，改成回去玩舊東西的機率
    private let revisitChance = 0.35

    private enum Activity {
        case wander
        case approach(item: UUID)
        case kick(item: UUID, start: Date, didHit: Bool)
        case push(item: UUID, start: Date)
        case hopOn(item: UUID, start: Date, fromX: CGFloat)
        case onTop(item: UUID, start: Date)
        case hopOff(start: Date, fromX: CGFloat, toX: CGFloat, height: CGFloat)
        /// 被玩家的東西打中，縮一下再站起來
        case flinch(start: Date)
        /// 走到路線和地面相接的地方
        case toLine(item: UUID)
        /// 從地面跳到線上
        case mountLine(start: Date, fromX: CGFloat)
        /// 沿著線走路線的第 leg 段。distance 是沿著那條線的位置。
        case onLine(leg: Int, distance: CGFloat)
        /// 路線的第 leg 段是跳：從一條線跳到另一條線
        case lineJump(leg: Int, start: Date, from: CGPoint)
        /// 到了目的地，停一下。hanging 表示停在陡的地方，抓著線。
        case restOnLine(start: Date, hanging: Bool, phase: CGFloat)
        /// 腳下的東西不見了或被打中，掉回地面
        case drop(start: Date, height: CGFloat)
        /// 走到玩家點的 icon 下方
        case toIcon(slot: Int)
        /// 過去碰 icon。from 是起跳的位置（x 和離地高度）。
        case pressIcon(slot: Int, start: Date, from: CGPoint)
        /// 碰完落回地面
        case leaveIcon(start: Date, height: CGFloat, fromX: CGFloat, toX: CGFloat)
        /// 碰完回到線上原本站的地方。from 是碰到 icon 時的位置。
        case backToLine(start: Date, from: CGPoint, kind: PressKind)
        /// App 打開時被發現坐著。node 是坐在線上的哪個節點，坐在 dock 上是 nil。
        case sit(start: Date, node: Int?)
        /// 注意到玩家，揮手。fromSitting 表示是從坐著站起來的。
        case greet(start: Date, node: Int?, fromSitting: Bool)
        /// 在 dock 上睡覺
        case sleep(start: Date)
        /// 醒來、起身、伸懶腰
        case wake(start: Date)
        /// 對抗打完回到遊樂場：看著玩家揮手，破紀錄的話是歡呼
        case makeUp(start: Date, cheering: Bool)
    }

    /// 玩家的槍射出的子彈
    struct Shot {
        var position: CGPoint
        var velocity: CGVector
        var age: CGFloat = 0
        /// 機槍的子彈：打中暈眩中的火柴人會延長暈眩
        var suppresses = false
    }

    /// 這次按下去是在做什麼
    private enum Touch {
        case none
        case drawing
        case grabbing(UUID)
        /// 抓著的東西消失了。這次按壓到放開為止不再有作用。
        case spent
        /// 開場中：這次按壓交給開場處理
        case welcome
        /// 按在設定面板的音量滑桿上，到放開為止都是調音量
        case volume
    }

    /// 玩家抓著的東西要移動多快（點/秒）才算打中火柴人
    private let swingHitSpeed: CGFloat = 220
    /// 丟出去或落下的東西要多快才算打中
    private let thrownHitSpeed: CGFloat = 110
    /// 玩家子彈的速度（點/秒）
    private let shotSpeed: CGFloat = 620
    /// 槍每秒最多轉多少弧度去瞄準
    private let aimRate: CGFloat = 7
    /// 手指離筆跡多近算抓到
    private let grabRadius: CGFloat = 24
    /// 一次時間暫停總共可以畫多長（點）
    private let pauseInkCapacity: CGFloat = 500
    /// 炸彈放手時要多快才算丟出去
    private let armSpeed: CGFloat = 150

    private var activity: Activity = .wander
    private var fingerDown = false
    private var liveStrokeLength: CGFloat = 0
    private var watchFingerUntil: Date = .distantPast
    private var wanderTarget: CGFloat?
    private var restUntil: Date = .distantPast
    private var lastUpdate: Date?
    private var isPlaced = false
    private var layout: DeskLayout?
    /// 墨水用完，這一筆不能再延長
    private var strokeCutOff = false
    private var touch: Touch = .none
    /// 在對抗模式時，沙盒裡的東西先放在這裡，回沙盒時放回去
    @ObservationIgnored private var sandboxStash: [DeskItem] = []
    /// 「清空」按了第一下，在這個時間之前再按一下才會清掉
    private var clearArmedUntil: Date = .distantPast

    /// 開場（第一次打開，或在筆記面板點「重看開場」）：描火柴人、火柴人介紹玩法。沒在開場時是 nil。
    private(set) var welcome: WelcomeFlow?
    /// 桌面上的東西顯示多少：平常全部都在，開場描完之後依序出現。
    /// 值有變的時候才寫入，畫面不用每一格重畫整個桌面。
    private(set) var reveal: DeskReveal = .shown
    /// 真的火柴人先不畫：開場還在描、或描好的火柴人還沒落到地面
    var hidesStickman: Bool { welcome?.hidesStickman(now: now) ?? false }

    /// 長按畫好的東西選取它，旁邊出現「刪除」按鈕
    struct Selection {
        let id: UUID
        /// 長按的位置，「刪除」按鈕放在它旁邊
        let point: CGPoint
        let start: Date
        /// 取消的時間。收合動畫播完才清掉。
        var closing: Date?
    }
    /// 按住不動多久算長按
    static let longPressDelay: TimeInterval = 0.3
    /// 選取時放大和取消時縮回去的時間
    static let selectionOpenTime: TimeInterval = 0.18
    static let selectionCloseTime: TimeInterval = 0.15
    /// 長按時手指可以晃多少點
    private let longPressSlop: CGFloat = 12
    /// 手指離筆畫多近才算按在它上面
    private let pressHitRadius: CGFloat = 16
    private(set) var selection: Selection?
    /// 長按成立的次數。畫面用它觸發震動。
    private(set) var selectionCount = 0
    /// 正在等長按成立的東西：按下的時間和位置
    @ObservationIgnored private var pressCandidate: (id: UUID, start: Date, point: CGPoint)?
    /// 這次按下時：觸控事件發生和 App 收到時的開機後秒數（量長按在手機上實際花多久，記在 log 裡）
    @ObservationIgnored private var touchDownTimes: (event: TimeInterval, received: TimeInterval)?
    /// 所有固定的線連成的路線圖。線有增減時重算。
    @ObservationIgnored private var lineMap: LineMap?
    /// 從地面走得到的線
    @ObservationIgnored private var reachableLines: Set<UUID> = []
    /// 球和箱子會碰到的線，和路線圖用同一組點。只在沙盒傳給物件。
    @ObservationIgnored private var itemSurfaces: [DeskItem.Surface] = []
    /// 火柴人正在走的路線
    @ObservationIgnored private var trip: LineTrip?

    /// 正在走的路線：去 item 那條線，或從那裡回地面
    /// 每個 icon 上緣（路線圖裡的平台）的 id
    private static let iconTopIDs = AppIcon.grid.indices.map { _ in UUID() }
    /// 跳上 icon 之後，到第幾秒才下來：前 1.4 秒歡呼，接著坐下、坐著，最後站起來
    static let iconSitUntil: TimeInterval = 7
    /// 在 icon 上坐好的時間（歡呼加坐下）
    static let iconSitDoneAt = Double(StickmanAction.cheerDuration + StickmanAction.sitDownDuration)
    /// 在 icon 上開始站起來的時間
    static let iconStandUpAt = iconSitUntil - Double(StickmanAction.standUpDuration)
    private struct LineTrip {
        var item: UUID
        var route: LineMap.Trip
        var returning: Bool
        /// 走完之後從終點去碰這一格的 icon
        var press: Int?
        /// 這條路線是為了去碰 icon 排的（包含先走回地面的路線），走得比平常快
        var forPress = false
        /// 往下的路被刪掉、找不到別的路：走到終點之後直接跳下去
        var stranded = false
    }
    /// 在陡的線上，身體往線的旁邊偏多少（正值是右邊），才不會整個蓋在線上
    @ObservationIgnored private var lineSide: CGFloat = 0
    /// 還沒顯示的通知
    @ObservationIgnored private var bannerQueue: [String] = []
    /// 這一局已經用通知說過「墨水用盡」。之後只靠電池的漣漪提示。
    @ObservationIgnored private var saidInkOut = false
    @ObservationIgnored private var saidPauseInkOut = false
    @ObservationIgnored private var pauseRemaining: CGFloat = 0
    /// pauseStrokes 每一筆的種類
    @ObservationIgnored private var pauseKinds: [StrokeKind] = []
    /// 上一次時間暫停結束的時間
    @ObservationIgnored private var pauseEndedAt: Date = .distantPast
    /// 對抗正式開始幾秒後收合模式切換按鈕，避免玩到一半誤觸切回遊樂場
    static let modeButtonCollapseDelay: CGFloat = 5
    /// 點收合的按鈕後展開多久。展開時再點一次才切換。
    static let modeButtonPeekTime: TimeInterval = 3
    private var modeButtonPeekUntil: Date = .distantPast

    /// 模式切換按鈕現在是收合的
    var isModeButtonCollapsed: Bool {
        mode == .challenge && game.phase == .playing && !game.isTutorial
            && game.elapsed >= Self.modeButtonCollapseDelay && now >= modeButtonPeekUntil
    }

    /// 模式切換按鈕現在的範圍，收合時比較小
    func modeButtonFrame(_ layout: DeskLayout) -> CGRect {
        isModeButtonCollapsed ? layout.pageDotsCollapsedFrame : layout.pageDotsFrame
    }
    /// 抓著的物件最近 0.12 秒的位置，放手時用來算丟出去的速度
    private var heldTrail: [(time: Date, position: CGPoint)] = []
    /// 每個物件上一格的取樣點，用來算這一格掃過的範圍
    private var lastSamples: [UUID: [CGPoint]] = [:]
    /// 每個物件最近 0.07 秒的取樣點，用來算平均速度。
    /// 觸控事件和畫面更新不同步，只看單格位移會把速度算成兩倍或零。
    private var sampleTrail: [UUID: [(time: Date, points: [CGPoint])]] = [:]

    private let logger = Logger(subsystem: "StickmanDesktop", category: "drag")

    // MARK: 手指輸入

    /// eventTime 是觸控事件發生的時間（UITouch.timestamp，從開機算起），只用來記 log
    func fingerMoved(to point: CGPoint, eventTime: Date? = nil) {
        fingerPoint = point
        if !fingerDown, let eventTime {
            touchDownTimes = (eventTime.timeIntervalSinceReferenceDate, ProcessInfo.processInfo.systemUptime)
        }
        if fingerDown, let candidate = pressCandidate,
           hypot(point.x - candidate.point.x, point.y - candidate.point.y) > longPressSlop {
            // 手指移動了：是畫線或拖東西，不是長按
            pressCandidate = nil
        }
        if !fingerDown {
            // 剛按下：按在已經畫好的東西上是抓，其他地方是畫
            fingerDown = true
            liveStroke = []
            liveStrokeLength = 0
            if welcome != nil {
                // 開場中：按「跳過」直接收起來；其他地方是描火柴人或換下一句對話。
                // 不畫到桌面上、不抓東西、不按任何其他按鈕。
                touch = .welcome
                if let layout, layout.welcomeSkipFrame.insetBy(dx: -8, dy: -8).contains(point), welcome?.skip(now: now) == true {
                    game.tips.finishWelcome()
                    return
                }
                if welcome?.touchDown(at: point, now: now) == true { game.tips.finishWelcome() }
                return
            }
            // 睡著時碰一下就醒來，這一下照常有作用
            if case .sleep = activity { activity = .wake(start: now) }
            // 對抗打完的揮手：一碰就停，這一下照常有作用
            if case .makeUp = activity { finish(now: now) }
            if let panel {
                // 面板開著時，碰到面板上的按鈕是按下去，碰其他地方是關閉。都不畫也不抓。
                if panel.closing == nil, panel.feature == .settings, let layout, layout.settingsVolumeFrame.contains(point) {
                    // 音量滑桿：按下就跳到那個位置，接著可以拖。面板留著。
                    touch = .volume
                    dragVolume(to: point, layout: layout)
                    return
                }
                if panel.closing == nil, panel.feature == .away, let layout,
                   let choice = PretendAway.allCases.indices.first(where: { layout.awayChoiceFrame($0).contains(point) }) {
                    choosePretend(PretendAway.allCases[choice], layout: layout)
                } else if panel.closing == nil, panel.feature == .story, let layout, layout.storyReplayFrame.contains(point) {
                    closePanel()
                    startWelcome(layout: layout)
                } else if panel.closing == nil, panel.feature == .video, let layout, layout.videoWatchFrame.contains(point) {
                    closePanel()
                    linkToOpen = VideoLink.url
                } else if panel.closing == nil, panel.feature == .settings, let layout, layout.settingsSoundFrame.contains(point) {
                    // 切換之後面板留著，看得到開關變了
                    toggleSound()
                } else {
                    closePanel()
                }
                touch = .spent
                return
            }
            if let selection {
                // 選取中：碰到「刪除」是刪掉，碰其他地方是取消。都不畫也不抓。
                if selection.closing == nil, let layout, layout.deleteButtonFrame(near: selection.point).contains(point) {
                    deleteSelection()
                } else {
                    cancelSelection()
                }
                touch = .spent
                return
            }
            let onButton = layout.map { isOnButton(point, layout: $0) } ?? false
            if mode == .sandbox, !onButton, let id = pressTarget(at: point) {
                pressCandidate = (id, now, point)
            }
            let isOver = mode == .challenge && game.phase == .over
            // 時間暫停時只能畫，不能抓
            if !onButton, !isOver, !isPaused, let index = grabbableItem(at: point) {
                beginGrab(index, at: point)
                return
            }
            touch = .drawing
        }
        if case .welcome = touch {
            welcome?.touchMoved(to: point)
            return
        }
        if case .volume = touch {
            // 拖出這一列或面板外也繼續調。面板已經不在時這次按壓沒有作用。
            if let layout, let panel, panel.closing == nil, panel.feature == .settings {
                dragVolume(to: point, layout: layout)
            }
            return
        }
        guard case .drawing = touch else { return }

        if let last = liveStroke.last {
            let distance = hypot(point.x - last.x, point.y - last.y)
            guard distance >= 2, !strokeCutOff else { return }
            if isPaused {
                let cost = distance / pauseInkCapacity
                guard pauseInk >= cost else {
                    strokeCutOff = true
                    inkRanOut(at: point, duringPause: true)
                    return
                }
                pauseInk -= cost
            } else if mode == .challenge, !game.spendInk(forDistance: distance) {
                strokeCutOff = true
                // 結束畫面上 spendInk 也會回傳 false，那不是墨水用盡
                if game.phase == .playing { inkRanOut(at: point, duringPause: false) }
                return
            }
            liveStroke.append(point)
            liveStrokeLength += distance
        } else {
            liveStroke = [point]
            liveStrokeLength = 0
            strokeCutOff = false
        }
    }

    /// 手指放開：把剛畫的筆畫變成物件
    func fingerLifted() {
        guard fingerDown else { return }
        fingerDown = false
        pressCandidate = nil
        if case .grabbing(let id) = touch {
            touch = .none
            release(id, thrown: true)
            return
        }
        if case .spent = touch {
            touch = .none
            liveStroke = []
            liveStrokeLength = 0
            return
        }
        if case .volume = touch {
            touch = .none
            // 放手時才存，並且用新的音量播一聲讓玩家聽
            soundSettings.saveVolume()
            emit(.select)
            return
        }
        if case .welcome = touch {
            touch = .none
            let before = welcome?.traced.count ?? 0
            welcome?.touchUp(now: now)
            // 多了一段：這一筆算數。描完最後一段時眼睛張開。
            if let flow = welcome, flow.traced.count > before {
                emit(Sound.traces[before])
                if flow.currentPart == nil {
                    emit(.awake)
                    // 六筆都算數的這一刻就存，之後按跳過也留著。已經有一張的話不蓋掉。
                    firstDrawing.saveIfEmpty(FirstDrawing(strokes: flow.traced.map(\.drawn), date: now))
                }
            }
            return
        }
        touch = .none
        let points = liveStroke
        let length = liveStrokeLength
        liveStroke = []
        liveStrokeLength = 0

        guard length >= StrokeClassifier.minimumLength else {
            if let layout, let start = points.first, modeButtonFrame(layout).contains(start) {
                if isModeButtonCollapsed {
                    // 收合的按鈕：先展開，展開時再點才切換
                    modeButtonPeekUntil = now.addingTimeInterval(Self.modeButtonPeekTime)
                } else {
                    // 點了模式切換按鈕
                    modeButtonPeekUntil = .distantPast
                    setMode(mode == .sandbox ? .challenge : .sandbox, layout: layout)
                }
            } else if let layout, let start = points.first, mode == .challenge,
                      layout.pauseButtonFrame.contains(start) {
                // 時間暫停按鈕：暫停中是「完成」，教學關是「略過」
                if game.isTutorial {
                    items = []
                    shots = []
                    game.skipTutorial(groundY: layout.groundY)
                    // 「略過」和「暫停」在同一個位置：連點兩下不要把暫停用掉
                    pauseEndedAt = now
                } else if isPaused {
                    finishPause()
                } else if now.timeIntervalSince(pauseEndedAt) > 1 {
                    // 倒數剛結束時才按到「完成」，不要當成再按一次暫停
                    beginPause()
                }
            } else if isPaused {
                if let layout, let start = points.first, layout.redrawButtonFrame.contains(start) {
                    // 重畫：清掉暫停時畫的筆畫，墨水補滿
                    pauseStrokes = []
                    pauseKinds = []
                    pauseInk = 1
                    pausePreview = nil
                }
            } else if mode == .challenge {
                // 結束畫面：點「重看教學」從教學關重來，點其他地方再來一次
                if game.phase == .over, game.overTime > 0.8, let layout {
                    if let start = points.first, layout.replayButtonFrame.contains(start) {
                        game.tips.reset()
                    }
                    beginGame(layout: layout)
                }
            } else if let layout, let start = points.first, hasDrawings,
                      layout.clearButtonFrame.contains(start) {
                // 清空要按兩下，避免不小心碰到就全部不見
                if isClearArmed {
                    clearSandbox()
                } else {
                    clearArmedUntil = now.addingTimeInterval(3)
                }
            } else if let layout, let start = points.first, mode == .sandbox,
                      let slot = Self.iconFeatures.keys.first(where: { layout.iconFrame(slot: $0).contains(start) }) {
                requestPress(slot)
            } else if let layout, let start = points.first, mode == .sandbox,
                      let slot = AppIcon.grid.indices.first(where: { layout.iconFrame(slot: $0).contains(start) }) {
                refuse(gridSlot: slot, dockIndex: nil, at: start)
            } else if let layout, let start = points.first, mode == .sandbox,
                      let index = AppIcon.dock.indices.first(where: { layout.dockIconFrame($0).contains(start) }) {
                refuse(gridSlot: nil, dockIndex: index, at: start)
            } else {
                // 只是點一下或按著不動：多看一會兒
                watchFingerUntil = now.addingTimeInterval(1.5)
            }
            return
        }
        stats.recordStroke()
        if isPaused {
            // 先留著，暫停結束時一起變成物件
            addPauseStroke(points)
            return
        }
        if mode == .challenge {
            if let item = game.makeItem(points: points, kind: StrokeClassifier.classify(points)) {
                items.append(item)
                // 框住火柴人的方框由 game 發出 trap，不再加上畫完的聲音
                if item.id != game.trapBoxID { emit(.stroke) }
            } else {
                fadingStrokes.append(FadingStroke(points: points, start: now))
            }
            return
        }
        addSandboxStroke(points)
    }

    // MARK: 沙盒

    /// 沙盒裡有畫東西（「清空」按鈕要不要出現）
    var hasDrawings: Bool { mode == .sandbox && !items.isEmpty }
    /// 「清空」已經按了第一下，正在等第二下
    var isClearArmed: Bool { now < clearArmedUntil }

    /// 沙盒裡畫完一筆：封口的圓和方框變成球和箱子，其他筆畫留在畫的位置
    private func addSandboxStroke(_ points: [CGPoint]) {
        guard items.count < maxDrawings else {
            fadingStrokes.append(FadingStroke(points: points, start: now))
            showBanner("畫滿了。長按畫好的東西可以刪掉，或按「清空」重新開始")
            return
        }
        let kind = StrokeClassifier.classify(points)
        let item: DeskItem?
        switch kind {
        case .circle, .box:
            item = DeskItem(points: points, kind: kind)
        case .shortLine, .longHorizontal, .longVertical, .lShape, .unknown:
            item = DeskItem(fixedLine: points)
        }
        guard var item else {
            fadingStrokes.append(FadingStroke(points: points, start: now))
            return
        }
        items.append(item)
        emit(.stroke)
        // 新的線可能讓原本上不去的線變得上得去
        if case .ink = item.shape { rebuildLineMap(markNew: true) }
        watchFingerUntil = now.addingTimeInterval(0.4)
        saveSandbox()
    }

    /// 清掉沙盒裡所有的東西，筆跡在原地淡出
    private func clearSandbox() {
        for item in items { fade(item) }
        items = []
        let oldMap = lineMap
        rebuildLineMap(markNew: false)
        clearArmedUntil = .distantPast
        selection = nil
        // 站在 icon 上的話留著（icon 還在），其他情況掉回地面
        if trip != nil, let oldMap, let newMap = lineMap, remapTrip(from: oldMap, to: newMap) {
        } else {
            dropToGround(now: now)
        }
        saveSandbox()
    }

    // MARK: 長按刪除

    /// 沙盒裡 point 按到的東西：離筆畫 pressHitRadius 以內，或在圓和方框裡面。有好幾個時取最近的。
    private func pressTarget(at point: CGPoint) -> UUID? {
        var best: (id: UUID, distance: CGFloat)?
        for item in items where item.holder != .stickman {
            var distance = CGFloat.infinity
            for stroke in item.worldStrokes {
                let points = stroke.isClosed && stroke.points.count > 1 ? stroke.points + [stroke.points[0]] : stroke.points
                if points.count == 1 { distance = min(distance, hypot(points[0].x - point.x, points[0].y - point.y)) }
                for (a, b) in zip(points, points.dropFirst()) {
                    distance = min(distance, segmentDistance(a, b, point, point))
                }
            }
            if item.isClosed,
               hypot(item.position.x - point.x, item.position.y - point.y) <= max(item.halfWidth, item.halfHeight) {
                distance = 0
            }
            if distance <= pressHitRadius, distance < best?.distance ?? .infinity { best = (item.id, distance) }
        }
        return best?.id
    }

    /// 長按成立：抓著的東西放下，選取它，震動一下
    private func beginSelection(_ candidate: (id: UUID, start: Date, point: CGPoint)) {
        pressCandidate = nil
        guard mode == .sandbox, items.contains(where: { $0.id == candidate.id }) else { return }
        if case .grabbing(let id) = touch { release(id, thrown: false) }
        touch = .spent
        liveStroke = []
        liveStrokeLength = 0
        clearArmedUntil = .distantPast
        selection = Selection(id: candidate.id, point: candidate.point, start: now)
        selectionCount += 1
        emit(.select)
        if let times = touchDownTimes {
            let shown = ProcessInfo.processInfo.systemUptime
            logger.info("long press: event→received \(times.received - times.event, format: .fixed(precision: 3))s, received→selected \(shown - times.received, format: .fixed(precision: 3))s, total \(shown - times.event, format: .fixed(precision: 3))s")
        }
    }

    /// 選取的放大程度：0 是原本大小，1 是放大完成。放大時稍微衝過頭再回來，取消時縮回 0。
    var selectionAmount: CGFloat {
        guard let selection else { return 0 }
        let t = min(1, max(0, CGFloat(now.timeIntervalSince(selection.start) / Self.selectionOpenTime)))
        let opened = 1 + 2.2 * pow(t - 1, 3) + 1.2 * pow(t - 1, 2)
        guard let closing = selection.closing else { return opened }
        let c = min(1, max(0, CGFloat(now.timeIntervalSince(closing) / Self.selectionCloseTime)))
        return opened * (1 - c * c * (3 - 2 * c))
    }

    /// 取消選取：播完收合動畫才清掉
    private func cancelSelection() {
        guard selection?.closing == nil else { return }
        selection?.closing = now
    }

    /// 刪掉選取的東西。筆跡在原地淡出；火柴人在線上時掉回地面。
    private func deleteSelection() {
        guard let id = selection?.id else { return }
        selection = nil
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: index)
        fade(item)
        emit(.erase)
        if case .ink = item.shape {
            let oldMap = lineMap
            rebuildLineMap(markNew: false)
            // 線的編號會變：正在走的路線換成新路線圖的編號。只有腳下（或正要跳上去）的線被刪掉才掉下來。
            if trip != nil {
                if let oldMap, let newMap = lineMap, remapTrip(from: oldMap, to: newMap) {
                    // 路線接上了，照原本的動作繼續
                } else {
                    dropToGround(now: now)
                }
            }
        }
        saveSandbox()
    }

    /// 刪掉一條線之後，把正在走的路線換成新路線圖的編號。
    /// 火柴人腳下的線（或正在跳過去的落腳處）被刪掉時回傳 false，由呼叫的人讓它掉下來。
    /// 後面要經過的線被刪掉時：往上的路線走到目前這一段的盡頭就停；往下的路線從那裡重新找一條下去的路。
    private func remapTrip(from old: LineMap, to new: LineMap) -> Bool {
        guard var current = trip else { return true }
        func remapNode(_ node: Int) -> Int? {
            new.node(lineID: old.lineID(of: node), index: old.indexOnLine(of: node))
        }
        /// 一段路換成新編號；經過或落在被刪的線上就是 nil
        func remapLeg(_ leg: LineMap.Leg) -> LineMap.Leg? {
            switch leg {
            case .along(let line, let from, let to):
                guard old.paths.indices.contains(line), let index = new.lineIndex(of: old.paths[line].id) else { return nil }
                return .along(line: index, from: from, to: to)
            case .jump(_, let to):
                guard let landing = old.node(at: to), remapNode(landing) != nil else { return nil }
                return leg
            }
        }
        // 已經走過的段不會再用到，被刪掉的話放一個不會用的占位，讓後面的段編號不變
        let placeholder = LineMap.Leg.jump(from: .zero, to: .zero)
        let legs = current.route.legs.map(remapLeg)
        let end = remapNode(current.route.end)

        /// 在第 leg 段的 node 停下來：往上的路線就停在那裡，往下的路線從那裡另外找路下去
        func cut(after leg: Int, at node: Int, along: LineMap.Leg) {
            var kept = legs[..<leg].map { $0 ?? placeholder } + [along]
            if current.returning, let down = new.tripDown(from: node) {
                kept += down.legs
                current.route.end = down.end
                current.route.groundPoint = down.groundPoint
                current.route.groundElevation = down.groundElevation
            } else if current.returning {
                // 往下的路找不到：走到這裡就直接跳下去
                current.stranded = true
                current.route.end = node
            } else {
                current.route.end = node
            }
            current.route.legs = kept
        }

        switch activity {
        case .toLine:
            // 還在地面走向線的起點：路線經過的線沒了就不去，否則照原本的路線（編號換新）
            guard let end, !legs.contains(where: { $0 == nil }) else {
                trip = nil
                finish(now: now)
                return true
            }
            current.route.legs = legs.map { $0! }
            current.route.end = end

        case .mountLine:
            // 正跳上第一段：第一段的線沒了就是腳下沒東西
            guard !legs.isEmpty, let end, !legs.contains(where: { $0 == nil }) else { return false }
            current.route.legs = legs.map { $0! }
            current.route.end = end

        case .onLine(let leg, let distance):
            guard legs.indices.contains(leg), case .along(let line, let from, _)? = legs[leg] else { return false }
            if let end, !legs[leg...].contains(where: { $0 == nil }) {
                current.route.legs = legs.map { $0 ?? placeholder }
                current.route.end = end
            } else {
                // 走到離現在最近的節點就停（或從那裡改路下去）
                guard let here = new.node(line: line, distance: distance) else { return false }
                let stop = CGFloat(new.indexOnLine(of: here)) * LinePath.spacing
                cut(after: leg, at: here, along: .along(line: line, from: from, to: stop))
            }

        case .lineJump(let leg, _, _):
            guard legs.indices.contains(leg), let jump = legs[leg], case .jump(_, let to) = jump,
                  let landing = old.node(at: to).flatMap(remapNode) else { return false }
            if let end, !legs[leg...].contains(where: { $0 == nil }) {
                current.route.legs = legs.map { $0 ?? placeholder }
                current.route.end = end
            } else {
                cut(after: leg, at: landing, along: jump)
            }

        default:
            // 已經停在路線終點（停著、坐著、去碰 icon 再回來）：只看終點還在不在
            guard let end else {
                // 從被刪的線上跳去碰 icon、還在半空：碰完直接落回地面
                if case .pressIcon = activity {
                    trip = nil
                    return true
                }
                return false
            }
            current.route.legs = legs.map { $0 ?? placeholder }
            current.route.end = end
            switch activity {
            case .sit(let start, let node?):
                guard let node = remapNode(node) else { return false }
                activity = .sit(start: start, node: node)
            case .greet(let start, let node?, let fromSitting):
                guard let node = remapNode(node) else { return false }
                activity = .greet(start: start, node: node, fromSitting: fromSitting)
            default:
                break
            }
        }
        // 路線的目標線被刪了：改記終點所在的線
        if !tripAnchorExists(current.item) { current.item = new.lineID(of: current.route.end) }
        trip = current
        return true
    }

    /// 路線掛在的東西還在：畫的線還沒被刪，或是 icon 上緣（一直都在）
    private func tripAnchorExists(_ id: UUID) -> Bool {
        Self.iconTopIDs.contains(id) || items.contains(where: { $0.id == id })
    }

    /// 用現在所有固定的線重算路線圖。
    /// - Parameter markNew: true 時把剛變得上得去的線當成還沒玩過，火柴人會走過去爬
    private func rebuildLineMap(markNew: Bool) {
        guard let layout else { return }
        var lines: [(id: UUID, points: [CGPoint])] = []
        for item in items {
            if case .ink = item.shape { lines.append((item.id, item.worldPoints)) }
        }
        // 格子裡每個 icon 的上緣：左右各內縮 10 點避開圓角
        let tops = AppIcon.grid.indices.map { slot -> (id: UUID, points: [CGPoint]) in
            let frame = layout.iconFrame(slot: slot)
            return (Self.iconTopIDs[slot], [CGPoint(x: frame.minX + 10, y: frame.minY), CGPoint(x: frame.maxX - 10, y: frame.minY)])
        }
        let map = LineMap(lines: lines, groundY: layout.groundY, floor: layout.walkRange, platforms: tops)
        // 球和箱子只碰畫的線，不停在 icon 上（停在上面會擋住點 icon）
        let drawn = Set(lines.map(\.id))
        itemSurfaces = map.paths.filter { drawn.contains($0.id) }.map { DeskItem.Surface(points: $0.points) }
        // 線變了：停在半空的球和箱子重新落下，底下的線還在的話會停回原處
        for index in items.indices where items[index].isResting && items[index].holder == .none
            && items[index].heightAboveGround(groundY: layout.groundY) > 1 {
            switch items[index].shape {
            case .ball, .box: items[index].isResting = false
            case .sword, .gun, .ink, .barrier: break
            }
        }
        let reachable = map.reachable
        if markNew {
            for index in items.indices where reachable.contains(items[index].id) && !reachableLines.contains(items[index].id) {
                items[index].isDone = false
            }
        }
        lineMap = map
        reachableLines = reachable
    }

    /// 火柴人不在地面上時讓它掉下來，在地面上就回到隨機走動。
    /// 腳下的東西不見了或被打中時呼叫，不要直接把它放回地面。
    private func dropToGround(now: Date) {
        lineSide = 0
        trip = nil
        wanderTarget = nil
        if stickman.elevation > 4 {
            activity = .drop(start: now, height: stickman.elevation)
        } else {
            finish(now: now)
        }
    }

    /// 把沙盒裡的東西存起來。畫了一筆、清空、離開沙盒、App 進背景時呼叫。
    func saveSandbox() {
        // 還沒讀過存檔就不寫，否則會把存檔蓋成空的
        guard isPlaced, let layout else { return }
        let source = mode == .sandbox ? items : sandboxStash
        sandboxStore.save(source.compactMap { SandboxStore.Record($0) }, size: layout.size)
    }

    /// App 打開時把上次留下的東西放回來
    private func restoreSandbox(layout: DeskLayout) {
        items = sandboxStore.load(size: layout.size).compactMap(\.item)
        rebuildLineMap(markNew: false)
    }

    /// 觸控被系統取消（例如 App 進入背景）：丟掉畫到一半的筆畫
    func fingerCancelled() {
        fingerDown = false
        pressCandidate = nil
        welcome?.cancelTouch()
        liveStroke = []
        liveStrokeLength = 0
        if case .grabbing(let id) = touch { release(id, thrown: false) }
        touch = .none
    }

    // MARK: 點 icon

    /// 玩家點了 icon：火柴人過去按它，按到時面板打開
    private func requestPress(_ slot: Int) {
        guard panel == nil, pendingPress != slot else { return }
        if pendingPress != nil {
            // 已經要去按另一個 icon：改去按後點的這一個
            if case .pressIcon(let old, _, let from) = activity, let layout {
                // 已經朝原本那個跳起來了：不碰它，從現在的位置落回去（原本從線上跳的回線上，
                // 從地面跳的回地面），落地後再去按後點的
                if trip?.press != nil {
                    let kind = pressTouch(from: from, icon: layout.iconFrame(slot: old), groundY: layout.groundY).kind
                    activity = .backToLine(start: now, from: CGPoint(x: stickman.x, y: stickman.elevation), kind: kind)
                } else {
                    let range = layout.walkRange
                    activity = .leaveIcon(start: now, height: stickman.elevation, fromX: stickman.x,
                                          toX: min(max(stickman.x, range.lowerBound), range.upperBound))
                }
            } else {
                // 正在走的路線不再是為了原本那個 icon：下面依現在的位置重新決定；
                // 正在半空中的話，落地後再依那裡的位置決定
                trip?.press = nil
                trip?.forPress = false
            }
        }
        pendingPress = slot
        pressDeadline = now.addingTimeInterval(pressPatience)
        wanderTarget = nil
        guard let layout else { return }
        // 依它現在在哪裡決定怎麼過去。正在半空中或還沒站穩時不打斷，那個動作結束後再決定。
        switch activity {
        case .wander, .approach, .kick, .push, .toLine, .toIcon:
            stickman.setAction(.none)
            pressFromGround(slot)
        case .onLine(let leg, let distance):
            if let trip, let map = lineMap, trip.route.legs.indices.contains(leg),
               case .along(let line, _, _) = trip.route.legs[leg], let node = map.node(line: line, distance: distance) {
                pressFromLine(slot, node: node)
            }
        case .restOnLine:
            if let trip { pressFromLine(slot, node: trip.route.end) }
        case .onTop:
            pressFromPerch(slot, range: layout.walkRange)
        case .sit(_, let node), .greet(_, let node, _):
            // 坐著或正在揮手：站起來直接去按
            stickman.setAction(.none)
            if node != nil, let trip {
                pressFromLine(slot, node: trip.route.end)
            } else {
                pressFromGround(slot)
            }
        case .sleep, .wake, .makeUp:
            // 點下去那一下已經把它叫醒了（或讓它停下揮手了）
            stickman.setAction(.none)
            pressFromGround(slot)
        case .hopOn, .hopOff, .mountLine, .lineJump, .flinch, .drop, .pressIcon, .leaveIcon, .backToLine:
            break
        }
    }

    /// 玩家點了沒有作用的 icon：icon 晃一下。火柴人站著或走著時轉過去看它、搖頭，不會走過去，也不開面板。
    /// 正在跳、掉下來、被打到或在按 icon 這些動作中間時只晃 icon。
    private func refuse(gridSlot: Int?, dockIndex: Int?, at point: CGPoint) {
        if let gridSlot { game.nudgeIcon(slot: gridSlot, amount: refuseShake) }
        if let dockIndex, dockShakeAmounts.indices.contains(dockIndex) { dockShakeAmounts[dockIndex] = refuseShake }
        guard canShakeHead else { return }
        // 停下來看著 icon 的方式和看手指一樣：走路、走線、等著玩東西的動作都會先停住
        watchFingerUntil = now.addingTimeInterval(TimeInterval(StickmanAction.headShakeDuration))
        headShakeStart = now
        headShakeTarget = point
    }

    /// 現在的動作可以停下來搖頭：站在地上、線上不陡的地方或箱子上，而且沒有在做別的動作
    private var canShakeHead: Bool {
        switch activity {
        case .wander, .approach, .toLine, .onTop:
            return true
        case .onLine(let leg, let distance):
            guard let trip, let map = lineMap, trip.route.legs.indices.contains(leg),
                  case .along(let line, _, _) = trip.route.legs[leg], map.paths.indices.contains(line) else { return false }
            return map.paths[line].steepness(at: distance) < 0.5
        case .restOnLine(_, let hanging, _):
            return !hanging
        case .kick, .push, .hopOn, .hopOff, .flinch, .mountLine, .lineJump, .drop, .toIcon, .pressIcon, .leaveIcon,
             .backToLine, .sit, .greet, .sleep, .wake, .makeUp:
            return false
        }
    }

    /// 搖頭還沒結束
    private var isShakingHead: Bool {
        now.timeIntervalSince(headShakeStart) < TimeInterval(StickmanAction.headShakeDuration)
    }

    /// dock 上 icon 的晃動，和格線上的 icon 用一樣的衰減和頻率
    private func stepDockShakes(dt: CGFloat) {
        dockShakeClock += dt
        for index in dockShakeAmounts.indices where dockShakeAmounts[index] > 0 || dockShakes[index] != 0 {
            let amount = max(0, dockShakeAmounts[index] - 12 * dt)
            dockShakeAmounts[index] = amount
            dockShakes[index] = amount * sin(dockShakeClock * 55)
        }
    }

    /// 火柴人在地面上：走到 icon 下方直接跳上去，不繞去走畫好的線
    private func pressFromGround(_ slot: Int) {
        trip = nil
        lineSide = 0
        activity = .toIcon(slot: slot)
    }

    /// 火柴人在線上：沿著線走到碰得到 icon 的地方；沒有這種地方就沿著線走回地面，再從地面跳
    private func pressFromLine(_ slot: Int, node: Int) {
        guard let layout, let map = lineMap else { return dropToGround(now: now) }
        let frame = layout.iconFrame(slot: slot)
        let item = trip?.item ?? map.lineID(of: node)
        let here = CGPoint(x: stickman.x, y: stickman.elevation)
        let touchHere = pressTouch(from: here, icon: frame, groundY: layout.groundY)
        let hopHere = hypot(touchHere.feet.x - here.x, touchHere.feet.y - here.y)
        // 從這裡直接跳過去，碰完回到這裡
        let stay = map.canStand(node: node) ? map.trip(from: node, toAny: [(node, 0)]) : nil
        func pressFromHere(_ stay: LineMap.Trip) {
            trip = LineTrip(item: item, route: stay, returning: false, press: slot, forPress: true)
            activity = .pressIcon(slot: slot, start: now, from: here)
        }
        if map.isPlatform(node: node), let stay, hopHere <= pressHopFromLine {
            // 站在 icon 上：碰得到的 icon（包括腳下這一個）直接從這裡過去
            return pressFromHere(stay)
        }
        if let route = map.trip(from: node, toAny: launchTargets(map, icon: frame, groundY: layout.groundY,
                                                                 maxHop: pressHopFromLine)) {
            trip = LineTrip(item: map.lineID(of: route.end), route: route, returning: false, press: slot, forPress: true)
            pressDeadline = now.addingTimeInterval(pressPatience + travelTime(route))
        } else if let stay, hopHere < groundPressHop(icon: frame, layout: layout) {
            // 附近沒有更好的起跳點，但從這裡跳比回到地面再跳近（例如站在下面一排 icon 上點上面的 icon）
            return pressFromHere(stay)
        } else if pressTouch(from: here, icon: frame, groundY: layout.groundY).kind == .below,
                  abs(here.x - frame.midX) <= 90 {
            // 線上沒有站得住的起跳點（例如整條都是陡的），但 icon 就在上方不遠：直接跳上去，碰完落回地面
            trip = nil
            lineSide = 0
            activity = .pressIcon(slot: slot, start: now, from: here)
            return
        } else if let down = map.tripDown(from: node) {
            trip = LineTrip(item: item, route: down, returning: true, press: nil, forPress: true)
            pressDeadline = now.addingTimeInterval(pressPatience + travelTime(down) + 4)
        } else {
            return dropToGround(now: now)
        }
        beginLeg(0, now: now, range: layout.walkRange)
    }

    /// 從地面跳去碰這個 icon 要跳多遠：站在 icon 正下方（走得到的範圍內）起跳
    private func groundPressHop(icon frame: CGRect, layout: DeskLayout) -> CGFloat {
        let from = CGPoint(x: min(max(frame.midX, layout.walkRange.lowerBound), layout.walkRange.upperBound), y: 0)
        let feet = pressTouch(from: from, icon: frame, groundY: layout.groundY).feet
        return hypot(feet.x - from.x, feet.y - from.y)
    }

    /// 火柴人站在箱子上：離 icon 下方不遠就直接跳上去，否則先跳下箱子
    private func pressFromPerch(_ slot: Int, range: ClosedRange<CGFloat>) {
        guard let layout else { return }
        let frame = layout.iconFrame(slot: slot)
        let from = CGPoint(x: stickman.x, y: stickman.elevation)
        if pressTouch(from: from, icon: frame, groundY: layout.groundY).kind == .below, abs(from.x - frame.midX) <= 90 {
            activity = .pressIcon(slot: slot, start: now, from: from)
        } else {
            let direction: CGFloat = frame.midX >= from.x ? 1 : -1
            stickman.face(direction: direction)
            activity = .hopOff(start: now, fromX: from.x,
                               toX: min(max(from.x + direction * 36, range.lowerBound), range.upperBound),
                               height: from.y)
        }
    }

    /// 從 from（x 和離地高度）出發去碰 icon 時，碰到的那一刻腳在哪裡、從哪個方向碰。
    /// 頭頂比 icon 下緣低就從下面頂，腳比 icon 上緣高就從上面踩，其他情況從旁邊踢。
    private func pressTouch(from: CGPoint, icon frame: CGRect, groundY: CGFloat) -> (feet: CGPoint, kind: PressKind) {
        let bottom = groundY - frame.maxY, top = groundY - frame.minY
        if from.y + pressBodyHeight <= bottom + 12 {
            return (CGPoint(x: min(max(from.x, frame.midX - 14), frame.midX + 14), y: bottom - pressBodyHeight), .below)
        }
        if from.y >= top - 8 {
            return (CGPoint(x: min(max(from.x, frame.minX + 12), frame.maxX - 12), y: top), .above)
        }
        // 踢出去的腳大約在腳底上方 15 點、往前 24 點
        let x = from.x < frame.midX ? frame.minX - 16 : frame.maxX + 16
        return (CGPoint(x: x, y: min(max(from.y, bottom - 10), top - 22)), .side)
    }

    /// 線上可以用來碰 icon 的站立點，以及各自要多跳多遠（換算成路線的花費）
    private func launchTargets(_ map: LineMap, icon frame: CGRect, groundY: CGFloat,
                               maxHop: CGFloat) -> [(node: Int, extra: CGFloat)] {
        // 站在 icon 裡面的點不算。剛好在上緣上方的點可以，那是從上面踩的位置。
        let keepOut = frame.insetBy(dx: -6, dy: 0)
        return map.perches.compactMap { perch in
            guard !keepOut.contains(perch.point) else { return nil }
            let from = CGPoint(x: perch.point.x, y: groundY - perch.point.y)
            let feet = pressTouch(from: from, icon: frame, groundY: groundY).feet
            let hop = hypot(feet.x - from.x, feet.y - from.y)
            return hop <= maxHop ? (perch.node, 10 + 3 * hop) : nil
        }
    }

    /// 走完一條路線大約要幾秒，用來決定面板最晚什麼時候直接打開
    private func travelTime(_ route: LineMap.Trip) -> TimeInterval {
        var seconds = Double(abs(stickman.x - route.groundPoint.x) / StickmanModel.walkSpeed)
        for leg in route.legs {
            switch leg {
            case .along(_, let from, let to): seconds += Double(abs(to - from) / lineClimbSpeed)
            case .jump: seconds += 0.6
            }
        }
        return seconds
    }

    /// icon 被碰到：晃一下，面板打開
    private func hitIcon(_ slot: Int) {
        game.nudgeIcon(slot: slot)
        openPanel(slot)
    }

    private func openPanel(_ slot: Int) {
        pendingPress = nil
        pressDeadline = .distantFuture
        guard panel == nil else { return }
        panel = IconPanel(slot: slot, opened: now)
        emit(.panelOpen)
    }

    /// 面板展開後的範圍。收藏的高度看有沒有「你畫的它」。
    func panelFrame(for feature: IconFeature, layout: DeskLayout) -> CGRect {
        layout.panelFrame(for: feature, hasDrawing: firstDrawing.drawing != nil)
    }

    private func closePanel() {
        guard let panel, panel.closing == nil else { return }
        self.panel?.closing = now
        emit(.panelClose)
    }

    // MARK: 離開多久

    /// 第一次打開 App、第一次 update 還沒跑：開場馬上要開始
    var isWelcomeDue: Bool { !isPlaced && !game.tips.isWelcomeDone && mode == .sandbox }

    /// 開始開場：火柴人原本在做的事都停掉，站回地面中間（描的時候先不畫它）
    private func startWelcome(layout: DeskLayout, atLaunch: Bool = false) {
        pendingPress = nil
        pressDeadline = .distantFuture
        trip = nil
        lineSide = 0
        wanderTarget = nil
        watchFingerUntil = .distantPast
        headShakeStart = .distantPast
        pressCandidate = nil
        selection = nil
        // 站在左邊：說話的泡泡和尾巴不會蓋住中間的模式切換按鈕
        let range = layout.walkRange
        let x = min(max(range.lowerBound + 50, range.lowerBound), range.upperBound)
        stickman.place(x: x)
        stickman.face(direction: 1)
        stickman.resetPose()
        activity = .wander
        welcome = WelcomeFlow(start: now, layout: layout, feetX: x, coversFromStart: atLaunch)
    }

    /// 開場每格：對話時火柴人揮手、看著模式切換按鈕；最後一句收起來之後照常走動
    private func stepWelcome(dt: CGFloat, layout: DeskLayout) {
        guard var flow = welcome else { return }
        let finished = flow.update(now: now)
        welcome = flow
        if finished {
            welcome = nil
            finish(now: now, rest: 0.6)
            return
        }
        switch flow.phase {
        case .talking(let line, let start):
            let elapsed = now.timeIntervalSince(start)
            if line == 0, elapsed < greetDuration {
                stickman.setAction(.wave(time: CGFloat(elapsed), fromSitting: false))
            } else {
                stickman.setAction(.none)
            }
            if line == WelcomeText.modeLine {
                let pill = layout.pageDotsFrame
                stickman.face(toward: pill.midX)
                stickman.watch(CGPoint(x: pill.midX, y: pill.midY))
            }
        case .tracing, .alive, .closing:
            stickman.setAction(.none)
        }
    }

    /// App 離開前景時呼叫（切到別的 App、回到主畫面、拉下控制中心）：記下現在的時間。
    /// 打開後還沒算過離開多久時不寫，否則會蓋掉上次離開的時間。
    func appWillResignActive(now: Date) {
        if !awayCheckPending {
            stats.recordSeen(now)
            lastSeenWrite = now
        }
        isActive = false
        awayCheckPending = true
    }

    /// App 回到前景時呼叫。下一次 update 會先算離開了多久。
    func appDidBecomeActive() {
        isActive = true
    }

    /// 每格呼叫：剛回到前景時先算離開了多久，之後每隔 lastSeenInterval 秒記下現在的時間
    private func stepAwayClock(now: Date, layout: DeskLayout) {
        guard isActive else { return }
        if awayCheckPending {
            awayCheckPending = false
            // 先比對，再寫入：寫入會蓋掉上次離開的時間
            evaluateReturn(now: now, layout: layout)
        } else if now.timeIntervalSince(lastSeenWrite) < lastSeenInterval {
            return
        }
        stats.recordSeen(now)
        lastSeenWrite = now
    }

    /// 回到 App：依離開多久決定火柴人的反應。只在沙盒；對抗模式中回來什麼都不做。
    private func evaluateReturn(now: Date, layout: DeskLayout) {
        // 開場中回來不反應：這次的離開不算，下次離開再照平常的規則
        guard let last = stats.lastSeen, mode == .sandbox, welcome == nil else { return }
        let away = now.timeIntervalSince(last)
        lastLeft = last
        lastAway = max(0, away)
        // 不到 5 分鐘（或時間被往回調）什麼都不變，包括正在坐著、睡著的火柴人和桌布上的記號
        guard AwayBracket(away: away) != .none else { return }
        realAway = away
        realTally = TallyMarks.count(away: away)
        pretendAway = .real
        tallyCount = realTally
        react(to: away, now: now, layout: layout)
    }

    /// 時鐘面板上選了一個假裝的時間：只記在記憶體，關掉面板，照那個時間重新反應一次。
    /// 「實際」回到這次真正離開的時間。
    private func choosePretend(_ choice: PretendAway, layout: DeskLayout) {
        pretendAway = choice
        closePanel()
        let away = choice.seconds ?? realAway
        tallyCount = choice == .real ? realTally : TallyMarks.count(away: away)
        react(to: away, now: now, layout: layout)
    }

    /// 火柴人照離開的時間擺好：坐在最高的地方，或在 dock 上睡著。不到 5 分鐘不動它。
    private func react(to away: TimeInterval, now: Date, layout: DeskLayout) {
        let bracket = AwayBracket(away: away)
        guard bracket != .none else { return }
        // 原本在做的事都不算了。正在收合的面板讓它收完。
        if panel?.closing == nil { panel = nil }
        pendingPress = nil
        pressDeadline = .distantFuture
        trip = nil
        lineSide = 0
        wanderTarget = nil
        watchFingerUntil = .distantPast
        headShakeStart = .distantPast
        let range = layout.walkRange
        // dock 上的位置：畫面中間，左邊留給記號
        let restX = min(max(layout.size.width / 2, range.lowerBound), range.upperBound)

        switch bracket {
        case .none:
            return
        case .sitting:
            if let node = sittingNode(), let map = lineMap,
               let here = map.trip(from: node, toAny: [(node, 0)]) {
                // 坐在線上：路線只有終點一個點，之後照平常停在線上的流程從這裡走下來
                let point = map.point(of: node)
                trip = LineTrip(item: map.lineID(of: node), route: here, returning: false)
                stickman.place(x: point.x, elevation: max(0, layout.groundY - point.y))
                stickman.face(toward: layout.size.width / 2)
                activity = .sit(start: now, node: node)
            } else {
                stickman.place(x: restX)
                stickman.face(direction: -1)
                activity = .sit(start: now, node: nil)
            }
            stickman.snapAction(.sit(time: 0))
        case .asleep:
            // 頭朝左邊的記號，像是畫完就睡著了
            stickman.place(x: restX)
            stickman.face(direction: -1)
            activity = .sleep(start: now)
            stickman.snapAction(.sleep(time: 0))
        }
    }

    /// 坐著被發現的地方：從地面走得到的線上，最高、站得住（不陡）的點。沒有這種點回傳 nil（坐在 dock 上）。
    /// 走不回地面的點不選，否則揮完手只能直接掉下來。
    private func sittingNode() -> Int? {
        guard let map = lineMap, let layout else { return nil }
        let reachable = map.reachable
        let candidates = map.perches.filter { perch in
            reachable.contains(map.lineID(of: perch.node)) && map.isReachable(node: perch.node)
                && perch.point.y < layout.groundY - 4
        }
        let sorted = candidates.sorted { $0.point.y < $1.point.y }
        return (sorted.first { map.tripDown(from: $0.node) != nil } ?? sorted.first)?.node
    }

    /// 回到 App 之後的反應進行到哪裡。不在反應中是 nil。畫面不用它，給測試程式檢查。
    enum Greeting { case sitting, waving, asleep, waking }

    var greeting: Greeting? {
        switch activity {
        case .sit: return .sitting
        case .greet: return .waving
        case .sleep: return .asleep
        case .wake: return .waking
        default: return nil
        }
    }

    /// 對抗打完回到遊樂場之後的反應。不在反應中是 nil。畫面不用它，給測試程式檢查。
    enum MakeUp { case waving, cheering }

    var makeUp: MakeUp? {
        guard case .makeUp(_, let cheering) = activity else { return nil }
        return cheering ? .cheering : .waving
    }

    /// 正在睡覺時，從什麼時候開始睡的（畫 z 用）
    var sleepingSince: Date? {
        if case .sleep(let start) = activity { return start }
        return nil
    }

    /// point 是不是在模式切換、時間暫停或重畫按鈕上。按在按鈕上不會抓起旁邊的東西。
    private func isOnButton(_ point: CGPoint, layout: DeskLayout) -> Bool {
        if modeButtonFrame(layout).contains(point) { return true }
        guard mode == .challenge else { return hasDrawings && layout.clearButtonFrame.contains(point) }
        return layout.pauseButtonFrame.contains(point) || (isPaused && layout.redrawButtonFrame.contains(point))
    }

    // MARK: 通知和漣漪

    /// 排一則通知。同樣的文字已經在顯示或排隊時不重複。
    func showBanner(_ text: String) {
        guard banner?.text != text, !bannerQueue.contains(text) else { return }
        bannerQueue.append(text)
    }

    /// 玩家用的武器壞了或子彈用完（自己畫的和從火柴人那裡撿的都算）：整個 App 說明一次
    private func noteWeaponGone() {
        if mode == .challenge, !game.isTutorial, game.tips.claim(.brokenWeapon) {
            showBanner(TipStore.Tip.brokenWeapon.text)
        }
    }

    private func stepBanner() {
        if let banner, now.timeIntervalSince(banner.start) > Banner.duration { self.banner = nil }
        if banner == nil, !bannerQueue.isEmpty {
            banner = Banner(text: bannerQueue.removeFirst(), start: now)
        }
    }

    private func clearNotices() {
        banner = nil
        bannerQueue = []
        ripples = []
        saidInkOut = false
        saidPauseInkOut = false
    }

    /// 墨水不夠，這一筆在 point 被截斷：電池和手指的位置各出現一圈紅色漣漪。
    /// 通知每一局只出現第一次，暫停時的墨水另外算。
    private func inkRanOut(at point: CGPoint, duringPause: Bool) {
        guard let layout else { return }
        ripples.append(Ripple(center: layout.batteryCenter, start: now, reach: 26, isWarning: true))
        ripples.append(Ripple(center: point, start: now, reach: 18, isWarning: true))
        inkOutCount += 1
        if duringPause {
            if !saidPauseInkOut { showBanner("這次暫停的墨水用完了") }
            saidPauseInkOut = true
        } else {
            if !saidInkOut { showBanner("墨水用完了，等電池充回來") }
            saidInkOut = true
        }
        emit(.inkEmpty)
        logger.info("ink out pause=\(duringPause)")
    }

    // MARK: 時間暫停

    private func beginPause() {
        guard mode == .challenge, !isPaused, game.usePauseCharge() else { return }
        pauseRemaining = ChallengeGame.pauseDuration
        pauseSecondsLeft = Int(pauseRemaining.rounded(.up))
        pauseStrokes = []
        pauseKinds = []
        pauseInk = 1
        pausePreview = nil
        // 暫停前的位置紀錄隔了一段時間，不能拿來算速度
        heldTrail = []
        sampleTrail = [:]
        emit(.pauseStart)
    }

    private func addPauseStroke(_ points: [CGPoint]) {
        pauseStrokes.append(points)
        pauseKinds.append(StrokeClassifier.classify(points))
        pausePreview = ComplexRecogniser.recognise(pauseStrokes, kinds: pauseKinds)?.kind
        // 畫的時候就出聲，暫停結束變成東西時不再出聲
        emit(.stroke)
    }

    /// 暫停結束：把畫好的筆畫變成物件
    private func finishPause() {
        guard isPaused else { return }
        if fingerDown, case .drawing = touch {
            // 還在畫的那一筆也算進去；這次按壓剩下的部分不再有作用
            if liveStrokeLength >= StrokeClassifier.minimumLength { addPauseStroke(liveStroke) }
            liveStroke = []
            liveStrokeLength = 0
            touch = .spent
        }
        pauseSecondsLeft = nil
        pauseRemaining = 0
        pauseEndedAt = now

        var used: Set<Int> = []
        if let weapon = ComplexRecogniser.recognise(pauseStrokes, kinds: pauseKinds),
           let item = DeskItem(complex: weapon) {
            items.append(item)
            used = Set(weapon.used)
            logger.info("pause made \(weapon.kind.rawValue, privacy: .public)")
        }
        // 沒有配成進階武器的筆畫，照平常的規則各自變成東西
        for (index, points) in pauseStrokes.enumerated() where !used.contains(index) {
            if let item = game.makeItem(points: points, kind: pauseKinds[index]) {
                items.append(item)
            } else {
                fadingStrokes.append(FadingStroke(points: points, start: now))
            }
        }
        emit(used.isEmpty ? .pauseEnd : .assemble)
        logger.info("pause done strokes=\(self.pauseStrokes.count) special=\(!used.isEmpty)")
        pauseStrokes = []
        pauseKinds = []
        pausePreview = nil
    }

    private func cancelPause() {
        pauseSecondsLeft = nil
        pauseRemaining = 0
        pauseStrokes = []
        pauseKinds = []
        pausePreview = nil
    }

    // MARK: 抓和丟

    /// point 附近可以抓的物件。火柴人拿著的、正困住火柴人的方框不能抓。
    private func grabbableItem(at point: CGPoint) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for index in items.indices {
            let item = items[index]
            guard item.holder == .none, item.id != game.trapBoxID else { continue }
            // 沙盒裡固定的線抓不起來，按在上面是畫新的一筆
            if mode == .sandbox, case .ink = item.shape { continue }
            var distance = item.worldStrokes.flatMap(\.points)
                .map { hypot($0.x - point.x, $0.y - point.y) }
                .min() ?? .infinity
            // 圓和方框點在裡面也算
            if item.isClosed,
               hypot(item.position.x - point.x, item.position.y - point.y) <= max(item.halfWidth, item.halfHeight) {
                distance = 0
            }
            if distance <= grabRadius, distance < best?.distance ?? .infinity {
                best = (index, distance)
            }
        }
        return best?.index
    }

    private func beginGrab(_ index: Int, at point: CGPoint) {
        let item = items[index]
        let offset = CGPoint(x: point.x - item.position.x, y: point.y - item.position.y)
        items[index].holder = .finger(grab: DeskItem.rotate(offset, by: -item.rotation))
        items[index].velocity = .zero
        // 剛抓起來的槍至少等 0.3 秒才開第一槍
        items[index].cooldown = max(items[index].cooldown, 0.3)
        touch = .grabbing(item.id)
        heldTrail = []
        // 火柴人正在踢、推或站在上面的東西被拿走：它停下原本的動作，站在上面的話會掉下來
        if isInUse(item.id) { dropToGround(now: now) }
        logger.info("grab \(String(describing: item.shape), privacy: .public)")
    }

    /// 抓著的物件跟著手指移動
    private func moveHeldItem(dt: CGFloat, now: Date) {
        guard case .grabbing(let id) = touch else { return }
        guard let index = items.firstIndex(where: { $0.id == id }),
              case .finger(let grab) = items[index].holder else {
            // 物件已經消失（例如擋板被撞斷）
            touch = .spent
            return
        }
        var item = items[index]
        let previous = item.position
        let reach = hypot(grab.x, grab.y)

        if case .sword = item.shape, reach > 6 {
            // 劍：抓的那一點固定在手指上，劍的中心照慣性和重力移動，再拉回固定的距離。
            // 手指甩動時劍身會跟著甩出去。
            // 錘比較重：慣性保留得多，甩出去之後比較慢才跟回來
            let inertia: CGFloat = item.special == .hammer ? 0.96 : 0.9
            var centre = item.position
            centre.x += item.velocity.dx * dt * inertia
            centre.y += item.velocity.dy * dt * inertia + 500 * dt * dt
            let dx = centre.x - fingerPoint.x
            let dy = centre.y - fingerPoint.y
            let length = max(hypot(dx, dy), 0.001)
            centre = CGPoint(x: fingerPoint.x + dx / length * reach, y: fingerPoint.y + dy / length * reach)
            item.position = centre
            item.rotation = atan2(centre.y - fingerPoint.y, centre.x - fingerPoint.x) - atan2(-grab.y, -grab.x)
        } else if case .gun = item.shape,
                  let aim = aimAngle(from: fingerPoint, barrelOffset: item.muzzleLocal.y - grab.y) {
            // 槍：抓的那一點固定在手指上，槍管以有限的速度轉向火柴人
            let difference = atan2(sin(aim - item.rotation), cos(aim - item.rotation))
            let step = aimRate * dt
            item.rotation += min(max(difference, -step), step)
            let offset = DeskItem.rotate(grab, by: item.rotation)
            item.position = CGPoint(x: fingerPoint.x - offset.x, y: fingerPoint.y - offset.y)
        } else {
            // 其他東西只平移，不轉動，所以盾可以保持水平
            let offset = DeskItem.rotate(grab, by: item.rotation)
            item.position = CGPoint(x: fingerPoint.x - offset.x, y: fingerPoint.y - offset.y)
        }
        if dt > 0 {
            item.velocity = CGVector(dx: (item.position.x - previous.x) / dt, dy: (item.position.y - previous.y) / dt)
        }
        items[index] = item

        heldTrail.append((now, item.position))
        heldTrail.removeAll { now.timeIntervalSince($0.time) > 0.12 }
    }

    /// 放手。thrown 為 true 時照最近 0.12 秒的平均速度丟出去。
    private func release(_ id: UUID, thrown: Bool) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var velocity = CGVector.zero
        if thrown, let first = heldTrail.first, let last = heldTrail.last {
            let interval = CGFloat(last.time.timeIntervalSince(first.time))
            if interval > 0.03 {
                velocity = CGVector(dx: (last.position.x - first.position.x) / interval,
                                    dy: (last.position.y - first.position.y) / interval)
                let speed = hypot(velocity.dx, velocity.dy)
                if speed > 1500 {
                    velocity.dx *= 1500 / speed
                    velocity.dy *= 1500 / speed
                }
            }
        }
        heldTrail = []
        items[index].holder = .none
        if items[index].isLoose {
            items[index].velocity = velocity
            items[index].isResting = false
            items[index].isThreat = items[index].isWeapon
            if items[index].special == .bomb, hypot(velocity.dx, velocity.dy) >= armSpeed {
                items[index].isArmed = true
            }
        } else {
            // 盾和筆跡放手後留在原地
            items[index].velocity = .zero
        }
        logger.info("release v=\(Int(hypot(velocity.dx, velocity.dy)))")
    }

    // MARK: 槍

    /// 火柴人身體的中段。對抗模式沒有在進行時沒有目標。
    private var aimTarget: CGPoint? {
        guard let layout else { return nil }
        if mode == .challenge, game.phase != .playing { return nil }
        return CGPoint(x: stickman.x, y: layout.groundY - stickman.elevation - 34)
    }

    /// 槍要轉到哪個角度，槍管的延長線才會通過火柴人。
    /// point 是手指的位置，barrelOffset 是槍管中心線在抓握點旁邊多遠（物件座標系的 y）。
    /// 抓在握把上時槍管和手指不在同一條線上，所以不能直接用手指到火柴人的方向。
    private func aimAngle(from point: CGPoint, barrelOffset: CGFloat) -> CGFloat? {
        guard let target = aimTarget else { return nil }
        let distance = hypot(target.x - point.x, target.y - point.y)
        guard distance > abs(barrelOffset) + 1 else { return nil }
        return atan2(target.y - point.y, target.x - point.x) - asin(barrelOffset / distance)
    }

    /// 玩家抓著的槍對準火柴人之後，每隔一段時間開一槍，子彈用完就消失
    private func fireHeldGun(dt: CGFloat) {
        guard case .grabbing(let id) = touch,
              let index = items.firstIndex(where: { $0.id == id }),
              case .gun = items[index].shape else { return }
        items[index].cooldown = max(0, items[index].cooldown - dt)
        guard items[index].cooldown <= 0, case .finger(let grab) = items[index].holder,
              let aim = aimAngle(from: fingerPoint, barrelOffset: items[index].muzzleLocal.y - grab.y) else { return }
        let rotation = items[index].rotation
        let error = atan2(sin(aim - rotation), cos(aim - rotation))
        guard abs(error) < 0.12 else { return }

        shots.append(Shot(position: items[index].muzzle,
                          velocity: CGVector(dx: cos(rotation) * shotSpeed, dy: sin(rotation) * shotSpeed),
                          suppresses: items[index].special == .machineGun))
        items[index].cooldown = items[index].fireInterval
        items[index].ammo -= 1
        emit(.gunshot)
        logger.info("fire left=\(self.items[index].ammo)")
        if items[index].ammo <= 0 {
            noteWeaponGone()
            fade(items[index])
            items.remove(at: index)
            touch = .spent
        }
    }

    /// 移動玩家的子彈。碰到火柴人的身體就消失，並把它打退。
    private func stepShots(dt: CGFloat, layout: DeskLayout) {
        guard !shots.isEmpty else { return }
        let body = bodySegment(layout: layout)
        var kept: [Shot] = []
        for var shot in shots {
            let previous = shot.position
            shot.position.x += shot.velocity.dx * dt
            shot.position.y += shot.velocity.dy * dt
            shot.age += dt
            if segmentDistance(previous, shot.position, body.low, body.high) <= bodyRadius {
                if strike(direction: shot.velocity.dx >= 0 ? 1 : -1, layout: layout, realTime: shot.suppresses) {
                    hitCount += 1
                    logger.info("shot hit")
                } else if shot.suppresses, mode == .challenge {
                    game.suppress(0.3)
                }
                continue
            }
            let bounds = CGRect(origin: .zero, size: layout.size).insetBy(dx: -20, dy: -20)
            if shot.age < 2, bounds.contains(shot.position) { kept.append(shot) }
        }
        shots = kept
    }

    private let bodyRadius: CGFloat = 11

    /// 物件消失時，每一筆都在原地淡出
    private func fade(_ item: DeskItem) {
        for stroke in item.worldStrokes {
            fadingStrokes.append(FadingStroke(points: stroke.points, start: now))
        }
    }

    // MARK: 炸彈

    /// 丟出去的炸彈碰到地面或火柴人就爆
    private func stepBombs(layout: DeskLayout) {
        let body = bodySegment(layout: layout)
        for index in items.indices.reversed() {
            let item = items[index]
            guard item.special == .bomb, item.isArmed, item.holder == .none,
                  case .ball(let radius) = item.shape else { continue }
            let onGround = item.isResting || item.position.y >= layout.groundY - radius - 0.5
            let touching = segmentDistance(item.position, item.position, body.low, body.high) <= radius + bodyRadius
            guard onGround || touching else { continue }

            blasts.append(Blast(center: item.position, start: now))
            emit(.explosion)
            if item.ammo > 1 {
                // 還有次數：留在爆炸的位置，彈起來落地，可以再撿
                items[index].ammo -= 1
                items[index].isArmed = false
                items[index].isResting = false
                items[index].velocity = CGVector(dx: 0, dy: -180)
            } else {
                fade(item)
                items.remove(at: index)
            }
            let target = CGPoint(x: stickman.x, y: (body.low.y + body.high.y) / 2)
            let distance = hypot(target.x - item.position.x, target.y - item.position.y)
            var knocked = false
            if distance <= DeskItem.blastRadius {
                knocked = strike(direction: stickman.x >= item.position.x ? 1 : -1, layout: layout,
                                 stun: DeskItem.blastStun, force: true, realTime: true, makesHitSound: false)
                if knocked { hitCount += 1 }
            }
            logger.info("bomb exploded distance=\(Int(distance)) knocked=\(knocked)")
        }
    }

    /// 火柴人身體的範圍：腳上方 8 點到 60 點的線段
    private func bodySegment(layout: DeskLayout) -> (low: CGPoint, high: CGPoint) {
        let feetY = layout.groundY - stickman.elevation
        return (CGPoint(x: stickman.x, y: feetY - 8), CGPoint(x: stickman.x, y: feetY - 60))
    }

    // MARK: 打中火柴人

    /// 物件這一格掃過的範圍有沒有碰到火柴人的身體，而且速度夠快
    private func checkHits(dt: CGFloat, layout: DeskLayout) {
        guard dt > 0 else { return }
        let body = bodySegment(layout: layout)
        let bodyLow = body.low
        let bodyHigh = body.high

        var samples: [UUID: [CGPoint]] = [:]
        var trails: [UUID: [(time: Date, points: [CGPoint])]] = [:]
        var hit: (index: Int, direction: CGFloat, speed: CGFloat)?

        for index in items.indices {
            let item = items[index]
            // 炸彈靠爆炸，不靠碰撞
            guard item.isWeapon, item.special != .bomb, item.holder != .stickman else { continue }
            // 取樣：主要那一筆最多 9 個點，其他筆畫各最多 5 個點
            var current: [CGPoint] = []
            for (number, stroke) in item.worldStrokes.enumerated() {
                let stride = max(1, stroke.points.count / (number == 0 ? 8 : 4))
                current += stroke.points.enumerated().filter { $0.offset % stride == 0 }.map(\.element)
                if let last = stroke.points.last { current.append(last) }
            }
            samples[item.id] = current
            var trail = (sampleTrail[item.id] ?? []).filter {
                now.timeIntervalSince($0.time) <= 0.07 && $0.points.count == current.count
            }
            trail.append((now, current))
            trails[item.id] = trail

            guard hit == nil, item.isHeldByFinger || item.isThreat,
                  let previous = lastSamples[item.id], previous.count == current.count,
                  let oldest = trail.first else { continue }
            let window = CGFloat(now.timeIntervalSince(oldest.time))
            guard window >= 0.03 else { continue }
            let needed = item.isHeldByFinger ? swingHitSpeed : thrownHitSpeed
            for (offset, (from, to)) in zip(previous, current).enumerated() {
                // 速度取最近 0.07 秒的平均，接觸則看這一格掃過的線段
                let start = oldest.points[offset]
                let speed = hypot(to.x - start.x, to.y - start.y) / window
                guard speed >= needed else {
                    // 抓著的東西碰到它但不夠快：教學關會提醒玩家揮快一點
                    if item.isHeldByFinger, speed >= 40, game.isTutorial,
                       segmentDistance(from, to, bodyLow, bodyHigh) <= bodyRadius {
                        game.noteSlowSwing()
                    }
                    continue
                }
                guard segmentDistance(from, to, bodyLow, bodyHigh) <= bodyRadius else { continue }
                let direction: CGFloat = abs(to.x - from.x) > 0.5 ? (to.x > from.x ? 1 : -1)
                                                                  : (stickman.x >= item.position.x ? 1 : -1)
                hit = (index, direction, speed)
                break
            }
        }
        lastSamples = samples
        sampleTrail = trails

        guard let hit, strike(direction: hit.direction, layout: layout,
                              stun: items[hit.index].knockStun,
                              realTime: items[hit.index].special != nil) else { return }
        hitCount += 1
        logger.info("hit speed=\(Int(hit.speed)) \(String(describing: self.items[hit.index].shape), privacy: .public)")

        // 沒被抓著的東西打中後彈開
        if !items[hit.index].isHeldByFinger {
            items[hit.index].velocity = CGVector(dx: -hit.direction * 150, dy: -260)
            items[hit.index].isThreat = false
        }
        // 對抗模式的武器有耐久度
        if items[hit.index].maxHitPoints > 0 {
            items[hit.index].hitPoints -= 1
            if items[hit.index].hitPoints <= 0 {
                if items[hit.index].isHeldByFinger { touch = .spent }
                noteWeaponGone()
                emit(.weaponBreak)
                fade(items[hit.index])
                items.remove(at: hit.index)
            }
        }
    }

    /// 火柴人被打中的反應。回傳 false 表示這一下沒有效果（它正在倒地或剛被打過）。
    /// stun 和 force 只在對抗模式有作用，意思和 ChallengeGame.knock 一樣。
    /// makesHitSound 為 false 時不出打中的聲音（炸彈已經有爆炸聲）。
    private func strike(direction: CGFloat, layout: DeskLayout, stun: CGFloat = 1.0, force: Bool = false,
                        realTime: Bool = false, makesHitSound: Bool = true) -> Bool {
        let landed = knockStickman(direction: direction, layout: layout, stun: stun, force: force, realTime: realTime)
        if landed, makesHitSound { emit(.stickmanHit) }
        return landed
    }

    private func knockStickman(direction: CGFloat, layout: DeskLayout, stun: CGFloat, force: Bool,
                               realTime: Bool) -> Bool {
        switch mode {
        case .challenge:
            return game.knock(direction: direction, groundY: layout.groundY, stun: stun, force: force, realTime: realTime)
        case .sandbox:
            if case .flinch = activity { return false }
            if case .drop = activity { return false }
            if stickman.elevation > 4 {
                // 在線上或箱子上被打中：掉下來
                dropToGround(now: now)
                return true
            }
            // 被往後推一小步
            let range = layout.walkRange
            stickman.place(x: min(max(stickman.x + direction * 14, range.lowerBound), range.upperBound))
            stickman.face(direction: -direction)
            activity = .flinch(start: now)
            wanderTarget = nil
            return true
        }
    }

    /// 兩條線段之間的最短距離
    private func segmentDistance(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> CGFloat {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        func pointToSegment(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            let dx = r.x - q.x, dy = r.y - q.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared == 0 ? 0 : min(max(((p.x - q.x) * dx + (p.y - q.y) * dy) / lengthSquared, 0), 1)
            return hypot(p.x - (q.x + dx * t), p.y - (q.y + dy * t))
        }
        let d1 = side(a, b, c), d2 = side(a, b, d), d3 = side(c, d, a), d4 = side(c, d, b)
        if (d1 > 0) != (d2 > 0), (d3 > 0) != (d4 > 0) { return 0 }
        return min(pointToSegment(a, c, d), pointToSegment(b, c, d), pointToSegment(c, a, b), pointToSegment(d, a, b))
    }

    /// 切換模式：清掉桌面上的物件，火柴人回到 dock 上
    func setMode(_ newMode: Mode, layout: DeskLayout) {
        guard newMode != mode else { return }
        // 離開的是打到結束的一場（不是教學關，也不是玩到一半）。game.stop() 會清掉這些，先記下來。
        let finishedGame = mode == .challenge && game.phase == .over && !game.isTutorial
        if mode == .sandbox {
            // 沙盒裡的東西先收起來，回來時原樣放回去
            saveSandbox()
            sandboxStash = items
        }
        mode = newMode
        items = []
        selection = nil
        pressCandidate = nil
        panel = nil
        pendingPress = nil
        pressDeadline = .distantFuture
        clearArmedUntil = .distantPast
        shots = []
        blasts = []
        fadingStrokes = []
        cancelPause()
        clearNotices()
        stickman.isHoldingSword = false
        stickman.setAction(.none)
        // 坐著、睡著或搖頭到一半也一樣結束
        activity = .wander
        wanderTarget = nil
        lineSide = 0
        trip = nil
        headShakeStart = .distantPast
        // dock 的晃動只在沙盒裡更新，切換時歸零，免得停在歪的位置
        dockShakeAmounts = dockShakeAmounts.map { _ in 0 }
        dockShakes = dockShakes.map { _ in 0 }
        let range = layout.walkRange
        let x = min(max(stickman.x, range.lowerBound), range.upperBound)
        stickman.place(x: x)
        switch newMode {
        case .challenge:
            beginGame(layout: layout)
        case .sandbox:
            game.stop()
            items = sandboxStash
            sandboxStash = []
            stickman.anger = 0
            restUntil = now.addingTimeInterval(0.6)
            if finishedGame { activity = .makeUp(start: now, cheering: game.isNewRecord) }
        }
    }

    /// 開始一局對抗。教學還沒做過就先進教學關。
    private func beginGame(layout: DeskLayout) {
        items = []
        shots = []
        blasts = []
        clearNotices()
        let feet = CGPoint(x: stickman.x, y: layout.groundY)
        if game.tips.isTutorialDone {
            game.start(feet: feet)
        } else {
            game.startTutorial(feet: feet)
        }
    }

    private func isInUse(_ id: UUID) -> Bool {
        switch activity {
        case .kick(let item, _, _), .push(let item, _), .hopOn(let item, _, _), .onTop(let item, _):
            return item == id
        case .wander, .approach, .hopOff, .flinch, .toLine, .mountLine, .onLine, .lineJump, .restOnLine, .drop,
             .toIcon, .pressIcon, .leaveIcon, .backToLine, .sit, .greet, .sleep, .wake, .makeUp:
            return false
        }
    }

    // MARK: 每格更新

    func update(now: Date, layout: DeskLayout) {
        // 限制單格時間，App 從背景回來時不會一次跳很遠
        let dt = CGFloat(min(now.timeIntervalSince(lastUpdate ?? now), 0.05))
        lastUpdate = now
        self.now = now
        self.layout = layout

        let range = layout.walkRange
        if !isPlaced {
            stickman.place(x: range.lowerBound + 36)
            isPlaced = true
            restoreSandbox(layout: layout)
            if !game.tips.isWelcomeDone, mode == .sandbox { startWelcome(layout: layout, atLaunch: true) }
        }
        // 放在暫停和對抗模式的提早結束之前：任何模式都要記下時間
        stepAwayClock(now: now, layout: layout)

        fadingStrokes.removeAll { now.timeIntervalSince($0.start) > FadingStroke.duration }
        blasts.removeAll { now.timeIntervalSince($0.start) > Blast.duration }
        ripples.removeAll { now.timeIntervalSince($0.start) > Ripple.duration }
        stepBanner()

        if welcome != nil {
            // 開場中：火柴人照開場的安排站著，物件和火柴人平常的動作都停著
            stepWelcome(dt: dt, layout: layout)
            let next = welcome?.reveal(now: now) ?? .shown
            if next != reveal { reveal = next }
            if let closing = panel?.closing, now.timeIntervalSince(closing) >= IconPanel.closeTime { panel = nil }
            ringOpacity = 0
            stickman.finishFrame(dt: dt)
            return
        }

        if isPaused {
            // 時間暫停：物件、子彈、火柴人和對抗的計時都不前進，只有倒數照真實時間走
            pauseRemaining -= dt
            if pauseRemaining <= 0 {
                finishPause()
            } else {
                let seconds = Int(pauseRemaining.rounded(.up))
                if seconds != pauseSecondsLeft { pauseSecondsLeft = seconds }
            }
            ringOpacity = 0
            return
        }

        if let candidate = pressCandidate, fingerDown, now.timeIntervalSince(candidate.start) >= Self.longPressDelay {
            beginSelection(candidate)
        }
        if let selection, !items.contains(where: { $0.id == selection.id }) {
            self.selection = nil
        } else if let closing = selection?.closing, now.timeIntervalSince(closing) >= Self.selectionCloseTime {
            selection = nil
        }

        moveHeldItem(dt: dt, now: now)
        fireHeldGun(dt: dt)
        let walls = layout.dockFrame.minX...layout.dockFrame.maxX
        for index in items.indices {
            // 落地的物件只能待在 dock 上緣平的部分
            items[index].step(dt: dt, groundY: layout.groundY, walls: walls,
                              floor: layout.floorRange, cornerHeight: layout.dockCurveInset,
                              surfaces: mode == .sandbox ? itemSurfaces : [])
        }
        for index in items.indices where items[index].keepGripDown() {
            // 筆跡上下翻了，抓握點也要跟著翻，槍才不會跳一下
            if case .finger(let grab) = items[index].holder {
                items[index].holder = .finger(grab: CGPoint(x: grab.x, y: -grab.y))
            }
        }
        checkHits(dt: dt, layout: layout)
        stepBombs(layout: layout)
        stepShots(dt: dt, layout: layout)

        if mode == .challenge {
            game.update(dt: dt, stickman: stickman, items: &items, layout: layout)
            for points in game.brokenStrokes {
                fadingStrokes.append(FadingStroke(points: points, start: now))
            }
            game.brokenStrokes = []
            for notice in game.notices {
                switch notice {
                case .tip(let text):
                    showBanner(text)
                case .batteryPulse:
                    ripples.append(Ripple(center: layout.batteryCenter, start: now, reach: 30, isWarning: false))
                }
            }
            game.notices = []
            for sound in game.sounds { emit(sound) }
            game.sounds = []
            // 一場打到結束時記一次場數和秒數。教學關不算。
            if game.phase != .over {
                gameCounted = false
            } else if !gameCounted {
                gameCounted = true
                if !game.isTutorial { stats.recordGame(seconds: game.lastScore) }
            }
            ringOpacity = 0
            stickman.finishFrame(dt: dt)
            return
        }

        game.updateIdle(dt: dt)
        stepDockShakes(dt: dt)
        if let closing = panel?.closing, now.timeIntervalSince(closing) >= IconPanel.closeTime { panel = nil }
        if let slot = pendingPress, now > pressDeadline { openPanel(slot) }

        let isWatchingFinger = fingerDown || now < watchFingerUntil
        if isWatchingFinger { stickman.watch(fingerPoint) }
        var isDrawing = false
        if case .drawing = touch { isDrawing = true }
        // 按在畫好的東西上時不顯示，長按成立時那一筆會放大
        let showRing = fingerDown && isDrawing && liveStrokeLength < StrokeClassifier.minimumLength && pressCandidate == nil
        ringOpacity += ((showRing ? 1 : 0) - ringOpacity) * min(1, 10 * dt)

        updateActivity(now: now, dt: dt, range: range, floor: layout.floorRange, isWatchingFinger: isWatchingFinger)
        if isShakingHead, canShakeHead {
            // 點了沒作用的 icon：原本的動作停著（看手指的規則），轉過去看著它搖頭
            stickman.face(toward: headShakeTarget.x)
            stickman.watch(headShakeTarget)
            stickman.setAction(.headShake(time: CGFloat(now.timeIntervalSince(headShakeStart))))
        }

        stickman.finishFrame(dt: dt)
    }

    private func updateActivity(now: Date, dt: CGFloat, range: ClosedRange<CGFloat>, floor: ClosedRange<CGFloat>,
                                isWatchingFinger: Bool) {
        switch activity {
        case .wander:
            stickman.setAction(.none)
            if let slot = pendingPress {
                pressFromGround(slot)
            } else if let panel, panel.closing == nil, let layout {
                // 面板開著：站著看它
                let frame = panelFrame(for: panel.feature, layout: layout)
                stickman.face(toward: frame.midX)
                stickman.watch(CGPoint(x: frame.midX, y: frame.midY))
                wanderTarget = nil
                restUntil = max(restUntil, now.addingTimeInterval(0.6))
            } else if isWatchingFinger {
                stickman.face(toward: fingerPoint.x)
                wanderTarget = nil
                restUntil = max(restUntil, now.addingTimeInterval(0.4))
            } else if let target = newestActionableItem() {
                if case .ink = target.shape {
                    activity = .toLine(item: target.id)
                } else {
                    activity = .approach(item: target.id)
                }
            } else if now >= restUntil {
                if wanderTarget == nil {
                    // 有時不亂走，回去玩已經玩過的東西
                    if Double.random(in: 0..<1) < revisitChance, revisitSomething() { return }
                    wanderTarget = nextWanderTarget(in: range)
                }
                if stickman.walk(toward: wanderTarget ?? stickman.x, dt: dt) {
                    wanderTarget = nil
                    restUntil = now.addingTimeInterval(.random(in: 1.0...2.8))
                }
            }

        case .approach(let id):
            stickman.setAction(.none)
            // 有更新的物件就改去找那一個
            guard let item = newestActionableItem(), item.id == id else {
                activity = .wander
                return
            }
            if isWatchingFinger {
                stickman.face(toward: fingerPoint.x)
                return
            }
            guard item.isResting else {
                // 東西還在掉落或滾動：站著看它
                stickman.face(toward: item.position.x)
                stickman.watch(item.position)
                return
            }
            // 站在物件靠自己這一側；那一側超出可走範圍就換另一側
            let side: CGFloat = stickman.x <= item.position.x ? -1 : 1
            var standX = item.position.x + side * item.standOffset
            if !range.contains(standX) { standX = item.position.x - side * item.standOffset }
            standX = min(max(standX, range.lowerBound), range.upperBound)

            if stickman.walk(toward: standX, dt: dt) {
                stickman.face(toward: item.position.x)
                begin(item, now: now)
            }

        case .kick(let id, let start, let didHit):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return finish(now: now) }
            let progress = CGFloat(now.timeIntervalSince(start) / 0.6)
            if progress >= 0.45, !didHit {
                // 腳踢到球的瞬間給球速度
                items[index].velocity = CGVector(dx: stickman.facing * .random(in: 220...340),
                                                 dy: -.random(in: 320...440))
                items[index].isResting = false
                items[index].isThreat = false
                items[index].kickCount += 1
                if items[index].kickCount >= maxKicks { items[index].isDone = true }
                activity = .kick(item: id, start: start, didHit: true)
            }
            if progress >= 1 {
                finish(now: now, rest: 0.3)
            } else {
                stickman.setAction(.kick(progress: progress))
            }

        case .push(let id, let start):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return finish(now: now) }
            let item = items[index]
            let direction = stickman.facing
            let nextX = stickman.x + direction * 30 * dt
            let nextBoxX = nextX + direction * item.standOffset
            let boxFits = nextBoxX - item.halfWidth >= floor.lowerBound
                && nextBoxX + item.halfWidth <= floor.upperBound
            if now.timeIntervalSince(start) > 2.2 || !boxFits {
                activity = .hopOn(item: id, start: now, fromX: stickman.x)
            } else {
                stickman.setAction(.push)
                _ = stickman.walk(toward: stickman.x + direction * 100, speed: 30, dt: dt)
                items[index].position.x = stickman.x + direction * item.standOffset
            }

        case .hopOn(let id, let start, let fromX):
            guard let item = items.first(where: { $0.id == id }) else { return finish(now: now) }
            let progress = CGFloat(now.timeIntervalSince(start) / 0.5)
            let height = item.halfHeight * 2
            if progress >= 1 {
                stickman.place(x: item.position.x, elevation: height)
                activity = .onTop(item: id, start: now)
            } else {
                let t = smoothstep(0, 1, progress)
                stickman.setAction(.jump(progress: progress))
                stickman.place(x: lerp(fromX, item.position.x, t),
                               elevation: lerp(0, height, t) + 16 * sin(progress * .pi))
            }

        case .onTop(let id, let start):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return dropToGround(now: now) }
            let item = items[index]
            if let slot = pendingPress { return pressFromPerch(slot, range: range) }
            let elapsed = now.timeIntervalSince(start)
            stickman.setAction(.cheer(time: CGFloat(elapsed)))
            if isWatchingFinger { stickman.face(toward: fingerPoint.x) }
            if elapsed > 2.6 {
                items[index].isDone = true
                // 往面對的方向跳下來；那邊超出範圍就往另一邊
                var direction = stickman.facing
                var toX = item.position.x + direction * (item.halfWidth + 16)
                if !range.contains(toX) {
                    direction = -direction
                    toX = item.position.x + direction * (item.halfWidth + 16)
                }
                stickman.face(direction: direction)
                activity = .hopOff(start: now, fromX: item.position.x,
                                   toX: min(max(toX, range.lowerBound), range.upperBound),
                                   height: item.halfHeight * 2)
            }

        case .flinch(let start):
            let elapsed = CGFloat(now.timeIntervalSince(start))
            stickman.setAction(elapsed < 0.25 ? .fall(time: elapsed) : .stunned)
            if elapsed > 1.0 { finish(now: now, rest: 0.4) }

        case .toLine(let id):
            stickman.setAction(.none)
            if trip?.item != id, let route = lineMap?.tripUp(to: id) {
                trip = LineTrip(item: id, route: route, returning: false)
            }
            guard let trip, trip.item == id, items.contains(where: { $0.id == id }) else {
                // 上不去的線不再去找它
                if let index = items.firstIndex(where: { $0.id == id }) { items[index].isDone = true }
                self.trip = nil
                return finish(now: now)
            }
            if isWatchingFinger {
                stickman.face(toward: fingerPoint.x)
                return
            }
            let entry = trip.route.groundPoint
            let needsHop = trip.route.groundElevation > 8
            // 要跳的話站在入口旁邊，不用跳就直接走到入口
            let side: CGFloat = stickman.x <= entry.x ? -1 : 1
            let standX = min(max(entry.x + (needsHop ? side * 14 : 0), range.lowerBound), range.upperBound)
            if stickman.walk(toward: standX, dt: dt) {
                stickman.face(toward: entry.x)
                if needsHop {
                    activity = .mountLine(start: now, fromX: stickman.x)
                } else {
                    beginLeg(0, now: now, range: range)
                }
            }

        case .mountLine(let start, let fromX):
            guard let trip else { return dropToGround(now: now) }
            let entry = trip.route.groundPoint
            let progress = CGFloat(now.timeIntervalSince(start) / 0.45)
            if progress >= 1 {
                stickman.place(x: entry.x, elevation: trip.route.groundElevation)
                beginLeg(0, now: now, range: range)
            } else {
                let t = smoothstep(0, 1, progress)
                stickman.setAction(.jump(progress: progress))
                stickman.place(x: lerp(fromX, entry.x, t),
                               elevation: lerp(0, trip.route.groundElevation, t) + 14 * sin(progress * .pi))
            }

        case .onLine(let leg, var distance):
            guard let trip, let map = lineMap, let groundY = layout?.groundY, trip.route.legs.indices.contains(leg),
                  case .along(let line, _, let target) = trip.route.legs[leg], map.paths.indices.contains(line)
            else { return dropToGround(now: now) }
            if let slot = pendingPress, !trip.forPress, let node = map.node(line: line, distance: distance) {
                // 在線上時玩家點了 icon：從這裡改去碰它
                return pressFromLine(slot, node: node)
            }
            let path = map.paths[line]
            let steep = path.steepness(at: distance)
            let heading: CGFloat = target >= distance ? 1 : -1
            if !isWatchingFinger {
                let speed = lerp(lineWalkSpeed, lineClimbSpeed, steep) * (trip.forPress ? 1.5 : 1)
                let step = speed * dt
                distance = abs(target - distance) <= step ? target : distance + heading * step
                if steep < 0.5 { stickman.stride(speed: speed, dt: dt) }
            }
            // 線接近垂直時維持原本面對的方向
            let direction = path.direction(at: distance)
            if abs(direction.dx) > 0.3 { stickman.face(direction: direction.dx * heading) }
            let phase = distance / 9
            stickman.setAction(steep >= 0.5 ? .climb(phase: phase) : .none)
            // 陡的地方身體站在線的後面；轉身時慢慢換到另一側，不要瞬間跳過去
            lineSide += (-stickman.facing * steep * 11 - lineSide) * min(1, 8 * dt)
            let point = path.point(at: distance)
            stickman.place(x: point.x + lineSide, elevation: max(0, groundY - point.y))

            if distance != target {
                activity = .onLine(leg: leg, distance: distance)
            } else {
                beginLeg(leg + 1, now: now, range: range, hanging: steep >= 0.5, phase: phase)
            }

        case .lineJump(let leg, let start, let from):
            guard let trip, let groundY = layout?.groundY, trip.route.legs.indices.contains(leg),
                  case .jump(_, let to) = trip.route.legs[leg] else { return dropToGround(now: now) }
            let distance = hypot(to.x - from.x, to.y - from.y)
            // 兩條線交叉的地方只是跨過去，距離越遠跳得越久、越高
            let duration = 0.14 + Double(distance) / 170
            let progress = CGFloat(now.timeIntervalSince(start) / duration)
            stickman.face(toward: to.x)
            if progress >= 1 {
                stickman.place(x: to.x, elevation: max(0, groundY - to.y))
                beginLeg(leg + 1, now: now, range: range)
            } else {
                let t = smoothstep(0, 1, progress)
                if distance > 10 { stickman.setAction(.jump(progress: progress)) }
                stickman.place(x: lerp(from.x, to.x, t),
                               elevation: max(0, groundY - lerp(from.y, to.y, t)) + min(20, distance * 0.35) * sin(progress * .pi))
            }

        case .restOnLine(let start, let hanging, let phase):
            guard let current = trip, let map = lineMap, tripAnchorExists(current.item)
            else { return dropToGround(now: now) }
            if let slot = pendingPress, !current.forPress {
                return pressFromLine(slot, node: current.route.end)
            }
            // 終點在 icon 上：歡呼完坐下來，多待一會兒
            let onIcon = !hanging && !current.returning && map.isPlatform(node: current.route.end)
            var elapsed = now.timeIntervalSince(start)
            if let panel, panel.closing == nil, let layout, !hanging {
                let frame = panelFrame(for: panel.feature, layout: layout)
                stickman.face(toward: frame.midX)
                stickman.watch(CGPoint(x: frame.midX, y: frame.midY))
                if onIcon {
                    // 在 icon 上：照平常的順序坐下，坐著看面板，關掉之後才站起來
                    if elapsed >= Self.iconStandUpAt - 0.05 {
                        elapsed = Self.iconSitDoneAt
                        activity = .restOnLine(start: now.addingTimeInterval(-elapsed), hanging: false, phase: phase)
                    }
                } else {
                    // 面板開著：站在線上看它，關掉之後才下去
                    stickman.setAction(.none)
                    activity = .restOnLine(start: now.addingTimeInterval(-1.4), hanging: false, phase: phase)
                    return
                }
            }
            if hanging {
                // 停在陡的地方：抓著線不動
                stickman.setAction(.climb(phase: phase))
            } else if elapsed < 1.4 {
                stickman.setAction(.cheer(time: CGFloat(elapsed)))
            } else if onIcon {
                // 坐下、坐著、最後站起來再走
                if elapsed < Self.iconSitDoneAt {
                    stickman.setAction(.sitDown(time: CGFloat(elapsed - Double(StickmanAction.cheerDuration))))
                } else if elapsed < Self.iconStandUpAt {
                    stickman.setAction(.sit(time: CGFloat(elapsed - Self.iconSitDoneAt)))
                } else {
                    stickman.setAction(.standUp(time: CGFloat(elapsed - Self.iconStandUpAt)))
                }
            } else {
                stickman.setAction(.none)
                if isWatchingFinger { stickman.face(toward: fingerPoint.x) }
            }
            if elapsed > (onIcon ? Self.iconSitUntil : 2.8) {
                if let index = items.firstIndex(where: { $0.id == current.item }) { items[index].isDone = true }
                // 下來的路線另外算：往下可以跳得比往上多，不一定原路回去
                guard let down = map.tripDown(from: current.route.end) else {
                    // 上來的線被刪了，沒路下去：站得住的話自己跳下去
                    guard !hanging, map.canStand(node: current.route.end) else { return dropToGround(now: now) }
                    trip = nil
                    lineSide = 0
                    let toX = min(max(stickman.x + stickman.facing * 30, range.lowerBound), range.upperBound)
                    activity = .leaveIcon(start: now, height: stickman.elevation, fromX: stickman.x, toX: toX)
                    return
                }
                trip = LineTrip(item: current.item, route: down, returning: true)
                beginLeg(0, now: now, range: range)
            }

        case .toIcon(let slot):
            stickman.setAction(.none)
            guard pendingPress == slot, let layout else { return finish(now: now) }
            let frame = layout.iconFrame(slot: slot)
            let standX = min(max(frame.midX, range.lowerBound), range.upperBound)
            if abs(stickman.x - standX) <= pressRunUp
                || stickman.walk(toward: standX, speed: StickmanModel.walkSpeed * 1.8, dt: dt) {
                stickman.face(toward: frame.midX)
                activity = .pressIcon(slot: slot, start: now, from: CGPoint(x: stickman.x, y: stickman.elevation))
            }

        case .pressIcon(let slot, let start, let from):
            guard let layout else { return dropToGround(now: now) }
            let frame = layout.iconFrame(slot: slot)
            let touch = pressTouch(from: from, icon: frame, groundY: layout.groundY)
            let distance = hypot(touch.feet.x - from.x, touch.feet.y - from.y)
            // 踢的動作要有時間抬腳，所以從旁邊踢至少 0.27 秒
            let duration = max(touch.kind == .side ? 0.27 : 0, 0.16 + Double(distance) / 620)
            let progress = CGFloat(now.timeIntervalSince(start) / duration)
            if abs(frame.midX - stickman.x) > 2 { stickman.face(toward: frame.midX) }
            if progress < 1 {
                let eased = smoothstep(0, 1, progress)
                let arc = min(18, distance * 0.3) * sin(progress * .pi)
                switch touch.kind {
                case .below:
                    // 往上頂：越接近最高點越慢
                    stickman.setAction(.jump(progress: progress * 0.5))
                    stickman.place(x: lerp(from.x, touch.feet.x, progress),
                                   elevation: max(0, lerp(from.y, touch.feet.y, 1 - (1 - progress) * (1 - progress))))
                case .side:
                    // 邊過去邊抬腳，到的那一刻剛好踢到
                    stickman.setAction(.kick(progress: 0.45 * progress))
                    stickman.place(x: lerp(from.x, touch.feet.x, eased),
                                   elevation: max(0, lerp(from.y, touch.feet.y, eased) + arc))
                case .above:
                    stickman.setAction(.jump(progress: progress))
                    stickman.place(x: lerp(from.x, touch.feet.x, eased),
                                   elevation: max(0, lerp(from.y, touch.feet.y, eased) + arc))
                }
                return
            }
            stickman.place(x: touch.feet.x, elevation: max(0, touch.feet.y))
            hitIcon(slot)
            if trip?.press != nil {
                activity = .backToLine(start: now, from: touch.feet, kind: touch.kind)
            } else {
                activity = .leaveIcon(start: now, height: max(0, touch.feet.y), fromX: touch.feet.x,
                                      toX: min(max(touch.feet.x, range.lowerBound), range.upperBound))
            }

        case .backToLine(let start, let from, let kind):
            guard let current = trip, let map = lineMap, let groundY = layout?.groundY,
                  tripAnchorExists(current.item) else { return dropToGround(now: now) }
            let home = map.point(of: current.route.end)
            let to = CGPoint(x: home.x, y: max(0, groundY - home.y))
            let distance = hypot(to.x - from.x, to.y - from.y)
            let duration = max(kind == .side ? 0.33 : 0.12, 0.16 + Double(distance) / 620)
            // 從下面頂完，在最高點停一下才落回去
            let elapsed = now.timeIntervalSince(start) - (kind == .below ? 0.1 : 0)
            let progress = CGFloat(max(0, elapsed) / duration)
            if progress < 1 {
                let eased = smoothstep(0, 1, progress)
                switch kind {
                case .below:
                    stickman.setAction(.jump(progress: 0.5 + 0.5 * progress))
                    stickman.place(x: lerp(from.x, to.x, progress), elevation: lerp(from.y, to.y, progress * progress))
                case .side:
                    stickman.setAction(.kick(progress: 0.45 + 0.55 * progress))
                    stickman.place(x: lerp(from.x, to.x, eased),
                                   elevation: lerp(from.y, to.y, eased) + min(18, distance * 0.3) * sin(progress * .pi))
                case .above:
                    stickman.setAction(.jump(progress: progress))
                    stickman.place(x: lerp(from.x, to.x, eased),
                                   elevation: lerp(from.y, to.y, eased) + min(18, distance * 0.3) * sin(progress * .pi))
                }
            } else {
                // 回到線上：這條路線到這裡結束，之後照平常的方式走下去
                stickman.place(x: to.x, elevation: to.y)
                trip?.press = nil
                trip?.forPress = false
                activity = .restOnLine(start: now, hanging: false, phase: 0)
            }

        case .leaveIcon(let start, let height, let fromX, let toX):
            // 在最高點停一下再往下掉
            let elapsed = max(0, CGFloat(now.timeIntervalSince(start)) - 0.12)
            let gravity: CGFloat = 620
            let remaining = height - gravity * elapsed * elapsed
            if remaining > 0 {
                let part = elapsed / max(sqrt(height / gravity), 0.01)
                stickman.setAction(.jump(progress: 0.5 + 0.5 * min(1, part)))
                stickman.place(x: lerp(fromX, toX, smoothstep(0, 1, part)), elevation: remaining)
            } else {
                stickman.place(x: toX)
                finish(now: now, rest: 0.4)
            }

        case .drop(let start, let height):
            let elapsed = CGFloat(now.timeIntervalSince(start))
            let remaining = height - 450 * elapsed * elapsed
            if remaining > 0 {
                stickman.setAction(.fall(time: elapsed))
                stickman.place(x: stickman.x, elevation: remaining)
            } else {
                stickman.place(x: min(max(stickman.x, range.lowerBound), range.upperBound))
                if height > 30 {
                    // 摔得比較高：蹲一下再站起來
                    activity = .flinch(start: now.addingTimeInterval(-0.25))
                } else {
                    finish(now: now, rest: 0.3)
                }
            }

        case .hopOff(let start, let fromX, let toX, let height):
            let progress = CGFloat(now.timeIntervalSince(start) / 0.45)
            if progress >= 1 {
                stickman.place(x: toX)
                finish(now: now, rest: 0.6)
            } else {
                let t = smoothstep(0, 1, progress)
                stickman.setAction(.jump(progress: progress))
                stickman.place(x: lerp(fromX, toX, t),
                               elevation: lerp(height, 0, t) + 12 * sin(progress * .pi))
            }

        case .sit(let start, let node):
            // 坐的那條線不見了：掉下來
            if node != nil, !isOnTripLine { return dropToGround(now: now) }
            let elapsed = now.timeIntervalSince(start)
            stickman.setAction(.sit(time: CGFloat(elapsed)))
            if elapsed >= noticeDelay {
                activity = .greet(start: now, node: node, fromSitting: true)
            }

        case .greet(let start, let node, let fromSitting):
            if node != nil, !isOnTripLine { return dropToGround(now: now) }
            let elapsed = now.timeIntervalSince(start)
            stickman.setAction(.wave(time: CGFloat(elapsed), fromSitting: fromSitting))
            if elapsed >= greetDuration {
                stickman.setAction(.none)
                if node != nil {
                    // 揮完手照平常停在線上的流程，停一下之後沿著線走回地面
                    activity = .restOnLine(start: now.addingTimeInterval(-restAfterGreet), hanging: false, phase: 0)
                } else {
                    finish(now: now, rest: 0.4)
                }
            }

        case .sleep(let start):
            let elapsed = now.timeIntervalSince(start)
            stickman.setAction(.sleep(time: CGFloat(elapsed)))
            if elapsed >= sleepTimeout { activity = .wake(start: now) }

        case .wake(let start):
            let elapsed = now.timeIntervalSince(start)
            stickman.setAction(.wake(time: CGFloat(elapsed)))
            if elapsed >= TimeInterval(StickmanAction.wakeDuration) {
                activity = .greet(start: now, node: nil, fromSitting: false)
            }

        case .makeUp(let start, let cheering):
            let elapsed = now.timeIntervalSince(start)
            guard elapsed < Self.makeUpDuration else { return finish(now: now, rest: 0.4) }
            stickman.setAction(cheering ? .cheer(time: CGFloat(elapsed)) : .wave(time: CGFloat(elapsed), fromSitting: false))
            // 看著自己頭的位置，眼睛就在臉的正中間，像是看著螢幕外的玩家。
            // 結束前先停，手放下的時候才不會去指那個位置。
            if elapsed < Self.makeUpDuration - 0.2, let layout {
                stickman.watch(stickman.skeleton(groundY: layout.groundY).head)
            }
        }
    }

    /// 火柴人坐著的那條線還在
    private var isOnTripLine: Bool {
        guard let trip else { return false }
        return tripAnchorExists(trip.item)
    }

    /// 走到物件旁邊之後，依物件種類開始對應的動作
    private func begin(_ item: DeskItem, now: Date) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        switch item.shape {
        case .ball:
            activity = .kick(item: item.id, start: now, didHit: false)
        case .box:
            activity = .push(item: item.id, start: now)
        case .sword, .gun, .ink, .barrier:
            items[index].isDone = true
            activity = .wander
        }
    }

    /// 開始走路線的第 leg 段。已經沒有下一段時：上去的路線是到了目的地，下來的路線是回到地面。
    /// hanging 和 phase 是剛走完的那一段最後的姿勢，停在目的地時沿用。
    private func beginLeg(_ leg: Int, now: Date, range: ClosedRange<CGFloat>, hanging: Bool = false, phase: CGFloat = 0) {
        guard let trip else { return dropToGround(now: now) }
        if leg < trip.route.legs.count {
            switch trip.route.legs[leg] {
            case .along(_, let from, _):
                activity = .onLine(leg: leg, distance: from)
            case .jump:
                // 從現在站的位置起跳，不是從線上的點，才不會先瞬間移動
                lineSide = 0
                let groundY = layout?.groundY ?? 0
                activity = .lineJump(leg: leg, start: now,
                                     from: CGPoint(x: stickman.x, y: groundY - stickman.elevation))
            }
        } else if let slot = trip.press {
            // 走到離 icon 最近的地方了：從這裡去碰它
            lineSide = 0
            activity = .pressIcon(slot: slot, start: now, from: CGPoint(x: stickman.x, y: stickman.elevation))
        } else if !trip.returning {
            activity = .restOnLine(start: now, hanging: hanging, phase: phase)
        } else {
            // 回到和地面相接的地方：比較高就跳下來，否則直接走下來
            self.trip = nil
            lineSide = 0
            if trip.stranded, stickman.elevation > 8 {
                // 下去的路被刪掉了：從這裡跳回地面
                let toX = min(max(stickman.x + stickman.facing * 30, range.lowerBound), range.upperBound)
                activity = .leaveIcon(start: now, height: stickman.elevation, fromX: stickman.x, toX: toX)
            } else if stickman.elevation > 8 {
                var toX = stickman.x + stickman.facing * 16
                if !range.contains(toX) { toX = stickman.x - stickman.facing * 16 }
                activity = .hopOff(start: now, fromX: stickman.x,
                                   toX: min(max(toX, range.lowerBound), range.upperBound),
                                   height: stickman.elevation)
            } else {
                finish(now: now, rest: 0.5)
            }
        }
    }

    /// 結束目前的動作，回到隨機走動
    private func finish(now: Date, rest: TimeInterval = 0) {
        stickman.setAction(.none)
        stickman.place(x: stickman.x)
        activity = .wander
        wanderTarget = nil
        restUntil = now.addingTimeInterval(rest)
    }

    private func newestActionableItem() -> DeskItem? {
        items.last(where: { $0.isActionable && !isUpOnLine($0) })
    }

    /// 球或箱子停在線上（不在地面）。火柴人只在地面玩球和箱子，停在線上的不去找。
    private func isUpOnLine(_ item: DeskItem) -> Bool {
        guard let layout else { return false }
        switch item.shape {
        case .ball, .box: return item.isResting && item.heightAboveGround(groundY: layout.groundY) > 2
        case .sword, .gun, .ink, .barrier: return false
        }
    }

    /// 隨機挑一樣已經玩過的東西，當成還沒玩過。回傳 false 表示沒有東西可以玩。
    private func revisitSomething() -> Bool {
        let candidates = items.indices.filter { index in
            let item = items[index]
            guard item.isDone, item.holder == .none, item.isResting else { return false }
            switch item.shape {
            case .ink: return reachableLines.contains(item.id)
            case .ball, .box: return !isUpOnLine(item)
            case .sword, .gun, .barrier: return false
            }
        }
        guard let index = candidates.randomElement() else { return false }
        items[index].isDone = false
        // 球再踢兩下
        items[index].kickCount = max(0, maxKicks - 2)
        return true
    }

    /// 選下一個目的地，離現在的位置至少 70 點
    private func nextWanderTarget(in range: ClosedRange<CGFloat>) -> CGFloat {
        for _ in 0..<8 {
            let candidate = CGFloat.random(in: range)
            if abs(candidate - stickman.x) >= 70 { return candidate }
        }
        let middle = (range.lowerBound + range.upperBound) / 2
        return stickman.x < middle ? range.upperBound : range.lowerBound
    }
}
