import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerPlatformCapabilityChannel()
  }

  /// 注册 PlatformCapabilityDetector 的 MethodChannel。
  ///
  /// ⚠️ 注意：必须在 `didInitializeImplicitFlutterEngine` 内注册，
  /// 此时隐式引擎已就绪，可从 `window.rootViewController` 取得 `binaryMessenger`。
  /// 不可在 `application(_:didFinishLaunchingWithOptions:)` 中注册（引擎尚未创建，messenger 为 nil）。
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
