#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

public class VideoOutputManager: NSObject {
  private let registry: FlutterTextureRegistry
  private var videoOutputs = [Int64: VideoOutput]()

  func registerPictureInPicture(registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "simple_live/ios_pip", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard let args = call.arguments as? [String: Any],
            let handle = args["handle"] as? Int64,
            let output = self?.videoOutputs[handle] else {
        result(FlutterError(code: "no_output", message: nil, details: nil))
        return
      }
      switch call.method {
      case "check":
        result(LivePictureInPicture.isSupported ? output.needsSoftwareOutput : nil)
      case "prepare":
        output.prepareSoftwareOutput { ready in result(ready) }
      case "start":
        // The implicit engine can register before the Flutter view is attached.
        guard let host = registrar.viewController?.viewIfLoaded else {
          result(FlutterError(code: "pip_no_window", message: nil, details: nil))
          return
        }
        output.startPictureInPicture(handle: handle, channel: channel, host: host, result: result)
      case "playing":
        output.pictureInPicture?.playing = args["playing"] as? Bool ?? false
        result(nil)
      case "stop":
        output.pictureInPicture?.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  init(registry: FlutterTextureRegistry) {
    self.registry = registry
  }

  public func create(
    handle: Int64,
    configuration: VideoOutputConfiguration,
    textureUpdateCallback: @escaping VideoOutput.TextureUpdateCallback
  ) {
    let videoOutput = VideoOutput(
      handle: handle,
      configuration: configuration,
      registry: self.registry,
      textureUpdateCallback: textureUpdateCallback
    )

    self.videoOutputs[handle] = videoOutput
  }

  public func setSize(
    handle: Int64,
    width: Int64?,
    height: Int64?
  ) {
    let videoOutput = self.videoOutputs[handle]
    if videoOutput == nil {
      return
    }

    videoOutput!.setSize(
      width: width,
      height: height
    )
  }

  public func destroy(
    handle: Int64
  ) {
    let videoOutput = self.videoOutputs[handle]
    if videoOutput == nil {
      return
    }

    videoOutput?.pictureInPicture?.stop()
    self.videoOutputs[handle] = nil
  }
}
