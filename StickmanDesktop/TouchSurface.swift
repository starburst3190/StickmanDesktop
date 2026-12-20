#if canImport(UIKit)
import SwiftUI
import UIKit

/// 蓋在整個畫面最上面、直接收 UIKit 觸控的透明層。
/// SwiftUI 的 DragGesture 在手機上，手指按住不動時要約 0.8 秒才回報按下（模擬器上沒有這個延遲），
/// 長按會因此慢很多；UIKit 的 touchesBegan 一按下就會收到。
/// 只追第一根手指，其他手指不理。
struct TouchSurface: UIViewRepresentable {
    /// 手指按下或移動：位置（這一層左上角為原點）和觸控事件發生的時間（從開機算起）
    var moved: (CGPoint, TimeInterval) -> Void
    /// 手指放開，或被系統取消
    var lifted: () -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false
        view.moved = moved
        view.lifted = lifted
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.moved = moved
        view.lifted = lifted
    }

    final class TouchView: UIView {
        var moved: ((CGPoint, TimeInterval) -> Void)?
        var lifted: (() -> Void)?
        /// 正在追的那根手指
        private weak var tracked: UITouch?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard tracked == nil, let touch = touches.first else { return }
            tracked = touch
            moved?(touch.location(in: self), touch.timestamp)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = tracked, touches.contains(touch) else { return }
            // 和原本的 DragGesture 一樣，每次只交出最新的位置
            moved?(touch.location(in: self), touch.timestamp)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            finish(touches)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            finish(touches)
        }

        private func finish(_ touches: Set<UITouch>) {
            guard let touch = tracked, touches.contains(touch) else { return }
            tracked = nil
            lifted?()
        }
    }
}
#endif
