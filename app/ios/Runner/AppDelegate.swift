import Flutter
import UIKit
import AVFoundation
import CoreMedia
import AudioToolbox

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
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "YixingVideoMedia") {
      VideoMediaBridge.register(messenger: registrar.messenger())
    }
  }
}

// 串行访问用户主动选择的本机视频，实际画面校验与封面均限制解码尺寸
private enum VideoMediaBridge {
  private static let queue = DispatchQueue(label: "com.yixing.app.video-media")
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.yixing.app/video-media", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "inspect" || call.method == "cover",
        let args = call.arguments as? [String: Any], let path = args["path"] as? String,
        !path.contains("://"), FileManager.default.fileExists(atPath: path) else {
        result(FlutterError(code: "video_invalid", message: "视频无法读取", details: nil)); return
      }
      queue.async {
        do {
          let asset = AVURLAsset(url: URL(fileURLWithPath: path))
          guard asset.isPlayable, let track = asset.tracks(withMediaType: .video).first,
            asset.tracks(withMediaType: .video).count == 1 else { throw MediaError.invalid }
          for video in asset.tracks(withMediaType: .video) {
            guard let description = video.formatDescriptions.first else { throw MediaError.invalid }
            guard CMFormatDescriptionGetMediaSubType(description as! CMFormatDescription) == kCMVideoCodecType_H264 else { throw MediaError.unsupported }
          }
          for audio in asset.tracks(withMediaType: .audio) {
            guard let description = audio.formatDescriptions.first else { throw MediaError.invalid }
            guard CMFormatDescriptionGetMediaSubType(description as! CMFormatDescription) == kAudioFormatMPEG4AAC else { throw MediaError.unsupported }
          }
          let size = track.naturalSize
          let width = Int(abs(size.width)), height = Int(abs(size.height))
          guard width > 0, height > 0, width <= 1920, height <= 1920, width * height <= 2073600 else { throw MediaError.dimensions }
          let seconds = CMTimeGetSeconds(asset.duration)
          guard seconds.isFinite, seconds > 0 else { throw MediaError.invalid }
          let duration = Int((seconds * 1000).rounded())
          let angle = Int((atan2(track.preferredTransform.b, track.preferredTransform.a) * 180 / .pi).rounded())
          let rotation = (angle + 360) % 360
          guard [0, 90, 180, 270].contains(rotation) else { throw MediaError.unsupported }
          let generator = AVAssetImageGenerator(asset: asset)
          generator.appliesPreferredTrackTransform = true
          let edge = call.method == "cover" ? min(384, max(1, args["maxEdge"] as? Int ?? 384)) : 256
          generator.maximumSize = CGSize(width: edge, height: edge)
          let first = try generator.copyCGImage(at: .zero, actualTime: nil)
          if call.method == "inspect" {
            _ = try generator.copyCGImage(at: CMTime(seconds: max(0, seconds - 0.05), preferredTimescale: 600), actualTime: nil)
            let info: [String: Any] = ["durationMs": duration, "width": width, "height": height, "rotation": rotation, "codec": "h264"]
            DispatchQueue.main.async { result(info) }
          } else {
            guard let data = UIImage(cgImage: first).pngData() else { throw MediaError.invalid }
            DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: data)) }
          }
          generator.cancelAllCGImageGeneration()
        } catch {
          let code = (error as? MediaError) == .unsupported ? "format_unsupported" : (error as? MediaError) == .dimensions ? "dimensions_too_large" : "video_invalid"
          DispatchQueue.main.async { result(FlutterError(code: code, message: "视频无法读取或格式暂不支持", details: nil)) }
        }
      }
    }
  }
  private enum MediaError: Error { case invalid, unsupported, dimensions }
}
