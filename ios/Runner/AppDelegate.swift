import CoreText
import Darwin
import Flutter
import QuartzCore
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    application.applicationSupportsShakeToEdit = false // Disable shake to undo
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PipPlugin") {
      PipPlugin.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ScrollDiagPlugin") {
      ScrollDiagPlugin.register(with: registrar)
    }
  }
}

final class ScrollDiagPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.example.piliplus/scroll_diag"

  private var displayLink: CADisplayLink?
  private var lock120Enabled = false
  private var lastTickTimestamp: CFTimeInterval = 0
  private var windowStart: CFTimeInterval = 0
  private var tickCount: Int = 0
  private var measuredHz: Int = 0
  private var maxIntervalMs: Double = 0
  private var lastTargetHz: Int = 0

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = ScrollDiagPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  private func currentMaxHz() -> Int {
    if #available(iOS 13.0, *) {
      for scene in UIApplication.shared.connectedScenes {
        if let windowScene = scene as? UIWindowScene,
          windowScene.activationState == .foregroundActive
        {
          return windowScene.screen.maximumFramesPerSecond
        }
      }
    }
    return UIScreen.main.maximumFramesPerSecond
  }

  private func setHighRefreshLock(_ enabled: Bool) {
    lock120Enabled = enabled
    if enabled {
      guard displayLink == nil else { return }
      let maxHz = Float(max(currentMaxHz(), 60))
      let link = CADisplayLink(target: self, selector: #selector(onTick(_:)))
      if #available(iOS 15.0, *) {
        link.preferredFrameRateRange = CAFrameRateRange(
          minimum: maxHz,
          maximum: maxHz,
          preferred: maxHz
        )
      } else {
        link.preferredFramesPerSecond = Int(maxHz)
      }
      lastTickTimestamp = 0
      windowStart = CACurrentMediaTime()
      tickCount = 0
      measuredHz = 0
      maxIntervalMs = 0
      lastTargetHz = 0
      link.add(to: .main, forMode: .common)
      displayLink = link
    } else {
      displayLink?.invalidate()
      displayLink = nil
      lastTickTimestamp = 0
      tickCount = 0
      measuredHz = 0
      maxIntervalMs = 0
      lastTargetHz = 0
    }
  }

  @objc private func onTick(_ link: CADisplayLink) {
    let ts = link.timestamp
    if lastTickTimestamp > 0 && ts > lastTickTimestamp {
      let dtMs = (ts - lastTickTimestamp) * 1000.0
      if dtMs > maxIntervalMs {
        maxIntervalMs = dtMs
      }
    }
    lastTickTimestamp = ts

    let targetDt = link.targetTimestamp - ts
    if targetDt > 0 {
      lastTargetHz = Int((1.0 / targetDt).rounded())
    }

    tickCount += 1
    if ts - windowStart >= 1.0 {
      measuredHz = tickCount
      tickCount = 0
      windowStart = ts
    }
  }

  private func benchCoreText() -> String {
    let samples: [String] = (0..<20).map { i in
      "测试标题\(i)：靠爹上位逼疯欧盟，装修风格指南中古风详解与高性能测试视频！"
    }

    func measure(_ label: String, font: UIFont?) -> String {
      guard let f = font else { return "\(label):nil" }
      let t0 = CACurrentMediaTime()
      let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      var totalW: Double = 0
      for s in samples {
        let attr = NSAttributedString(string: s, attributes: [.font: f])
        let line = CTLineCreateWithAttributedString(attr)
        totalW += CTLineGetTypographicBounds(line, nil, nil, nil)
      }
      let c1 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
      let dtMs = (CACurrentMediaTime() - t0) * 1000.0
      let cpuMs = Double(c1 &- c0) / 1_000_000.0
      let _ = totalW
      return String(format: "%@:%.1f/%.1f", label, dtMs, cpuMs)
    }

    let rSys = measure("Sys", font: UIFont.systemFont(ofSize: 14))
    let rPf = measure("PF", font: UIFont(name: "PingFangSC-Regular", size: 14))
    let rHt = measure("HT", font: UIFont(name: "STHeitiSC-Light", size: 14))
    let rHr = measure("HR", font: UIFont(name: "HiraginoSans-W3", size: 14))

    let cjkFamilies = UIFont.familyNames.filter { name in
      let low = name.lowercased()
      return low.contains("pingfang") || low.contains("heiti")
        || low.contains("hiragino") || low.contains("song")
        || low.contains("kai") || low.contains("chinese")
        || low.contains("hans") || low.contains("cjk")
    }.sorted().prefix(8).joined(separator: ",")

    return "CT(w/c) \(rSys) \(rPf) \(rHt) \(rHr)\nCJK:\(cjkFamilies)"
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getDisplayInfo":
      let info: [String: Any] = [
        "maxHz": currentMaxHz(),
        "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled,
        "thermal": ProcessInfo.processInfo.thermalState.rawValue,
        "lock120": lock120Enabled,
        "dlHz": measuredHz,
        "dlTargetHz": lastTargetHz,
        "dlMaxMs": maxIntervalMs,
        "threadCpuClockId": Int(CLOCK_THREAD_CPUTIME_ID.rawValue),
      ]
      result(info)
    case "benchCoreText":
      result(benchCoreText())
    case "setHighRefreshLock":
      let enabled = (call.arguments as? Bool) ?? false
      setHighRefreshLock(enabled)
      result(nil)
    case "resetNativeMax":
      maxIntervalMs = 0
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}


