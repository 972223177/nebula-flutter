import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // 必须先调用 super：标准 Flutter iOS 模板在 super 内完成 FlutterViewController 的挂载，
    // 之后 window.rootViewController 才可用。否则启动期 as! 强制解包 nil 会直接让 app 崩溃。
    let result = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    registerPlatformCapabilityChannel()
    return result
  }

  /// 注册 PlatformCapabilityDetector 的 MethodChannel。
  /// 与 Android configureFlutterEngine 对称注册；使用可选绑定避免强制解包，
  /// 若 FlutterViewController 尚未就绪则推迟到下一 run loop，确保任意时序下都不会崩溃。
  private func registerPlatformCapabilityChannel() {
    guard let controller = self.window?.rootViewController as? FlutterViewController else {
      DispatchQueue.main.async { [weak self] in
        self?.registerPlatformCapabilityChannel()
      }
      return
    }
    let channel = FlutterMethodChannel(
      name: "com.nebula.flutter/platform_capability",
      binaryMessenger: controller.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "getCapabilityFacts":
        self.handleGetCapabilityFacts(result: result)
      case "getFreeDiskBytes":
        self.handleGetFreeDiskBytes(call: call, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 采集 GPU 后端（Metal）与内存事实，返回字典给 Dart 侧。
  private func handleGetCapabilityFacts(result: @escaping FlutterResult) {
    // GPU：Metal 设备可用即视为有 GPU 加速
    let metalDevice = MTLCreateSystemDefaultDevice()
    let isGpuAvailable = metalDevice != nil
    let gpuBackend = isGpuAvailable ? "metal" : "cpu"

    // 内存：物理总内存为权威值；可用内存保守估计为物理内存的 80%（err toward unavailable）
    let totalMemory = ProcessInfo.processInfo.physicalMemory
    let availableMemory = Int(Double(totalMemory) * 0.8)

    result([
      "gpuBackend": gpuBackend,
      "isGpuAvailable": isGpuAvailable,
      "totalMemoryBytes": Int(totalMemory),
      "availableMemoryBytes": availableMemory,
      "platform": "ios",
    ])
  }

  /// 查询 [path] 所在卷的可用磁盘字节数（下载前空间预检）。
  private func handleGetFreeDiskBytes(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String else {
      result(FlutterError(code: "bad_args", message: "path required", details: nil))
      return
    }
    let url = URL(fileURLWithPath: path)
    do {
      let values = try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      let available = values.volumeAvailableCapacityForImportantUsage ?? 0
      result(Int64(available))
    } catch {
      result(FlutterError(code: "io_error", message: error.localizedDescription, details: nil))
    }
  }
}
