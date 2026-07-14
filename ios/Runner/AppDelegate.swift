import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    // 防御性补齐：iOS 同样使用 Metal 后端，graceful 退出时若残留 GPU 资源集，
    // 静态析构会命中与 macOS 相同的 GGML_ASSERT 崩溃。iOS 多因用户上滑杀进程被
    // 系统 SIGKILL（不执行静态析构、不触发本回调），此处仅在 graceful 路径尽力通知。
    // 无法保证 Dart 在进程 terminate 前完成 dispose（iOS 无 terminateLater 机制）。
    if let messenger = self.flutterEngine?.binaryMessenger {
      let channel = FlutterMethodChannel(name: "nebula/lifecycle", binaryMessenger: messenger)
      channel.invokeMethod("requestTerminateCleanup", arguments: nil)
    }
    super.applicationWillTerminate(application)
  }
}
