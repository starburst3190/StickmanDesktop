# 破格火柴人 StickmanDesktop

用 SwiftUI 做的 iPhone App。畫面是一個手機桌面，上面住著一個火柴人。你可以在桌面上畫東西給它玩，也可以切到對抗模式，守住桌面上的 icon 不被它打爆。

<img src="docs/playground.png" width="300" alt="破格火柴人的遊樂場：火柴人走上畫出來的樓梯">

## 由來

小時候常在遊戲天堂這類 Flash 遊戲平台玩小品遊戲，其中不少是以火柴人為主角的解謎和動作遊戲。同一段時間 YouTube 剛起飛，動畫師 Alan Becker 畫的火柴人跟動畫師打了起來（Animator vs. Animation），動畫的流暢度在當時很讓人驚豔。

這個 App 在手機桌面上放了一個自己畫的火柴人。App 裡「筆記」icon 的面板寫的就是這段由來，「影片」icon 連到那部動畫。

## 玩法

第一次打開時，畫面上有火柴人的虛線輪廓，用手指描完六筆（頭、身體、兩隻手、兩隻腳），它就會醒來，桌面的 icon 一個一個出現，然後它自我介紹。右上角可以跳過。你描的那六筆會連同日期留在「收藏」面板裡。

底部的按鈕切換兩個模式。

### 遊樂場

- 畫一條線，線會留在桌面上。火柴人從地面走得到的線，它會走上去或爬上去，線和線之間跳得過去的也會跳。
- 畫圓變成球，畫方框變成箱子，可以用手指拖著走或丟出去。球和箱子會落在畫好的線上。
- 長按畫好的東西 0.3 秒可以刪掉；「清空」要按兩下。最多留 60 樣。
- 畫的東西會存檔，關掉 App 再打開還在。
- 離開 5 分鐘以上再打開，它會坐著等你；離開一天以上，它會在 dock 上睡著；離開三天以上，它會在桌布上畫記號算天數。
- 名稱前有藍點的 icon 有功能，點了火柴人會跳過去按開：

| icon | 面板內容 |
|---|---|
| 筆記 | 這個 App 的由來；可以重看開場 |
| 時鐘 | 上次離開了多久；可以假裝離開 1 小時、1 天、7 天來看它的反應 |
| 設定 | 音效開關、音量 |
| 影片 | Animator vs. Animation 的介紹和 YouTube 連結 |
| 收藏 | 你第一次描的火柴人和日期、認識它第幾天、對抗的最佳紀錄、玩過幾場、總共撐了多久、畫過幾筆 |

### 對抗

火柴人會用劍、槍或空手攻擊桌面上的 icon。icon 全被打爆就結束，比的是撐了幾秒。

- 右上角的電池是墨水，畫線會消耗，放著會慢慢回充。
- 畫一筆變成一樣東西：長線擋住它的進攻和子彈，短線是劍，L 形是槍，圓是球，方框是箱子。畫好的東西用手指抓起來揮或丟。
- 打中火柴人會把它擊退，之後 2.5 秒它有藍色護盾，這段時間打它沒用。它沒有血量。
- 武器用幾次會壞，槍的子彈會用完。火柴人會撿你留在地上的武器，你也可以把它的武器打掉、撿來用。
- 每撐過 1 分鐘升一級，火柴人跑得更快、跳得更高。
- 「暫停」可以停住時間 10 秒，用幾筆畫出進階武器：大劍、錘、機槍、炸彈。開局有 1 次，每撐過 2 分鐘再給 1 次。
- 第一次進對抗有教學關，可以略過；結束畫面可以重看教學。
- 打到結束後切回遊樂場，它會對你揮手；破紀錄的那一場是歡呼。

## 音效

畫線、刪除、面板開合、描火柴人、對抗裡的打擊和武器等事件共 28 個音效。可以在「設定」面板關閉或調音量；手機切到靜音時不會出聲。

## 環境

- Xcode 27.3
- iOS 18.0 以上（iPhone，直向）
- Swift 5 模式
- 不需要第三方套件

用 Xcode 開 `StickmanDesktop.xcodeproj`，選 `StickmanDesktop` scheme 執行。裝到實機前，要在 Signing & Capabilities 選自己的開發團隊。長按刪除時的震動只能在實機上確認。

## 專案結構

```
StickmanDesktop/
├─ StickmanDesktopApp.swift, DesktopView.swift   進入點、整個桌面的畫面
├─ DeskWorld.swift       每一格更新的主狀態：觸控、遊樂場、面板、暫停
├─ ChallengeGame.swift   對抗模式的規則：火柴人的進攻、icon、等級、武器
├─ StickmanModel.swift, StickmanPose.swift       火柴人的動作和姿勢（關節角度）
├─ StrokeClassifier.swift, ComplexWeapon.swift   一筆畫的形狀辨識、暫停時的進階武器辨識
├─ DeskItem.swift        由筆畫變成的物件和它的物理
├─ LineMap.swift         畫好的線連成的路線圖，火柴人用它找路
├─ Welcome.swift, Tutorial.swift                 開場描火柴人、教學和一次性的說明
├─ Away.swift, Stats.swift, Sandbox.swift        離開多久的反應、累計紀錄、遊樂場存檔
├─ FirstDrawing.swift    第一次描的那六筆：存檔和在「收藏」面板的顯示
├─ Sound.swift, SoundPlayer.swift                音效事件和播放
├─ TouchSurface.swift    直接收 UIKit 觸控的透明層
├─ DeskLayout.swift, DeskViews.swift, PanelCards.swift, WorldView.swift, AppIcon.swift   版面座標和畫面
└─ Sounds/               28 個 WAV 和來源說明 CREDITS.txt
tools/
└─ make-app-icon.swift   產生 App 圖示的程式
docs/
└─ playground.png        這份 README 用的截圖
```

畫面用 `Canvas` 和 `TimelineView` 畫，沒有圖片素材：桌面的 icon、火柴人和 App 圖示都是程式畫的。所有觸控都從 `TouchSurface` 進到 `DeskWorld`，面板上的開關和滑桿也是自己畫、自己判斷點擊位置。

## 素材與聲明

- 靈感來自 Alan Becker 的動畫 Animator vs. Animation（https://www.youtube.com/watch?v=npTC6b5-yvM ）。App 只連結到該影片，沒有使用它的畫面、角色或聲音。
- 音效：14 個是 Kenney（www.kenney.nl）的 CC0 素材，14 個是程式合成的波形，每個檔案的來源列在 `StickmanDesktop/Sounds/CREDITS.txt`。
- 桌面上的 icon 是自己畫的通用圖案，和任何現有 App 無關。
- 程式碼由 Claude Code（Anthropic）撰寫；題材、玩法設計、測試、文案由作者負責。
