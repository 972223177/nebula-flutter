import Cocoa
import FlutterMacOS

/// Nebula 品牌色（与 AppTheme._seedColor #4A90D9 一致）
private let nebulaBrandColor = NSColor(
  red: 0x4A / 0xFF,
  green: 0x90 / 0xFF,
  blue: 0xD9 / 0xFF,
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
