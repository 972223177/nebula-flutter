import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// 进程退出前的资源清理握手。
  ///
  /// 直接退出会让 llama.cpp 的 Metal 设备全局注册表在静态析构时命中
  /// `GGML_ASSERT([rsets->data count] == 0)` 触发 SIGABRT（上游 llama.cpp#17869）。
  /// 因此先返回 `.terminateLater` 延后终止，通过 MethodChannel(`nebula/lifecycle`)
  /// 通知 Dart 在进程存活期内 dispose 原生 LLM 引擎（释放所有上下文/资源集），
  /// 待 Dart 侧清理 Future 完成后回调 `reply(toApplicationShouldTerminate:)`，
  /// 此时资源集已清空，静态析构不再断言失败，进程干净退出。
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let flutterViewController = NSApp.windows
      .compactMap({ ($0.contentViewController as? FlutterViewController) })
      .first
    else {
      return .terminateNow
    }

    let channel = FlutterMethodChannel(
      name: "nebula/lifecycle",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.invokeMethod("requestTerminateCleanup", arguments: nil) { _ in
      // 无论清理成功或抛错，都必须回复以真正终止进程，避免应用悬挂。
      NSApp.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}
