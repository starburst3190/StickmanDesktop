import SwiftUI

/// 整個桌面：桌布、icon、dock、狀態列，以及會動的火柴人和物件
struct DesktopView: View {
    @State private var world = DeskWorld()
    @State private var soundPlayer = SoundPlayer()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { proxy in
            // GeometryReader 留在安全區域內才讀得到 safeAreaInsets，
            // 所以這裡把安全區域加回去得到整個螢幕的大小。
            let insets = proxy.safeAreaInsets
            let layout = DeskLayout(size: CGSize(width: proxy.size.width + insets.leading + insets.trailing,
                                                 height: proxy.size.height + insets.top + insets.bottom),
                                    safeTop: insets.top,
                                    safeBottom: insets.bottom)
            ZStack(alignment: .topLeading) {
                WallpaperView()
                IconGridView(layout: layout, game: world.game, hiddenSlot: world.panel?.slot,
                             dotSlots: world.mode == .sandbox ? Set(DeskWorld.iconFeatures.keys) : [],
                             reveals: world.reveal.grid)
                DockView(layout: layout, icons: AppIcon.dock, shakes: world.dockShakes,
                         reveal: world.reveal.dock, iconReveals: world.reveal.dockIcons)
                StatusBarView(layout: layout, game: world.game,
                              pauseInk: world.isPaused ? world.pauseInk : nil,
                              shake: world.inkOutCount)
                PageDotsView(layout: layout, mode: world.mode, isCollapsed: world.isModeButtonCollapsed,
                             reveal: world.reveal.buttons)
                PauseView(layout: layout, world: world)
                ClearButtonView(layout: layout, world: world)
                WorldView(world: world, layout: layout)
                DeleteButtonView(layout: layout, world: world)
                if !world.isPaused { HintView(layout: layout, game: world.game) }
                GameOverView(layout: layout, game: world.game)
                IconPanelView(layout: layout, world: world)
                WelcomeView(layout: layout, world: world)
                BannerView(layout: layout, world: world)
                // 整個畫面共用一個觸控層：短的是點一下，長的是畫一筆
                TouchSurface(
                    moved: { point, time in
                        world.fingerMoved(to: point, eventTime: Date(timeIntervalSinceReferenceDate: time))
                    },
                    lifted: { world.fingerLifted() }
                )
                .frame(width: layout.size.width, height: layout.size.height)
            }
            .frame(width: layout.size.width, height: layout.size.height)
            .ignoresSafeArea()
        }
        .onAppear {
            world.onSound = { [soundPlayer] sound, gain in soundPlayer.play(sound, gain: gain) }
        }
        // 長按畫好的東西、選取成立時震動一下
        .sensoryFeedback(.impact(weight: .medium), trigger: world.selectionCount)
        // 影片面板的「在 YouTube 看」：交給系統打開（有 YouTube App 就用 App）
        .onChange(of: world.linkToOpen) { _, url in
            guard let url else { return }
            world.linkOpened()
            openURL(url)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                world.appDidBecomeActive()
            } else {
                world.fingerCancelled()
                world.saveSandbox()
                // 記下離開的時間，下次回來時算離開了多久
                world.appWillResignActive(now: .now)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}

#Preview {
    DesktopView()
}
