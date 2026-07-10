import Flutter
import Metal
import UIKit

/// 平台能力 MethodChannel 处理器：实现 GPU 探测、内存采集与磁盘空间查询，
/// 与 Dart 侧 PlatformCapabilityDetector 对应。SceneDelegate 仅负责注册，
/// 具体实现收敛于此，避免 SceneDelegate 膨胀。
class PlatformCapabilityHandler {
  /// 处理来自 Dart 侧的方法调用分发。
  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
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
    let metalDevice = MTLCreateSystemDefaultDevice()
    let isGpuAvailable = metalDevice != nil
    let gpuBackend = isGpuAvailable ? "metal" : "cpu"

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

    let fileManager = FileManager.default
    var targetURL = URL(fileURLWithPath: path)

    if !fileManager.fileExists(atPath: path) {
      targetURL = targetURL.deletingLastPathComponent()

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
