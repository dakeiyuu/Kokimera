import AVFoundation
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

    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "KokimeraTorch") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "kokimera/torch",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setLevel" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let arguments = call.arguments as? [String: Any]
      let level = arguments?["level"] as? Int ?? 0
      result(self?.setTorch(level: level) ?? false)
    }
  }

  private func setTorch(level: Int) -> Bool {
    guard let device = AVCaptureDevice.default(
      .builtInWideAngleCamera,
      for: .video,
      position: .back
    ), device.hasTorch else {
      return false
    }

    do {
      try device.lockForConfiguration()
      defer { device.unlockForConfiguration() }

      if level <= 0 {
        device.torchMode = .off
        return true
      }

      guard device.isTorchAvailable else {
        return false
      }
      let value = Float(min(level, 3)) / 3.0
      try device.setTorchModeOn(level: value)
      return true
    } catch {
      return false
    }
  }
}