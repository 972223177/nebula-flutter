import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    // Scene 生命周期下 window / FlutterViewController 归 SceneDelegate 管，AppDelegate 的
    // self.window 在启动期为 nil，不能在其内从 window.rootViewController 取 messenger。
    // super.scene 之后 FlutterViewController 已作为 window.rootViewController 挂载，
    // 此时用其 binaryMessenger 注册自定义 MethodChannel，与 Android configureFlutterEngine 对称。
    guard let controller = self.window?.rootViewController as? FlutterViewController else {
      return
    }
    registerPlatformCapabilityChannel(messenger: controller.binaryMessenger)
  }

  /// 注册 PlatformCapabilityDetector 的 MethodChannel（iOS）。
  /// 使用 FlutterViewController 的 binaryMessenger，与 Android configureFlutterEngine 对称。
  private func registerPlatformCapabilityChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.nebula.flutter/platform_capability",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      self.handlePlatformCapability(call: call, result: result)
    }
  }

  private func handlePlatformCapability(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getCapabilityFacts":
      handleGetCapabilityFacts(result: result)
    case "getFreeDiskBytes":
      handleGetFreeDiskBytes(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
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
    
    // 使用路径本身或父目录查询磁盘空间（当路径不存在时）
    let fileManager = FileManager.default
    var targetURL = URL(fileURLWithPath: path)
    
    // 如果路径不存在，尝试使用其父目录
    if !fileManager.fileExists(atPath: path) {
      targetURL = targetURL.deletingLastPathComponent()
      
      // 如果父目录也不存在，使用文档目录作为兜底
      if !fileManager.fileExists(atPath: targetURL.path) {
        do {
          let documentsURL = try fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
          )
          targetURL = documentsURL
        } catch {
          // 如果连文档目录都无法获取，使用根目录
          targetURL = URL(fileURLWithPath: "/")
        }
      }
    }
    
    do {
      let values = try targetURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      let available = values.volumeAvailableCapacityForImportantUsage ?? 0
      result(Int64(available))
    } catch {
      result(FlutterError(code: "io_error", message: error.localizedDescription, details: nil))
    }
  }
}
