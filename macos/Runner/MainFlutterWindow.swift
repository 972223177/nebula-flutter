import Cocoa
import FlutterMacOS

/// Nebula 启动期品牌底色 — 极光深紫（与 Android `launch_background_color` /
/// `AppColors.seedDeep` 同源 #1A1545），保证「Android splash -> macOS splash」
/// 视觉一致，并避开 FlutterEngine 首帧前的黑/白闪烁。
private let nebulaBrandColor = NSColor(
  red: 0x1A / 0xFF,
  green: 0x15 / 0xFF,
  blue: 0x45 / 0xFF,
  alpha: 1.0
)

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    // 设置窗口背景色，减少启动时原生窗口的视觉突兀感
    self.backgroundColor = nebulaBrandColor
    self.titlebarAppearsTransparent = true

    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()

    // 在 Flutter 视图之上覆盖品牌色启动层，消除引擎初始化期间的黑屏
    let splashView = NSView(frame: self.contentView?.bounds ?? .zero)
    splashView.wantsLayer = true
    splashView.layer?.backgroundColor = nebulaBrandColor.cgColor
    splashView.autoresizingMask = [.width, .height]
    self.contentView?.addSubview(splashView)

    // 等待 Flutter 首帧渲染后（约 0.3s），淡出启动层
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.25
        splashView.animator().alphaValue = 0
      } completionHandler: {
        splashView.removeFromSuperview()
      }
    }
  }
}
