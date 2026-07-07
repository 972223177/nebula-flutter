import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // 标准 Flutter iOS 模板：此时 window.rootViewController 已是 FlutterViewController，
    // binaryMessenger 可用，与 Android configureFlutterEngine 对称注册，规避隐式引擎时序风险。
    registerPlatformCapabilityChannel()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// 注册 PlatformCapabilityDetector 的 MethodChannel。
  private func registerPlatformCapabilityChannel() {
    let controller = self.window?.rootViewController as! FlutterViewController
    let channel = FlutterMethodChannel(
      name: "com.nebula.flutter/platform_capability",
      binaryMessenger: controller.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      if call.method == "getCapabilityFacts" {
        self.handleGetCapabilityFacts(result: result)
      } else {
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
}
