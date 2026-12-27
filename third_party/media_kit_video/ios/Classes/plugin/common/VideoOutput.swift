#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

// This class creates and manipulates the different types of FlutterTexture,
// handles resizing, rendering calls, and notify Flutter when a new frame is
// available to render.
//
// To improve the user experience, a worker is used to execute heavy tasks on a
// dedicated thread.
public class VideoOutput: NSObject {
  // Will be called on the main thread
  public typealias TextureUpdateCallback = (Int64, CGSize) -> Void

  private static let isSimulator: Bool = {
    let isSim: Bool
    #if targetEnvironment(simulator)
      isSim = true
    #else
      isSim = false
    #endif
    return isSim
  }()

  private let handle: OpaquePointer
  private let enableHardwareAcceleration: Bool
  private let registry: FlutterTextureRegistry
  private let textureUpdateCallback: TextureUpdateCallback
  private let worker: Worker = .init()
  // mpv requests a refresh of the latest image. Keep at most one pending
  // refresh per queue, even when a frame or a UI interaction runs long.
  private let renderSlot = DispatchSemaphore(value: 1)
  private let notificationSlot = DispatchSemaphore(value: 1)
  private var width: Int64?
  private var height: Int64?
  private var texture: SafeResizableTexture!
  private(set) var needsSoftwareOutput = false
  private(set) var pictureInPicture: LivePictureInPicture?
  private var limitPipSize = false // Accessed on the render worker only.
  private var textureId: Int64 = -1
  private var currentSize: CGSize = CGSize.zero
  private var disposed: Bool = false

  init(
    handle: Int64,
    configuration: VideoOutputConfiguration,
    registry: FlutterTextureRegistry,
    textureUpdateCallback: @escaping TextureUpdateCallback
  ) {
    let handle = OpaquePointer(bitPattern: Int(handle))
    assert(handle != nil, "handle casting")

    self.handle = handle!
    width = configuration.width
    height = configuration.height
    enableHardwareAcceleration = configuration.enableHardwareAcceleration
    self.registry = registry
    self.textureUpdateCallback = textureUpdateCallback

    super.init()

    worker.enqueue {
      self._init()
    }
  }

  deinit {
    worker.cancel()

    disposed = true
    disposeTextureId()
  }

  public func setSize(width: Int64?, height: Int64?) {
    worker.enqueue {
      self.width = width
      self.height = height
    }
  }

  private func _init() {
    let enableHardwareAcceleration =
      VideoOutput.isSimulator ? false : enableHardwareAcceleration

    NSLog(
      "VideoOutput: enableHardwareAcceleration: \(enableHardwareAcceleration)"
    )

    if VideoOutput.isSimulator {
      NSLog(
        "VideoOutput: warning: hardware rendering is disabled in the iOS simulator, due to an incompatibility with OpenGL ES"
      )
    }

    let update: () -> Void = { [weak self] in self?.updateCallback() }
    if enableHardwareAcceleration {
      texture = SafeResizableTexture(TextureHW(handle: handle, updateCallback: update))
    } else if let software = TextureSW(handle: handle, updateCallback: update) {
      texture = SafeResizableTexture(software)
    } else {
      return
    }

    DispatchQueue.main.sync { [weak self]() in
      guard let that = self else {
        return
      }
      that.needsSoftwareOutput = enableHardwareAcceleration
      that.registerTextureId()
    }
  }

  // Dart serializes this with source changes and disables the video track
  // first. Only one libmpv render context may exist for the player.
  func prepareSoftwareOutput(completion: @escaping (Bool) -> Void) {
    guard needsSoftwareOutput else { completion(true); return }
    worker.enqueue {
      var ready = false
      self.texture.replaceHardwareOutput {
        let update: () -> Void = { [weak self] in self?.updateCallback() }
        if let software = TextureSW(handle: self.handle, updateCallback: update) {
          ready = true
          return software
        }
        return TextureHW(handle: self.handle, updateCallback: update)
      }
      self.currentSize = .zero
      let success = ready
      DispatchQueue.main.async {
        self.needsSoftwareOutput = !success
        completion(success)
      }
    }
  }

  func startPictureInPicture(handle: Int64, channel: FlutterMethodChannel, host: UIView,
                             result: @escaping FlutterResult) {
    guard !needsSoftwareOutput, pictureInPicture == nil else {
      result(false)
      return
    }
    guard let session = LivePictureInPicture(handle: handle, channel: channel, host: host) else {
      result(FlutterError(code: "pip_no_window", message: nil, details: nil))
      return
    }
    pictureInPicture = session
    worker.enqueue { self.limitPipSize = true }
    session.start(result: result) { [weak self] in
      self?.pictureInPicture = nil
      self?.worker.enqueue { [weak self] in self?.limitPipSize = false }
    }
  }

  // Must be run on the main thread
  private func registerTextureId() {
    // Textures must be registered on the platform thread.
    textureId = registry.register(texture)
    // textureUpdateCallback must run on the main thread
    textureUpdateCallback(textureId, CGSize(width: 0, height: 0))
  }

  private func disposeTextureId() {
    let registry_ = self.registry
    let textureId_ = self.textureId
    textureId = -1
    DispatchQueue.main.async {
      // Textures must be unregistered on the platform thread
      registry_.unregisterTexture(textureId_)
    }
  }

  public func updateCallback() {
    guard renderSlot.wait(timeout: .now()) == .success else { return }
    worker.enqueue {
      // A callback during render must be able to schedule the next frame.
      self.renderSlot.signal()
      self._updateCallback()
    }
  }

  private func _updateCallback() {
    var size = videoSize

    if size.width == 0 || size.height == 0 {
      return
    }

    // Bound CPU color conversion and the buffer pool for high-resolution streams.
    let longEdge = max(size.width, size.height)
    if limitPipSize && longEdge > 960 {
      let scale = 960 / longEdge
      size = CGSize(width: max(2, floor(size.width * scale / 2) * 2),
                    height: max(2, floor(size.height * scale / 2) * 2))
    }

    if currentSize != size {
      currentSize = size

      texture.resize(size)
      DispatchQueue.main.sync { [weak self] in
        guard let that = self else { return }
        // textureUpdateCallback must run on the main thread
        that.textureUpdateCallback(that.textureId, size)
      }
    }

    if disposed {
      return
    }

    texture.render(size)
    let slot = notificationSlot
    guard slot.wait(timeout: .now()) == .success else { return }
    DispatchQueue.main.async { [weak self] in
      // Balance the wait even if the room closed before this callback.
      slot.signal()
      guard let that = self else { return }
      if let session = that.pictureInPicture,
         let frame = that.texture.copyPixelBuffer()?.takeRetainedValue() {
        session.enqueue(frame)
      }
      // Textures must be marked as available from the main thread
      that.registry.textureFrameAvailable(that.textureId)
    }
  }

    private var videoSize: CGSize {
        // fixed size
        if width != nil && height != nil {
            return CGSize(
                width: Double(width!),
                height: Double(height!)
            )
        }
        
        let params = MPVHelpers.getVideoOutParams(handle)
        return CGSize(
            width: Double(width ?? (params.rotate == 0 || params.rotate == 180
                                    ? params.dw
                                    : params.dh)),
            height: Double(height ?? (params.rotate == 0 || params.rotate == 180
                                      ? params.dh
                                      : params.dw))
        )
  }
}
