import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private let platformCapabilityHandler = PlatformCapabilityHandler()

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
  /// 具体能力采集逻辑收敛在 [PlatformCapabilityHandler]，本类仅负责注册。
  private func registerPlatformCapabilityChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.nebula.flutter/platform_capability",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.platformCapabilityHandler.handle(call: call, result: result)
    }
  }
}
